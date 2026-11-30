# Installing a program: `pkg`

Written 2026-11-30, before any code for it, at the owner's question ("could we have an apt-like tool?"). It is built on three
things not yet there: programs loaded from the card and kept apart by the processor (docs/loaded-programs.md), TLS on the board
(#56), and the signed images of docs/release.md. Nothing here starts before the first.

## 1. What apt does, and what this keeps of it

apt fetches a signed index, resolves dependencies, downloads packages, checks them, runs their scripts as root, and records
what it did. Of that, this keeps the signed index, the check and the record. It drops the rest, for reasons of this system:

- **No dependencies.** A program file is one static executable (cancho's `--program`): what it uses of libraries was compiled
  into it. Libraries are cancho's own package system's business, at build time (`cancho add`, `cancho install`, cancho's
  `docs/package-system.md`), not the board's.
- **No scripts.** Installing is copying files and checking a signature; nothing of the package runs until it is run. (cancho's
  package system has the same rule: no code runs to resolve a dependency.)
- **No root.** Installing never widens what anyone may do: a program can do what its row says and the key that runs it is
  granted (docs/loaded-programs.md section 6), whoever installed it.

## 2. What a package is

What docs/loaded-programs.md section 4 puts on the card, and a line of the index:

| | |
|---|---|
| `NAME.ELF`, `NAME.ROW`, `NAME.SIG` | the program, its row, the publisher's signature over both |
| the index's line | the name, the version, the SHA-256 of each file, the row's text, a one-line description, where the files are |

**The index** is a file signed by the publisher (`ssh-keygen -Y sign -n cancho-os-index`), published as an OCI artifact with
cancho-oci beside the release images (docs/release.md), so the same registry, signature and tools serve both. The board knows
which publishers it trusts from `KEYS.TXT`: a new word, `publisher ssh-ed25519 ... name`.

## 3. The commands

| | |
|---|---|
| `pkg update` | fetch the index of each publisher, check its signature, keep it as `PKG/INDEX.<publisher>` |
| `pkg search WORD` | names and descriptions that hold the word |
| `pkg show NAME` | the version, the files' hashes, the publisher, and **the row**: what the program can reach, before it is on the board |
| `pkg install NAME` | fetch the three files, check each hash against the index and the signature against the publisher's key, write them to `PROGRAMS/` (one `put` each, so each is versioned in `OLD` and recorded) |
| `pkg remove NAME` | `remove` of the three (kept in `OLD`, as any file) |
| `pkg list` | what is installed, with its version and publisher, and whether an update has a wider row |

`pkg` is itself a program (built in until loaded programs exist, then a program file like any other), so it is held to its own
row: it may connect to the publishers' registries and write `PROGRAMS/` and `PKG/`, and nothing else.

## 4. Agents first

- Every answer is one JSON line (as the tools' are), so an agent reads `pkg show` and decides.
- **A wider row is a decision, not an update.** When a new version asks for more than the installed one (a new directory, a new
  host), `pkg install` refuses unless asked with `--wider`, and says which labels are new. An agent can update freely within what
  was approved; a person approves the rest.
- An agent's key may install only into directories its grants let it write, and the programs it installs run with its grants,
  never more.
- The record says who installed what, from which publisher, at which hash (`pkg-install`, `pkg-remove` lines in `LOG.TXT`).

## 5. Steps

1. After loaded programs' slice 5 (a program file run by name from the card): `pkg install` from files already on the card (no
   network): the hash and signature checks, the refusals, the record. Judged by `ssh-keygen -Y verify` agreeing with the kernel
   on every file, and a file changed by one byte refused.
2. The index, built and signed by a workflow of cancho-tools with cancho-oci; `pkg update` over plain HTTP from a registry in
   QEMU's network.
3. Over HTTPS, once the board has TLS (#56); then on the Pi 4.
4. The tools themselves as packages, out of the image.

## 6. Not here

Building on the board (cancho-os#35), so a package is always built elsewhere; a mirror or a cache between boards; packages for
hosted machines (cancho-oci's images are that already).
