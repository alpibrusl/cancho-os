"""pki.py DIR [ADDRESS] -- the certificates ./tls.sh serves (docs/tls.md, "The first slice"), made by Python's
`cryptography`, another implementation than the one on the board that checks them.

In DIR: a root (`ca.pem`, `ca.key`) and a second root nobody is given (`other-ca.pem`), and four servers' certificates
and keys, each for the address the board dials (10.0.0.1 if not given) unless said:

    good       signed by the root, good from yesterday for a year
    ended      signed by the root, good only in 2020
    othername  signed by the root, for elsewhere.test and 10.0.0.9: not the address asked
    unknown    signed by the second root

Every name is made up and the keys are for the test and nothing else: they are made again each run.
"""
import datetime
import ipaddress
import os
import sys

from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.x509.oid import ExtendedKeyUsageOID, NameOID

out = sys.argv[1]
address = sys.argv[2] if len(sys.argv) > 2 else '10.0.0.1'
os.makedirs(out, exist_ok=True)
now = datetime.datetime.now(datetime.timezone.utc).replace(microsecond=0)


def name(cn):
    return x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, cn)])


def save(stem, key, cert):
    with open(os.path.join(out, stem + '.key'), 'wb') as f:
        f.write(key.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8, serialization.NoEncryption()))
    with open(os.path.join(out, stem + '.pem'), 'wb') as f:
        f.write(cert.public_bytes(serialization.Encoding.PEM))


def root(stem, cn):
    key = ec.generate_private_key(ec.SECP256R1())
    cert = (x509.CertificateBuilder().subject_name(name(cn)).issuer_name(name(cn)).public_key(key.public_key())
            .serial_number(x509.random_serial_number()).not_valid_before(now - datetime.timedelta(days=2))
            .not_valid_after(now + datetime.timedelta(days=3650))
            .add_extension(x509.BasicConstraints(ca=True, path_length=None), critical=True)
            .add_extension(x509.KeyUsage(False, False, False, False, False, True, True, False, False), critical=True)
            .add_extension(x509.SubjectKeyIdentifier.from_public_key(key.public_key()), critical=False)
            .sign(key, hashes.SHA256()))
    save(stem, key, cert)
    return key, cert


def leaf(stem, ca, names, start, end):
    ca_key, ca_cert = ca
    key = ec.generate_private_key(ec.SECP256R1())
    cert = (x509.CertificateBuilder().subject_name(name(stem)).issuer_name(ca_cert.subject).public_key(key.public_key())
            .serial_number(x509.random_serial_number()).not_valid_before(start).not_valid_after(end)
            .add_extension(x509.SubjectAlternativeName(names), critical=False)
            .add_extension(x509.BasicConstraints(ca=False, path_length=None), critical=True)
            .add_extension(x509.KeyUsage(True, False, False, False, False, False, False, False, False), critical=True)
            .add_extension(x509.ExtendedKeyUsage([ExtendedKeyUsageOID.SERVER_AUTH]), critical=False)
            .add_extension(x509.AuthorityKeyIdentifier.from_issuer_public_key(ca_key.public_key()), critical=False)
            .sign(ca_key, hashes.SHA256()))
    save(stem, key, cert)


ca = root('ca', 'cancho-os test root')
other = root('other-ca', 'a root nobody was given')
ip = [x509.IPAddress(ipaddress.ip_address(address))]
day = datetime.timedelta(days=1)
leaf('good', ca, ip, now - day, now + 365 * day)
leaf('ended', ca, ip, datetime.datetime(2020, 1, 1, tzinfo=datetime.timezone.utc), datetime.datetime(2021, 1, 1, tzinfo=datetime.timezone.utc))
leaf('othername', ca, [x509.DNSName('elsewhere.test'), x509.IPAddress(ipaddress.ip_address('10.0.0.9'))], now - day, now + 365 * day)
leaf('unknown', other, ip, now - day, now + 365 * day)
