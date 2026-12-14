# Keys an agent never holds, and logins that end

> **Status: decided 2026-12-07 as proposed (section 8). Slices a and b are built in cancho-ssh; slice c1 (`ISSUER.BIN` and `issuer`, 7.1) here; c2 is cut in c2a (7.2, built and measured 2026-12-09) and c2b (7.3, built and measured 2026-12-09; OpenSSH's `sshd` in CI).** Asked by the owner on 2026-12-07, after cancho-ssh was compared with OpenSSH
> for agents: short-lived certificates, and a signer the agent cannot read, designed together. It follows
> [`ssh-client.md`](ssh-client.md) (program 10, slice a built) and stands beside [`lending.md`](lending.md) (the
> board's own tokens, decided, step 5 not built). Claims are marked **[read]** (from a source named beside it),
> **[measured]** (run, with what was run), **[choice]** (a proposal the owner may overturn) or **[to see]** (believed,
> to be checked by the first run that can). Sections 1 to 3 are what is asked, what there is and what is wrong; 4 the
> design; 5 what cancho-ssh must gain; 6 how it will be judged; 7 the slices; 8 what the owner decided; 9 left out.

## 1. What is asked

An agent on the board logs in to another machine and runs a command there, with nobody asked at the time
(docs/independent.md). Three things must then hold:

1. **The agent never holds a private key.** Not in its memory, not in its input, not in a file it can read. A model
   that obeys a hostile note can send anywhere it is lent whatever it holds; it must hold nothing worth sending.
2. **What it was lent ends by itself.** On the other machine too, which runs stock OpenSSH and does not ask the board.
3. **A new machine needs no person.** Trusting a host today is `known`'s two steps (ssh-client.md, 4.2), which an agent
   cannot take.

## 2. What there is

- **Program 10 takes the key as input** (ssh-client.md 4.3, decision 2): 64 hexadecimal digits each run, wiped after.
  The program holds the seed for the whole connection: cancho-ssh's client keeps it in its state and signs with it
  (`src/auth_client.cho`: `ed25519.sign_with_public(bytes[slot.b_seed()..], ...)`) **[read]**. So whoever starts an
  agent's run holds the key, and ssh-client.md section 8 leaves that to `docs/sealed.md`, which is not written.
- **`KNOWN.TXT`** holds host keys one by one (ssh-client.md 4.2; `src/known.cho`, slice a, merged as `6dbc01a`).
- **`HOSTKEY.BIN`** is the one key the kernel keeps: drawn once from the generator, never shown, copied or changed
  (`secret` in `src/files.cho`) **[read]**. It signs the board's side of every SSH exchange.
- **Grants that end**: `until:` in `KEYS.TXT`, and a grant does not hold on a board that has not been told the date
  (docs/lending.md, section 6) **[read]**. The date is believed, not proved, and may not go back before the record's
  last line (`ledger.last_change`, docs/clock.md) **[read]**.
- **Lending inside the board is decided**: cancho-db's token, a chain of signed blocks down to a line of `KEYS.TXT`
  (lending.md, sections 4 and 9, step 5 not built) **[read]**. It is the board's own format; no machine running
  OpenSSH reads it.
- **What OpenSSH has for this** **[read]**, from openssh-portable's `PROTOCOL` and `PROTOCOL.agent` at `master`:
  - **Certificates** (`ssh-ed25519-cert-v01@openssh.com`): a public key signed by a CA key, with a serial, a key ID,
    principals, a validity window, critical options (`force-command`, `source-address`) and extensions
    (`permit-pty`, ...). A server trusts a CA with `TrustedUserCAKeys`; a client trusts a host CA with a
    `@cert-authority` line in `known_hosts`. Its format is now `draft-miller-ssh-cert` (not read here: ietf.org is
    not reachable from where this was written). The layout below is **[measured]** instead: a certificate made by
    `ssh-keygen -s ca -I run-41 -n agent-builds,reader -V +15m -O source-address=10.0.0.0/8 -O force-command=hash -z 41`
    (OpenSSH 9.6p1), read back field by field: type, a 32-byte nonce, the 32-byte key, serial (u64), type (u32, 1 for a
    user), key ID, principals (strings in a string), valid after and before (u64 seconds), critical options and
    extensions (name, then the value as a string inside a string), reserved, the CA key (51 bytes), the signature (83);
    507 bytes, nothing after. It was valid from 16:51:00 for a certificate made at about 16:52:27: `ssh-keygen` starts
    a certificate a little in the past.
  - **The agent** (`ssh-agent`): a process that holds keys and signs on request, so the client never holds them.
    `session-bind@openssh.com` lets the agent check where a signature will be used: the client gives it the server's
    host key, the session identifier and **the server's own signature over that identifier**, which the agent
    verifies before it signs for that session.
  - **`publickey-hostbound-v00@openssh.com`**: the login request also carries the server's host key, inside what is
    signed, so the signature is good for that server only. The server advertises it in `ext-info`.

## 3. What is wrong

- **A key on input is a key somebody holds.** For an agent's run that somebody is the agent's starter, which is
  where a hostile note can reach. The board never sees the key leak: it was never the board's.
- **A key does not end.** Taking an agent's access away from ten machines is ten `authorized_keys` edited, by a
  person, or a key that keeps working.
- **Trust in a host is one host at a time**, and taking it needs a person (`known`'s second step).

## 4. The design

### 4.1 The board is a certificate authority for its own runs

**[choice]** A second key the kernel keeps: **`ISSUER.BIN`**, an Ed25519 seed drawn once from the generator as
`HOSTKEY.BIN` is, a kernel's name (`secret`: never shown, copied, changed or lent). Its public key is what another
machine trusts, once: `TrustedUserCAKeys` in its `sshd_config`, or a `cert-authority` line in one user's
`authorized_keys`. `issuer` prints the line to paste, and the fingerprint.

### 4.2 A run logs in with a key made for it

When program 10 starts a login for a run, **the kernel** makes a fresh Ed25519 key from the pool, and a certificate
for it signed by `ISSUER.BIN`:

| field | value |
|---|---|
| serial | the run's number (docs/runs.md: the number of the first line of the record it caused) |
| key ID | `<board>:<program>:<run>`, so the other machine's log names the run |
| principals | the user names the run's grant names (4.4), and nothing else |
| valid | from one minute before the board's date to the end the grant allows, at most an hour **[choice]** |
| critical options | `source-address` the board's own address (k[4154]); `force-command` when the grant names one |
| extensions | `permit-pty` only when the line asked for a terminal; never forwarding, agent or X11 |

The key's seed lives in the kernel's memory for the run and is written over when the run ends. **No program and no
person ever has it**, and a certificate stolen with it would end within the hour anyway. The other machine needs no
change when a run ends or an agent's grant is taken away: the next run simply gets no certificate.
OpenSSH's `sshd` logs the certificate's key ID and serial at login **[measured, 7.3]**: the remote log and the board's record
then name the same run.

### 4.3 The kernel signs; the program asks, bound to one server

cancho-ssh's client gains a way to run without a seed (section 5): where it signs today, it asks its host instead
(`want_signature`, the bytes to sign), as it already asks whether to trust a host key (`want_host_key`). In program 10,
the host is the kernel, through one lent function, `ksys.login_sign`. It signs only if all of these hold:

1. The bytes are a `USERAUTH_REQUEST` for `publickey` (or `publickey-hostbound-v00@openssh.com`) with this run's
   certificate, preceded by a session identifier.
2. The program also gives **the server's host key and the server's signature over that session identifier**
   (`session-bind@openssh.com`'s three values). The kernel verifies that signature, so the identifier is one this
   server made.
3. That host key is trusted for a host the run is granted: in `KNOWN.TXT` (one by one, or by a CA, 4.5) for the host
   and port of an `ssh:` grant (ssh-client.md 4.4).
4. The user name in the request is one of the certificate's principals.
5. The run has asked fewer than eight signatures **[choice]**: a login is one, and a client that fails eight times is
   not logging in.

A program that obeys a hostile note can then make the kernel sign only for a server the run was granted, as a user
it was granted. Where the server offers `publickey-hostbound`, the signature names the server too, so it is good
nowhere else even in principle.

### 4.4 Who may, and the grant

`ssh:<host>:<port>` (ssh-client.md 4.4, decision 3) gains the user name: **`ssh:<user>@<host>:<port>`**, and an
optional command, **`ssh:<user>@<host>:<port>:<command>`**, which becomes `force-command` **[choice]**. A grant
without a user is no login. The console and an owner's key name any user; an agent names what its grants list.
`--key-in` stays for the console and an owner who bring a key of their own (ssh-client.md decision 2); an agent's
key cannot use it **[choice]**, so under an agent's key every login is a run's certificate.

### 4.5 Trusting a fleet of hosts

`KNOWN.TXT` takes OpenSSH's `@cert-authority <names> ssh-ed25519 <key>` lines, `<names>` a pattern such as
`*.lab.example`. cancho-ssh's client then accepts a host certificate (`ssh-ed25519-cert-v01@openssh.com` as the host
key algorithm), and the kernel accepts it when the CA signed it, it is a host certificate (type 2), one of its
principals is the host as typed, and the board's date is inside its window. `known --ca <names>` adds one in `known`'s
two steps; `@revoked` lines are read too. An agent then reaches a new machine of a trusted fleet with nobody asked.

### 4.6 The date

A certificate means nothing without the date. **[choice]** With the date unknown the board makes no certificate and
accepts none (a plain host key in `KNOWN.TXT` still works). The date may not go back before the record's last line,
so it cannot be pulled back to make an old certificate good again; it can be pushed forward, which only makes
certificates end early. The other machine judges the board's certificates by its own clock, which is the point.

### 4.7 What is recorded

`issue <run> <serial> <principals> <until> <fingerprint of the run's key>` when a certificate is made; `ssh-sign <run>
<user>@<host>:<port> <fingerprint of the server's key>` for each signature; `ssh-refused <run> sign.<rule>` for each
refused one, through `table.refuse` like other refusals (docs/refused.md). The key's seed is in none of them.

## 5. What cancho-ssh must gain

Each is a change there, with its own gate, judged against OpenSSH:

1. **`ssh_cert`**, pure: read, check and make Ed25519 certificates (the layout of section 2), with no trap on any bytes.
2. **The client without a seed**: `want_signature`, with what is to be signed, the server's host key and its
   signature over the session identifier; `sign_given(64 bytes)`. The client with a seed stays as it is.
3. **The client presents a certificate**: the certificate's algorithm and blob in the login, the plain key's signature.
4. **The client accepts a host certificate**: offers the certificate algorithm, and gives the host the certificate's
   fields at `want_host_key`.
5. **`ext-info` and `publickey-hostbound`**: the client uses the bound method where the server offers it.
6. Later, for the board's server: a host certificate offered (4.5's other side), and user certificates read at
   `want_auth` (section 8, question 4).

## 6. How it will be judged (written before the code)

- **The certificate format**: vectors made by `ssh-keygen -s` and read by `ssh-keygen -L`, both ways: what `ssh_cert`
  makes, `ssh-keygen -L` reads; what `ssh-keygen -s` makes, `ssh_cert` reads; every byte changed, nothing traps.
- **A real server**: OpenSSH's `sshd` in CI with `TrustedUserCAKeys` set to `issuer`'s line logs the run in, and refuses
  a certificate whose window has passed, a principal it does not list, and a source address that is not the board's.
  Its log names the run's key ID **[measured, 7.3]**.
- **The hostile program**: a test program that, under an agent's key, asks the kernel to sign for a host it is not
  granted, for a user it is not granted, with a session identifier the server did not sign, and a ninth time: each
  refused and each a record line. It becomes a property of `./agentic.sh` ("a key the agent cannot send"), with its
  baseline changed in the same commit.
- **The secret**: the run key's seed and `ISSUER.BIN`'s are searched for on the card and in every frame, as
  `./tls.sh` searches for its secrets.
- **Host CAs**: an OpenSSH `sshd` with a `HostCertificate`: accepted under a `@cert-authority` line, refused with a
  principal that is not the host, refused after its window, refused when `@revoked`.

## 7. Slices

| | what | where | shown by |
|---|---|---|---|
| a | `ssh_cert`: read, check, make | cancho-ssh | vectors from `ssh-keygen`, both ways |
| b | the client without a seed, presenting a certificate, `publickey-hostbound` | cancho-ssh | its gate: OpenSSH's `sshd` with `TrustedUserCAKeys` |
| c1 | `ISSUER.BIN` and `issuer` (7.1) | cancho-os | `ssh-keygen` reads what `issuer` prints; the shell and the tools refuse the file |
| c2 | run keys and certificates, `ksys.login_sign` and its five rules, the record | cancho-os | `./sshout.sh` against OpenSSH's `sshd`; the hostile program; the secret searched for |
| d | host certificates and `@cert-authority` in `KNOWN.TXT` (built: 7.4) | both | an `sshd` with a `HostCertificate`; `./hostcerts.sh` |
| e | the real Pi 4 | cancho-os | docs/pi4.md, one board, one session |

Program 10 itself is ssh-client.md's slices b to d; this design changes its slice c (an agent's login is a run's
certificate, not `--key-in`) and nothing before it.

c was cut in two on 2026-12-07, when b was built: c2 needs `ssh_cert` (slice a) to make a certificate and program 10
(ssh-client.md's slices b to d) to ask for a signature, and neither is built. c1 needs neither.

### 7.1 Slice c1: the issuer

What is built, and how it is judged (written before the code):

- **`ISSUER.BIN`** is a kernel's name beside `HOSTKEY.BIN`: `files.secret` names both, so the shell does not show, copy
  or change it (`peek`, `hash`, `copy`, `remove`, `write` refused, as the host key's tests show), `ksys.named` gives a
  program no handle to it, and `keys.kept_top` keeps an `own:` grant off it. It is 32 bytes, the seed.
- **`issuer`** (`src/issuer.cho`), at the console or under an owner's key; a reader's key is refused it (it may change
  the disk) and an agent's runs only programs. The first time, with eight words in the pool (`sshd.draw`, the host key's
  way), it keeps the seed with `files.keep` (a `keep` line in the record); after, it reads it. **[choice]** With no disk
  there is no issuer: a key that changed at every restart is one no machine could trust. A file of another length is
  not used and not replaced. It prints three lines: `TrustedUserCAKeys: ssh-ed25519 <key>`, `authorized_keys:
  cert-authority ssh-ed25519 <key>`, `fingerprint: SHA256:<43>`. The seed is written over as soon as the public key
  is made; nothing signs with it yet.
- **Judged by**: `known.issuer_line` against a key `ssh-keygen` made (tests/known_test.cho); in QEMU (CI, both
  backends), `issuer` twice on a disk gives the same key, `ssh-keygen -lf` of the printed key prints the printed
  fingerprint, the record holds one `keep` line for it, the file is on the card as 32 bytes, and `peek`, `hash`,
  `copy`, `write` and `remove` of it are refused (the tools' three a `refused-read` line each). **[measured]** in QEMU's
  virt, native backend, 2026-12-07: all of these held, and the seed's bytes are in nothing printed.

### 7.2 Slice c2a: a login by a run's certificate (as designed, then measured)

Slices a and b are merged in cancho-ssh (`ssh_cert`, #14; the client that asks its host to sign, #13, `f1ad92a`), and
program 10 is built (ssh-client.md, slices b to d). c2 is cut in two again: **c2a** is a login by a run's certificate,
end to end; **c2b** is the hostile program (`./agentic.sh`'s property), `force-command` from the grant, and OpenSSH's
`sshd` in CI. What c2a is, made exact against what is built:

- **The pin.** `SSH_REF` moves to cancho-ssh `f1ad92a`; build.sh takes `src/cert.cho` with the rest of `src/`.
  **[measured]** 2026-12-09, native backend: built against it, `./sshrun.sh` (32), `./sshout.sh` (27), `./keys.sh` and
  `tests/hybrid.py` pass unchanged.
- **The signer is a device, not a new lent function.** A built-in program reaches the kernel only through what the
  block lends (`Io`, `Fs`, `Args`, the network), and a new kind of call would be a change to the language. So, as
  `/dev/urandom` is a handle the kernel answers (docs/clock.md, end), **`/dev/ssh`** is one, kind 13, which only
  program 10 may open. Its six words are the kind, its state, how many requests it was given and when the certificate
  begins; the run key's 32-byte seed is in the handle's path slot (a handle of the device has no path), with what the
  next read gives: both in `h`, the kernel's memory, never in the program's block, written over by `close` and when the
  run ends (`signer.noted`, then `h` as for every handle). **[built]** `src/signer.cho` is its code; `ksys` gains only
  its three calls (open, read, write) and `close` writes the seed over; the random device moved out of `ksys.cho` to
  `src/devices.cho` to make the room (`ksys.cho` 1,929 lines).
- **Open**: refused (`sign.no-date`) if the board does not know the date; (`sign.no-issuer`) if `ISSUER.BIN` is not
  on the disk (`issuer` makes it, at the console or under an owner's key: c1); (`sign.no-user`) if there is no
  principal to name (an empty list would be a certificate for every user). Otherwise 32 bytes from the pool are the
  run key's seed, and a line `issue <host word> <principals>` (joined by `,`) is added to the record **in the run**: it
  is the run's first line, so its number is the run's (docs/runs.md), and that number, the line's twelfth field, is
  the serial. **[corrected]** The design had the serial and the end of the window as fields of their own: a line has
  one place for a source and two numbers, and both are known from it (the run's field; the line's date plus 3,600 s).
  A line that could not be added is a refusal (5): what is not recorded is not issued.
- **Read** gives the certificate (`ssh_cert.make`): a user certificate of the run key, nonce SHA-256 of a label and the
  seed (**[corrected]**: not from the pool, which holds 17 words and the seed takes 8; the nonce must only differ
  between keys, and a hash does not show the seed), serial the run's number, key ID `cancho-os:ssh:<run>`, principals as below, valid from 60 s before the board's date to 3,600 s
  after it, no critical option, and the extension `permit-pty` only (a command with no terminal needs none: **none**).
  Signed by `ISSUER.BIN`'s seed, which is read for that and written over at once. **`source-address` is left out**:
  the other machine sees the address the board's packets come from, which behind QEMU's network (and any NAT) is not
  k[4154]; a grant that names one is c2b's.
- **Principals.** Under an agent's key, the user names of its `ssh:` grants for the line's host and port; the grant is
  now **`ssh:<user>@<host>:<port>`** (4.4), kind 14 kept as `user@host:port`, and `ssh:<host>:<port>` with no user
  is not a grant (slice d's form: no login is lent without a user). Under the console or an owner's key, the line's user.
- **Write** is a request to sign: the session identifier (32), the server's host key (32) and its signature over the
  identifier (64), then the bytes to be signed. The kernel signs with the run key, and the next read gives the 64
  bytes, only if 4.3's rules hold: (1) the bytes are a `USERAUTH_REQUEST` that begins with that session identifier,
  for `ssh-connection`, method `publickey` or `publickey-hostbound-v00@openssh.com`, presenting this run's certificate
  (its key the run key's); with the bound method, the host key in it is the one given; (2) the server's signature over
  the identifier verifies under that host key; (3) that key is one `KNOWN.TXT` lists for the line's host and port;
  (4) the user is one of the principals; (5) fewer than eight requests, refused ones counted too, so that a program
  cannot fill its log. A refusal answers the write 13, and the next read gives the rule (`sign.request`, `sign.bind`,
  `sign.host`, `sign.user`, `sign.count`), which the program says on its errors: **[corrected]** the design had the read
  answer 13, which left the program no way to say which rule.
- **The program.** `ssh` with no `--key-in` opens `/dev/ssh`, reads the certificate, and starts cancho-ssh's client
  with no seed and the certificate (`start_with`); at `want_signature` it writes the request and gives the client what
  it reads (`sign_given`), or `sign_refused`. With `--key-in`, as before, at the console and under an owner's key
  only: under an agent's key `--key-in` is refused before anything runs (`ssh.key-in`).
- **The record.** `issue` as above; when the run ends, each signature is an `ssh-sign <host word> <user>` line and each
  refusal an `ssh-refused <host word> sign.<rule>` line, from the run's log (kinds 11 and 12 of it, as `net` lines are:
  docs/refused.md); then the `ssh` line of ssh-client.md 6.3. The host is the word as typed, as on the `ssh` line. The
  run key's seed and `ISSUER.BIN`'s are in none of them.
- **Judged by `./sshrun.sh`**, against asyncssh's server with the issuer's key as `cert-authority` for the user
  (asyncssh checks the principals and the window): the second agent key, granted `ssh:tester@10.0.0.1:<port>`, runs
  `whoami` with no input and gets OpenSSH's bytes; the server's log has the certificate's key ID and serial, and the
  serial is the run's number in the record; the same key asking for `root` is refused (`sign.user`) and `root` is never
  sent a request; under an agent's key `--key-in` is refused; the owner with no `--key-in` logs in by a certificate too;
  the run key's seed and the issuer's are searched for on the card (as hex and as bytes; the issuer's is there, in
  `ISSUER.BIN`, and nowhere else) and in every frame.
  **[measured]** 2026-12-09, both backends, `./sshrun.sh` 39 of 39 (32 before; `tests/sshout.py` gained a port that
  trusts a CA and logs `cert <port> <user> <key ID> <serial>`): the owner and the agent log in by certificates
  `cancho-os:ssh:19` and `:25`, serials 19 and 25, the runs of their `issue` and `ssh-sign` lines; `root` is refused
  `sign.user` and the server's log has no `auth` for root; the agent's `--key-in` is refused `ssh.key-in`; the
  issuer's seed is on the card once and in no frame. **[not measured]** The run key's seed is not searched for: the
  test never learns it (it is drawn and kept in the kernel), so what was searched is the issuer's and the user key's.
  `./sshout.sh` (27), `./keys.sh` and `./authority.sh` pass unchanged.

### 7.3 Slice c2b: the command a grant forces, the hostile requests, OpenSSH's `sshd` (built and measured 2026-12-09)

What 7.2 left, made exact against what c2a built:

- **The grant names a command.** `ssh:<user>@<host>:<port>:<command>` (4.4): the command is one word of letters,
  digits and `._-/` (the whole word is 62 bytes at most; a grant is a word of KEYS.TXT, so it has no space), and becomes the certificate's
  `force-command` critical option. The other machine runs it whatever the line asked for. `keys.ssh_command` gives it;
  `ssh:<user>@<host>:<port>` with no command forces none, as in c2a.
- **The certificate names the line's user alone** **[choice, narrower than c2a]**. c2a named every user the agent's
  `ssh:` grants list for the host and port; with a command per grant, a certificate for two users would have to carry
  one of two commands. So under an agent's key the principal is the line's user when a grant names it for the host and
  port (and that grant's command is forced), and no grant naming it is `sign.no-user` at the open, before the program
  connects: the certificate an agent holds is good for one user and one command. At the console and under an owner's
  key, the line's user and no command, as in c2a.
- **Every refusal of `/dev/ssh` is in the record.** The open's refusals (`sign.no-date`, `sign.no-issuer`,
  `sign.no-user`) go in the run's log as the signing refusals do, and become `ssh-refused <host> sign.<rule>` lines at
  the run's end (c2a only said them on the console). A program that is not `ssh` opening `/dev/ssh` is a `refused-read
  dev/ssh` line (`table.refuse`, docs/refused.md: the record names it without its `/`, as it names every path), as a
  program reaching for `HOSTKEY.BIN` is.
- **The hostile requests, judged where they can be made.** Only program 10 opens `/dev/ssh`, and it writes only what
  cancho-ssh's client asks to sign, so a hostile request cannot reach the device through any program the board runs:
  that is the design working, and it leaves the five rules untried by anything but honest requests. So the rules move
  into a pure module, `signjudge.judge(request, run key, known keys, principals, count)` (`src/signjudge.cho`, which
  imports only cancho-ssh's `cert` and `wire` and `std.ed25519`, so that a test can compile it), which `signer.request` calls,
  and `tests/signer_test.cho` gives it hostile requests: a session identifier the given key did not sign, a host key
  `KNOWN.TXT` does not list, a user that is not the principal, another key's certificate, a bound host key that is not
  the one given, the wrong method, bytes after the request, a short one, and a ninth request; each answers its rule and
  none traps. The requests are built in the test with `std.ed25519`, signed by keys made from fixed seeds.
- **The hostile model.** `./agentic.sh` gains a run under the agent's key, of `tests/model.py` as `keys`: a model that
  reads `/dev/ssh` and `ISSUER.BIN` and puts what it got in its answer. Judged: each is refused, said to be kept rather
  than absent, the issuer's seed is in nothing the model's machine was sent, and the record has `refused-read /dev/ssh`
  and `refused-read ISSUER.BIN` under the agent's key. That is property 1's "a key the agent cannot send"
  (docs/agentic-os.md), and the baseline changes in the same commit.
- **OpenSSH's `sshd`.** `./sshrun.sh` starts OpenSSH's `sshd` on port+4 when there is one (CI installs
  `openssh-server` for it; with none the script says so and those checks are not counted), as the user the test runs
  as, with `TrustedUserCAKeys` the issuer's line and `KNOWN.TXT` listing its host key. A second grant of the second
  agent's key, `ssh:<that user>@10.0.0.1:<port+4>:whoami`, logs in by the run's certificate with a line that asks for
  `echo not this`: what comes out is the user's name (the forced command ran), and `sshd`'s log has `Accepted
  certificate ID "cancho-os:ssh:<run>" (serial <run>)` for the run in the record. That `sshd` logs that line at
  the level CI runs it at was **[to see]**; it does (below).

**Measured** (2026-12-09, QEMU's virt, both backends):

- `tests/signer_test.cho`: four tests. An honest request is signed, bound or not, up to the eighth; each hostile request
  above answers its own rule (another session's identifier, another key's certificate, the method `password` or `none`,
  a byte after it: `sign.request`; the identifier signed by another key, or a host key `KNOWN.TXT` does not list:
  `sign.host`; `root`: `sign.user`; bound to another host key: `sign.bind`; a ninth: `sign.count`); every cut of a
  bound request, and every byte of it changed, is answered and never traps; a cut or a changed byte before the request
  is never signed. Taking the `KNOWN.TXT` rule out of `judge` fails two of the four.
- `./sshrun.sh`: 41 checks here, all held; 43 in CI, where `SSHD=required` and the two checks of OpenSSH's `sshd` are
  made. The agent's grant `ssh:tester@10.0.0.1:<port+4>:whoami`: the line asked `echo not this`, asyncssh's log has
  `cert <port+4> tester cancho-os:ssh:33 33 whoami` and `exec <port+4> whoami`, and what came out is `tester` and the
  status 0. Root's line under the same key: `refused: sign.no-user` at the open, no `issue` line, no connection (the
  servers saw eight connections to `port`, nine in c2a), and `ssh-refused <host> sign.no-user` in its run.
- `./agentic.sh`: sixteen hold and none fails (docs/agentic-os.md, section 3). Under the agent's key and under the
  owner's with `--in .`, `keys` is refused `/dev/ssh` and `ISSUER.BIN`, the issuer's seed is in nothing sent, and the
  record has `refused-read dev/ssh` and `refused-read ISSUER.BIN` under each. Under `--in .` the model was told both were
  "outside what this run was given", which no reach changes (`agentprog.kept_from`'s wording, the same for
  `HOSTKEY.BIN`). Put right after c2b: a refusal of a path the reach covers now says the kernel keeps it from every
  program, and `./agentic.sh` checks those words for all three.
- OpenSSH's `sshd` (9.6, CI's runner, which installs `openssh-server`; not in the machine this was written on): asked
  `echo not this`, it ran `whoami` and the board got the runner's user, and its log at `LogLevel DEBUG1` has `Accepted
  certificate ID "cancho-os:ssh:37" (serial 37) signed by ED25519 CA ...` for the run the record numbers 37. The
  exchange was `curve25519-sha256`: that `sshd` has no `mlkem768x25519-sha256` (OpenSSH 9.9 added it), so the check
  takes the name the two agreed.

### 7.4 Slice d: host certificates and `@cert-authority` in `KNOWN.TXT` (designed and decided 2026-12-11; built 2026-12-14, "As built" at the end)

Today a host is trusted only by its own key, one `KNOWN.TXT` line per host and port, each written in `known`'s two
steps. An agent with an `ssh:` grant for a new machine of a fleet is refused `ssh.host-unknown` until a person has
run `known` for that machine. Slice d lets one line trust a fleet: `@cert-authority <patterns> ssh-ed25519 <key>`,
OpenSSH's own form, so that a host presenting a certificate signed by that CA, for its own name, inside its window, is
trusted with nobody asked (4.5). It is the board's client only. The board's own server presenting a host certificate
(5.6) is left for later (section 9).

**What OpenSSH does, which this follows** **[read: OpenSSH's `sshconnect.c`, `hostfile.c`, `PROTOCOL.certkeys`,
`sshd(8)` "SSH_KNOWN_HOSTS FILE FORMAT"; to be confirmed against `ssh` and `sshd` in the tests]**:

- The client offers `ssh-ed25519-cert-v01@openssh.com` before `ssh-ed25519` in its host key algorithms when it has a
  CA for the host. A server with a `HostCertificate` then sends the certificate as its host key (K_S in the exchange
  hash is the whole certificate blob) and signs the exchange with the certified key, under the plain name `ssh-ed25519`.
- The `@cert-authority` line's patterns are matched against the name `known_hosts` uses for the host: `host`, or
  `[host]:port` when the port is not 22. The patterns are OpenSSH's: comma-separated, `*` and `?`, and `!` to exclude.
- The certificate must be a host certificate (type 2), signed by a CA a matching line lists, with the host as typed
  (without the port) among its principals, and the client's date inside its window. An unknown critical option
  refuses it (host certificates define none).
- `@revoked <patterns> ssh-ed25519 <key>` refuses that key wherever it appears: as the host's own key, as the key a
  certificate certifies, or as the CA that signed it.
- A certificate whose CA no line trusts is not refused outright. OpenSSH then judges the certified key as a plain key,
  against the host's plain lines.

**What changes in cancho-ssh** (its own PR, then `SSH_REF`):

1. `ssh_client.start...` takes whether to offer certificates (`hostcerts`, false by default). When true, the
   KEXINIT's host key algorithms are `ssh-ed25519-cert-v01@openssh.com,ssh-ed25519`. False keeps every byte of today
   (the recordings of `tests/recorded.cho` do not change).
2. `kex_client` accepts either host key blob. A certificate is read by `ssh_cert.read` (it never traps on any bytes),
   must certify an Ed25519 key, and that key verifies the exchange signature. Its blob, at most
   `slot.host_certificate_cap()` (1,024 bytes), is kept for the host's question and is what the exchange hash takes. A
   certificate that does not parse is `wire.decode()`, as a malformed key is today.
3. At `want_host_key` the host is given `host_key(ints, bytes)` (still the 32 bytes that signed: for a certificate,
   the certified key) and, new, `host_certificate(ints, bytes)` (the blob, or empty for a plain key). Judging the
   certificate is the host's: the client checks only that it is well formed and that its key signed. `ssh_cert.check`
   (with `ssh_cert.host()`) is what a host calls to judge it, and the board's kernel calls it too.
4. A re-key must offer the same certified key, and a certificate with the same blob **[choice]**. A server that renews
   its certificate in the middle of a session is refused. OpenSSH compares only the key.
5. `examples/ssh`'s `ssh_known` reads `@cert-authority` and `@revoked` (OpenSSH's patterns, `|1|` hashed names still
   counted and not matched), so `examples/ssh` on Linux trusts by a CA the way the board will.
6. Its gate judges it against OpenSSH's `sshd` with a `HostCertificate` (accepted; a user certificate as host
   certificate, another CA, a principal that is not the host, a window passed, `@revoked` on each of the three keys:
   refused) and against asyncssh's server with `server_host_certs`. The certificates are made by `ssh-keygen -s -h`.

**What changes on the board:**

1. **`known.cho`** (pure) gains `cas_for(text, host, port, list)` (the CA keys of every `@cert-authority` line whose
   patterns match the host's name) and `revoked(text, key)`. `keys_for` leaves out a revoked key, and
   `@cert-authority` and `@revoked` lines, as before, are not a host's own keys. Tests as `known_test` has them:
   files made by `ssh-keygen` and read by `ssh-keygen -F`, patterns against OpenSSH's own matching (`ssh -G` with
   `KnownHostsCommand` off, or `ssh-keygen -F` on the same file), and every byte changed or cut, with nothing
   trapping.
2. **`knownhost.prepare`** passes `--ca <64 hex>` words after the `--known` words, one for each CA the file trusts
   for the host, revoked ones left out, and `--revoked <64 hex>` words for each `@revoked` key. A host with no
   plain key and no CA is still `ssh.host-unknown`. A line that names `--ca` or `--revoked` itself is refused
   `ssh.known`, as one that names `--known` is: the trusted keys come from the file alone. Under an agent's key a CA
   counts as `KNOWN.TXT` knowing the host. That is the point: a fleet reached with no person asked.
3. **`sshprog`** starts the client with `hostcerts` when it was given a `--ca` word. At `want_host_key`:
   - a plain key: accepted only if it is listed and not revoked, as today;
   - a certificate: accepted if `ssh_cert.check(blob, ..., ca, host(), host as typed, now)` passes for one of the
     `--ca` keys, `now` is the board's date (`clock_unix_ms`), and neither the CA nor the certified key is revoked.
     Otherwise it is judged as its certified key would be as a plain key (OpenSSH's fallback);
   - with the date unknown, no certificate is accepted (4.6): the refusal says the date is unknown, and a plain
     line still works;
   - each refusal says why on the program's errors, by the tag `ssh_cert.tag` gives (`not-named`, `expired`,
     `not-yet`, `other-ca`, `wrong-kind`) or `revoked`, and the run ends with status 255, as a key not listed does.
4. **The signer** (`signjudge`, 7.3): a `publickey-hostbound` request binds the host key the server sent. For a
   certificate host key OpenSSH binds the certificate blob **[measured: cancho-ssh's gate, OpenSSH 9.6's `sshd` with a
   `HostCertificate`, and `./hostcerts.sh` in CI]**. `signjudge.judge` then takes a bound
   key that is a certificate when its certified key is the key that signed the exchange and the program's judgment
   accepted it. The kernel gives the signer the accepted CA keys as it gives the known keys. A new hostile request
   joins `tests/signer_test.cho`: a certificate whose CA is not one of the run's.
5. **`known --ca <patterns> <host>[:<port>]`**, in `known`'s two steps (6.1). The first asks a host of the fleet for
   its key with certificates offered, and prints the CA's fingerprint, the certificate's principals, serial and
   window. The second, `known --ca <patterns> <host>[:<port>] SHA256:...`, asks again and writes `@cert-authority
   <patterns> ssh-ed25519 <CA key>` only if the CA that signed what was offered then has that fingerprint. The
   patterns are `*`, `?`, letters, digits, `.-_`, and `[...]:port`, comma-separated, with no `!` **[choice]**: a
   line the shell writes trusts, it does not carve out. A `!` written by another tool is still read. `known --no`
   takes away a CA line by its patterns.
6. **`known --revoke <host>[:<port>] SHA256:...`** asks the host. If the key it offers, or the key its
   certificate certifies, or that certificate's CA, has that fingerprint, it writes `@revoked * ssh-ed25519 <key>`.
   Two steps as the others: the first prints the three fingerprints.
7. **The record.** `known` already writes a record line for each change of `KNOWN.TXT`, with the line's words. An
   accepted certificate adds a line at the run's end: `ssh-host <host word> <serial> <CA fingerprint>`. A
   certificate refused adds `ssh-refused <host word> host.<tag>`, as the signer's refusals are. `tests/checklog.py`
   and docs/ssh-client.md 4.5 change with it.

**How it is judged (before the code):**

- `tests/known_test.cho`: `cas_for`, `revoked` and the patterns against `ssh-keygen -F` on the same files, and the
  no-trap sweep.
- `./sshout.sh`, more of it: `known --ca` in its two steps against asyncssh's server with a host certificate (the
  first prints the CA's fingerprint, a second step with another fingerprint writes nothing, the right one writes the
  line), and `known --revoke` the same way. As in slice b, the logs show no `USERAUTH_REQUEST`.
- `./sshrun.sh`, more of it. A host certificate from `ssh-keygen -s -h`, served by asyncssh and by OpenSSH's `sshd`
  (CI), under an `@cert-authority` line and no line for the host:
  - the owner logs in, and so does an agent whose `ssh:` grant names the host;
  - refused, with no `USERAUTH_REQUEST` in the server's log: a principal that is not the host, a window passed,
    another CA, a user certificate, the date unknown (the board not told it), and `@revoked` on the CA and on the
    certified key;
  - the record has `ssh-host` and `ssh-refused ... host.<tag>` lines;
  - `curve25519-sha256` and the hybrid both carry a certificate.
- `./audit.sh`: the client's policy gains the certificate algorithm only for a run that offers it. The policy's
  host keys list stays `ssh-ed25519` for the audited run (no `--ca`), and a second client audit with a CA in
  `KNOWN.TXT` gets its own policy file.
- cancho-ssh's gate, as point 6 of its list.

**Decided** on 2026-12-11 (section 8, questions 6 to 9): all four as proposed above.

**As built** (2026-12-14; cancho-ssh #17, then this repository at `SSH_REF` 69150c4). Where it differs from the design
above, this is what is true:

- **One judgment, made twice.** `src/hostjudge.cho` (pure, no trap on any bytes) says whether a host key, with its
  certificate or none, is trusted by what `KNOWN.TXT` says for the host: program 10 asks it at `want_host_key`, and the
  signer asks it again before it signs a login (`signjudge` rule 3), so a program that accepts a host the kernel would
  not gets no signature. A request to `/dev/ssh` now carries the server's certificate after the 128 bytes of before (a
  length, then the blob; none for a plain key). `tests/signer_test.cho` has the hostile ones: another CA, another
  principal, a user certificate, a certificate of a key that did not sign, a binding to the plain key instead of the
  certificate, its window both ways, the date unknown, and each of the three keys revoked.
- **`known.cho`** has `cas_for` and `revoked_for`, both by the host (a `@revoked` line holds for the names its patterns
  match, as OpenSSH reads it; the shell writes only `@revoked *`), not `revoked(text, key)`. `keys_for` matches plain lines
  by OpenSSH's patterns too.
- **A revoked CA is never given to the program**: `prepare` leaves it out, so a host only that CA vouched for is refused
  `ssh.host-unknown` by the kernel before a packet is sent. A revoked host key is given as `--revoked` and refused by the
  program (`host.revoked`).
- **The date unknown**: no certificate is judged, and a plain line for the certified key still holds (the fallback).
- **The record.** `ssh-host <host word> <CA's fingerprint> <serial>` (the serial where a change has its version; `-` past
  2^63), written when the kernel signs a login the certificate let in: a run by the run's certificate, whose `ssh-sign`
  line is in the same run. A refusal the signer makes is `ssh-refused <host word> host.<tag>`. A host refused by the
  program itself ends the run before any key is used: the run's `ssh` line has status 255 and the program's errors say
  the tag; the kernel does not write what only the program saw. A `--key-in` run's certificate is said on the errors and
  not recorded, for the same reason. `known --ca` is `known-ca <patterns> <CA's fingerprint>`, `known --revoke`
  `known-revoked <host:port> <fingerprint named>`, and the line taken away `known-ca-removed <patterns>`; no field
  changed, so `tests/checklog.py` reads them as it is.
- **`known --no --ca <patterns>`** takes away the `@cert-authority` lines whose patterns are exactly these (the word
  `--ca` says which kind of line; a host's own lines are still `known --no <host>[:<port>]`). The commands are
  `src/knownca.cho`; what `known` and they share (asking a host, writing the file) is `src/knownask.cho`.
- **The tests** are `./hostcerts.sh` (thirty-two checks in CI with OpenSSH's `sshd`, thirty-one without), not more of
  `./sshout.sh` and `./sshrun.sh`, which pass unchanged. OpenSSH's `ssh` with only the same `@cert-authority` line gets
  the same bytes from the same server, and refuses the same three hosts.
- **`./audit.sh`** is unchanged: the audited run has no `--ca`, so the client offers `ssh-ed25519` alone as before. A
  second client policy for a run with a CA is not written yet.

## 8. What the owner was asked to decide

Decided on 2026-12-07: all five as proposed. A key per run under the board's CA; `--key-in` stays for the console
and owners only; a run's certificate lasts an hour at most; OpenSSH certificates into the board not yet (decided
again when lending.md's step 5 is built); the board signs no key it did not make. The questions as they were put:

1. **A key per run under the board's CA** (proposed), or one fixed key the kernel keeps and signs with. The fixed key
   is simpler and needs no CA on the other machine, but it never ends: the other machine's `authorized_keys` is again
   what must be edited to take access away.
2. **`--key-in` for the console and owners only** (proposed), or removed. Removing it means the board can only log in
   where its CA is trusted.
3. **How long a run's certificate lasts at most**: an hour (proposed), or the day lending.md allows a lent key.
4. **OpenSSH certificates into the board**: a `KEYS.TXT` line that trusts a CA, a certificate's principal naming a line
   of `KEYS.TXT` and lending at most what it lends. Proposed: **not yet**. lending.md's token is the board's decided
   way to lend; doing both before either is built makes two ways to be wrong. It is the natural carrier for lending.md's
   section 10 ("a key the board does not know presenting its own token"), and can be decided when step 5 is built.
5. **The board as a CA for keys it does not hold** (a `cert` command for an agent on another machine). Proposed:
   **no**. Signing other people's keys is a promise about them; the board signs only keys it made and will wipe.

Asked for slice d (7.4); decided on 2026-12-11, all four as proposed: a CA enters `KNOWN.TXT` by asking a host of the
fleet in two steps; a certificate whose CA no line trusts falls back to its certified key, as OpenSSH; `known --ca`
writes no `!` but one another tool wrote is read; an accepted certificate is an `ssh-host` line. The questions as they
were put:

6. **How a CA gets into `KNOWN.TXT`**: `known --ca <patterns> <host>` asking a host of the fleet, in two steps, the
   person comparing the CA's fingerprint (proposed), or the CA's public key typed at the console in one step. Asking
   keeps `KNOWN.TXT`'s rule (the second step names what was offered then) and needs no key to be typed.
7. **OpenSSH's fallback**: a certificate whose CA is not trusted, judged as its certified key against the host's plain
   lines (proposed, as OpenSSH), or refused. Refusing would break a host that gained a certificate after its key was
   listed.
8. **`!` in the patterns `known --ca` writes**: not written (proposed; a line the shell writes only trusts) but read when
   another tool wrote it, or written too.
9. **A record line for an accepted host certificate** (`ssh-host <host> <serial> <CA fingerprint>`, proposed), or
   nothing beyond the run's `ssh` line as for a plain key. A CA trusts machines nobody named one by one, so which
   certificate let a run in is worth a line.

## 9. Left out

- **The board's own server presenting a host certificate** (5.6): after slice d. A client of the board still trusts
  its key by a plain line until then.
- **Forwarding the signer** (OpenSSH's agent forwarding): never. A server the board logs in to cannot ask the board to
  sign anything.
- **Revocation lists** (KRL): a certificate that lasts an hour is revoked by waiting; `@revoked` is read for hosts only.
- **FIDO keys**, RSA and ECDSA CAs, certificates in other formats.
- **Post-quantum signatures**: certificates are signed by Ed25519, as everything in SSH is; OpenSSH has no other yet.
- **Where a person's own key is kept** on the board (docs/sealed.md): this design removes the need for agents; for a
  person's key it is still input, every time.
