#!/usr/bin/env python3
"""SSH servers on this machine for `./sshout.sh` (docs/ssh-client.md, section 5): asyncssh's, whose key exchange and
signatures are not cancho's.

  python3 tests/sshout.py LOG PORT:HOSTKEY[:USERKEY.pub[:CA.pub]] [...]

Each PORT listens on 127.0.0.1 with the OpenSSH private key HOSTKEY as its only host key. Without USERKEY it lets nobody
in; with it, that key logs in as anyone and runs one of a few commands the server answers itself, so that what the board's
client gets can be compared with what OpenSSH's `ssh` gets from the same server: `echo WORDS`, `whoami`, `cat` (the input
back), `fail N TEXT` (TEXT to the errors, status N), `lines N` (N numbered lines). Every
connection and every step of a login the client takes is a line of LOG: `connect PORT`, `kex PORT <name>` once keys
are agreed, `auth PORT <user>` when a USERAUTH_REQUEST arrives (the board's `known` must never send one), `key PORT`
when a public key is offered, and `closed PORT`. With CA, a certificate that CA signed logs in too, as asyncssh judges
it (its principals and its window: docs/ssh-certificates.md 7.2): `cert PORT <user> <key ID> <serial>` and `login`. The
file CA is read at each login, since the board makes its issuer after the servers start. A host key HOSTKEY with a
HOSTKEY-cert.pub beside it is served with that host certificate too (docs/ssh-certificates.md 7.4), to a client that
asks for one. Runs until it is killed.
"""
import asyncio
import os
import sys

import asyncssh

LOG = open(sys.argv[1], "a", buffering=1)


# The exchange the two sides agreed, kept on the connection for its `kex` line: asyncssh does not keep it after.
chosen = asyncssh.connection.get_kex


def agreed(conn, alg):
    conn.agreed = alg
    return chosen(conn, alg)


asyncssh.connection.get_kex = agreed


def say(text):
    LOG.write(text + "\n")


# A certificate asyncssh let in, with what it says, for the log: asyncssh does not tell its server.
judged = asyncssh.connection.SSHServerConnection._validate_openssh_certificate


async def judge(conn, username, cert):
    key = await judged(conn, username, cert)
    if key is not None:
        force = cert.options.get("force-command") if isinstance(getattr(cert, "options", None), dict) else None
        say("cert %d %s %s %d %s" % (conn._owner.port, username, cert._key_id, cert._serial, force or "-"))
        say("login %d %s" % (conn._owner.port, username))
    return key


asyncssh.connection.SSHServerConnection._validate_openssh_certificate = judge


class Server(asyncssh.SSHServer):
    def __init__(self, port, user=None, ca=None):
        self.port = port
        self.user = user
        self.ca = ca

    def connection_made(self, conn):
        self.conn = conn
        say("connect %d" % self.port)

    def connection_lost(self, exc):
        try:
            name = getattr(self.conn, "agreed", b"").decode() or None
        except Exception:
            name = None
        if name:
            say("kex %d %s" % (self.port, name))
        say("closed %d" % self.port)

    def begin_auth(self, username):
        say("auth %d %s" % (self.port, username))
        return True

    def public_key_auth_supported(self):
        return True

    def validate_public_key(self, username, key):
        say("key %d" % self.port)
        ok = self.user is not None and key.export_public_key("openssh").split()[1].decode() == self.user
        if ok:
            say("login %d %s" % (self.port, username))
        return ok

    def validate_ca_key(self, username, key):
        if self.ca is None:
            return False
        try:
            words = [l.split() for l in open(self.ca) if "ssh-ed25519" in l]
        except OSError:
            return False
        mine = key.export_public_key("openssh").split()[1].decode()
        return any(w[w.index("ssh-ed25519") + 1] == mine for w in words if w.index("ssh-ed25519") + 1 < len(w))


async def answer(process):
    words = (process.command or "").split(" ")
    name = process.get_extra_info("username")
    # what is run, after a certificate's force-command (docs/ssh-certificates.md 7.3)
    say("exec %d %s" % (process.get_extra_info("sockname")[1], process.command or "-"))
    status = 0
    if words[0] == "echo":
        process.stdout.write(" ".join(words[1:]) + "\n")
    elif words[0] == "whoami":
        process.stdout.write(name + "\n")
    elif words[0] == "cat":
        data = await process.stdin.read()
        process.stdout.write(data)
    elif words[0] == "fail" and len(words) > 1:
        process.stderr.write(" ".join(words[2:]) + "\n")
        status = int(words[1])
    elif words[0] == "lines" and len(words) == 2:
        for i in range(int(words[1])):
            process.stdout.write("line %06d of what the server sends, to see that it all comes\n" % i)
    else:
        process.stderr.write("no such command here\n")
        status = 127
    await process.stdout.drain()
    process.exit(status)


async def main():
    for spec in sys.argv[2:]:
        parts = spec.split(":")
        port, key = int(parts[0]), parts[1]
        user = open(parts[2]).read().split()[1] if len(parts) > 2 and parts[2] else None
        ca = parts[3] if len(parts) > 3 else None
        certs = [key + "-cert.pub"] if os.path.exists(key + "-cert.pub") else ()
        await asyncssh.create_server(lambda port=port, user=user, ca=ca: Server(port, user, ca), "127.0.0.1", port,
                                     server_host_keys=[key], server_host_certs=certs, reuse_address=True,
                                     process_factory=answer, encoding="utf-8")
    say("listening")
    await asyncio.Event().wait()


asyncio.run(main())
