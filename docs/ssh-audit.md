# The board's SSH, audited

ssh-audit (https://github.com/jtesta/ssh-audit, the tool behind ssh-audit.com) reads what an SSH server or client
offers before a key exchange and judges each algorithm. The website can only reach a public address, which the board
does not have. The tool itself, run beside QEMU, reaches both sides of the board: its server (port 22, cancho-ssh's
`server`) and its client (program 10, `ssh`, cancho-ssh's `client`; `ssh-audit -c` is a server that only listens).
`./audit.sh` does that, and CI runs it.

## 1. What it found first

Measured on 2026-12-10 in QEMU (`virt`, the native build), ssh-audit 3.9.0 (the version pip gave; this line said 3.3,
which was wrong), before the changes below:

| | server | client |
|---|---|---|
| key exchange | `mlkem768x25519-sha256`, `curve25519-sha256`, `curve25519-sha256@libssh.org`, `kex-strict-s-v00` | the same, `kex-strict-c-v00` |
| host key | `ssh-ed25519` | `ssh-ed25519` |
| ciphers | `chacha20-poly1305@openssh.com`, `aes256-gcm@openssh.com` | the same |
| MACs | `hmac-sha2-256` | `hmac-sha2-256`, `hmac-sha2-512` |
| `[fail]` | none | none |
| `[warn]` | the two curve25519 exchanges (no post-quantum protection); `hmac-sha2-256` (encrypt-and-MAC) | the same, and `hmac-sha2-512` |

ssh-audit's built-in policies "Hardened OpenSSH Server v9.9" and "Hardened Ubuntu Server 26.04 LTS" both failed it,
for things the board leaves out on purpose (cancho-ssh's docs/design.md section 3: one of each, a second algorithm is
a second thing to get wrong): no RSA host key, no `aes128-gcm` or AES-CTR, no `sntrup761x25519-sha512`, no
`ext-info-s`; and for the MACs above. Ubuntu 26.04's policy also rejects the curve25519 exchanges. Those policies
describe what a general server should offer, not what this one chose, so the CI check is a policy of its own (section 3).

The same run showed something ssh-audit does not look for: the client's key, typed at the console after
`ssh ... --key-in`, was echoed there, so its 64 hexadecimal digits were in the console's log.

## 2. What changed, and what was kept

- **The MAC names.** Both ciphers are AEAD and carry their own tag; the MAC agreed beside them is never used (OpenSSH's
  PROTOCOL.chacha20poly1305). The names were listed only because a peer may refuse a list with nothing in common. Now
  both sides list `hmac-sha2-256-etm@openssh.com, hmac-sha2-512-etm@openssh.com`, so the audit has no encrypt-and-MAC
  name to warn of. That is cancho-ssh's change (its PR #16, `SSH_REF`); its gate's interop stage, and its recording
  made again, show OpenSSH, Dropbear, asyncssh and paramiko agreeing with these names alone.
- **The curve25519 exchanges are kept** (the owner's decision, 2026-12-10). `mlkem768x25519-sha256` is offered first,
  so a peer that has it gets it. Without the two curve25519 names, every OpenSSH before 9.9 could no longer log in to the
  board or be logged into by it. That includes Ubuntu 24.04's 9.6, which CI's runner has and which `./sshrun.sh` logs in
  with. asyncssh, Dropbear and paramiko builds without ML-KEM would be locked out too. The cost is ssh-audit's two
  `[warn]` lines, one for each name. A session that agrees one of these exchanges is open to a future quantum computer
  recording it now and breaking it later. `ssh --pq require` (cancho-ssh's client) refuses that for one connection.
  The server has no such switch.
- **The key is not shown at the console.** `ksys.key` no longer echoes the input of a program whose only input is a
  secret: `fetch --header-in`, `agent --key-in`, `ssh --key-in` (`ksys.secret_input`). It still echoes each line's
  end. `./sshrun.sh` checks that the seed it types is nowhere in what the console said. Over SSH nothing was ever
  echoed.

## 3. The check

`./audit.sh DISK [PORT]` boots the kernel in QEMU and audits both sides twice:

1. Alone. No line may be `[fail]`, and the only `[warn]` lines may be the two curve25519 exchanges of section 2. Any
   other warning fails the check, including a new one from a newer ssh-audit: the warning is then read, and either the
   board changes or this document says why it does not.
2. Against `tests/audit/server.policy` and `tests/audit/client.policy`. Each is written by hand. Every list must
   match exactly and in order: exchanges, host keys, ciphers, MACs and compression. The banner `SSH-2.0-cancho_0.1`
   must match too. A change to any list is a decision made in cancho-ssh, and the policy changes in the same pull
   request that moves `SSH_REF`.

The seventh check is that the key typed at the console was not shown there. CI runs the script on shard 3 with the
version of ssh-audit pip gives, and counts seven `ok`.

**Measured** on 2026-12-10 in QEMU, with cancho-ssh at `054b58f` (merged as `ce747c0`, the same tree) and ssh-audit 3.9.0:

- `./audit.sh` gave seven `ok` on the LLVM build.
- Each side now offers the MACs `hmac-sha2-256-etm@openssh.com` and `hmac-sha2-512-etm@openssh.com`, both `[info]`. Its
  only `[warn]` lines are the two curve25519 exchanges. Each side passes its policy ("Result: Passed").
- On the native build the same kernel source passed `./sshrun.sh` 42 of 42, and so did the LLVM build. The two sshd
  checks are not made where no sshd is installed; CI has one and counts 44.
- The warning check bites. Run on section 1's server output, it finds one warning more than the curve25519 two,
  `hmac-sha2-256`, and would fail.
- After both merges, on `main` (cancho-os `013f92b`, cancho-ssh `ce747c0`), the native build gave seven `ok` with the
  same lists: the only `[warn]` lines were the curve25519 two, and both policies passed.
