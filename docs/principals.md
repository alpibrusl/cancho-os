# Who is on the machine, and where their things are

> **Status: design only (2026-12-05). Nothing here is built.** Asked for by the owner the day a keyboard and a
> monitor were first used on the Pi 4: "should we also consider a directory hierarchy and users (agents mostly and
> maybe a human admin)?" Sections 1 and 2 are what there is, *read* from this repository. Section 3 is the
> principle, 4 the proposal, 5 what it breaks, 6 an order, 7 what the owner decides, 8 what is left out.

## 1. What there is

- **Who is a key** (docs/permissions.md). A line of `KEYS.TXT` is `owner`, `reader` or `agent`, then an ed25519
  key. The console is nobody's key and may do everything. There are no names: the words after an agent's grants
  are "for people" and the record names a key by sixteen digits.
- **What a key may do is grants on directories**: `read:`, `write:`, `own:`, `net:`, `listen:`, `undo:`,
  `answer:<kind>:`, each with a path, a host or a port. Four grants a key. A `program NAME.ELF` line lends an
  answer to a program file.
- **Where things are is whatever was typed.** Tests and the demo use `WORK`, `WORK/OUT`, `DOCS`. Nothing says
  where an agent's things go.
- **The kernel's own files sit at the top**, among everything else, each guarded by its name: `KEYS.TXT`,
  `BOOT.TXT`, `APPROVED.TXT`, `LOG.TXT`, `HOSTKEY.BIN`, the directory `OLD` (`kept_name`, `boot_name`, `secret`
  in `src/files.cho`). So do program files and their rows (`NAME.ELF`, `NAME.ROW`).
- **The firmware's files are at the top too** and cannot be anywhere else: `KERNEL8.IMG`, `CONFIG.TXT`,
  `CMDLINE.TXT`, `start4.elf`, the device trees. The firmware reads them before any kernel runs.
- **Hardware is the console's.** `pci`, `usb`, `usb bus`, `servo`, `arm`, `screen`, `wifi join` are typed at the
  console: over SSH they were answered "unknown command" on this day, under an owner's key. An agent's key runs
  the tools and nothing else.
- **One console, two ways in since 0.0.101**: the serial line and a USB keyboard feed the same line, and the
  serial line and a monitor show the same text.

## 2. What is wrong with it

1. **The top directory is three things at once**: what the firmware needs, what the kernel keeps, and whatever
   people and agents put there. docs/answers.md already had to say why a file with no row is not asked: "a key
   that may write the top directory could put one there".
2. **A protected name is a list in the code.** Every new file of the kernel's (a Wi-Fi key is the next one) is
   another name to guard in three functions.
3. **An agent has no place.** Its grants are right only if the person who typed them chose well, each time.
4. **Hardware cannot be lent.** An agent that should read an arm has to be at the console, which is where
   everything is allowed. That is the opposite of what a key is for.
5. **Nobody is named.** `runs` and the record say `key:da8e761b716a82a8`. With two agents that is readable; with
   ten it is not.
6. **Two people at one console cannot tell.** The owner typed on the keyboard while an agent typed down the
   serial line, into the same line.

## 3. The principle

Not Unix's. No user ids, no groups, no passwords, no mode bits on files, no root that is a user.

- **A principal is a key.** A person, an agent, a program a person approved: each is a key or a file's hash, and
  nothing else proves who is asking.
- **Authority is what was lent**, by a line somebody above wrote, and is always narrower than what the lender
  holds. There is no ambient right that comes from being "a user of this machine".
- **A place is a grant too.** A home is not a property of a user: it is a directory a key was lent, like any other.
- **The machine's parts are lent like its files.** The servo bus, the USB controller, the screen: a key holds
  them or does not, and the record says who used them.
- **A person lends and is not asked** (docs/independent.md). An admin is the key at the top of the lending, not
  somebody who approves each step.

## 4. Proposed

### 4.1 The card's tree

```
/                 what the firmware reads, and nothing else new: KERNEL8.IMG, CONFIG.TXT, start4.elf, ...
SYS/              the kernel's own. No grant can name it or anything under it.
  KEYS.TXT  BOOT.TXT  APPROVED.TXT  LOG.TXT  HOSTKEY.BIN  (later: a Wi-Fi key, docs/sealed.md)
  OLD/            the versions of every file
PROGRAMS/         program files and their rows: NAME.ELF, NAME.ROW
HOME/<name>/      one directory a principal: what it makes, its drafts, what it was told to keep
SHARED/           what several are lent: the work itself
```

- **`SYS` is one rule in place of a list of names**: a path under it is the kernel's. `kept_name`, `boot_name`
  and `secret` keep guarding the top's firmware files and, inside `SYS`, say which file is which.
- **The firmware's files stay where they are.** A second partition for everything else would keep the first one
  to the firmware alone; that is a bigger step and is not proposed here (section 8).
- **A line that runs `NAME.ELF` looks in `PROGRAMS`**, never in the directory a key happens to be able to write.
  Writing there is its own grant.

### 4.2 A principal has a name

A word of its line in `KEYS.TXT`, before the key:

```
owner  alfonso  ssh-ed25519 AAAA...
agent  builder  ssh-ed25519 AAAA...  home  read:SHARED/SPEC  write:SHARED/OUT  use:servo-read
agent  checker  ssh-ed25519 AAAA...  home  read:SHARED  answer:undo:SHARED/OUT
```

- **A name is a label, the key is who.** Letters, digits and `-`, twelve at most, no two lines the same. The
  record keeps the key's digits and adds the name beside them; `runs`, `asks`, `programs` print the name.
- **`home`** is one word for "`write:` and `own:` on `HOME/<name>`", and the directory is made when the line is
  first read. A key without the word has no place of its own.
- **The roles stay three.** An owner holds everything but `SYS`'s secrets and what only the console does. A
  reader reads. An agent holds its grants. "Admin" is an owner's key: no fourth role.

### 4.3 The machine's parts are lent

One new kind of grant, `use:<part>`:

| word | lends | today |
|---|---|---|
| `use:servo-read` | `servo scan`, `servo pos`, and to a program a handle on the bus that passes pings and reads only | console |
| `use:servo-write` | a handle that passes every packet. **Not built until the safety core's sending side exists**, and then lent to that one program | nothing |
| `use:usb` | `pci`, `usb`, `usb bus`, `usb keyboard`: the controller reset, the bus chosen | console |
| `use:screen` | `screen on` | console |
| `use:net-join` | `wifi join`, `net eth`, `net dhcp` | console |

- **The kernel checks the packet, not the program**: a `servo-read` handle refuses any instruction that is not a
  ping or a read, as `board/busbridge.py` does today. So "nothing moves a servo" stays the kernel's to say,
  whatever was lent.
- **`arm pose` and `arm check` leave the kernel** for a program of cancho-robot's that is lent `use:servo-read`
  (the owner asked whether they belong in the OS: they do not; they know one arm's shape). That is its own
  design and is only named here.
- **One holder at a time** for a part whose state is the whole machine's (the controller, the bus chosen): a
  second key is told who holds it.

### 4.4 Lending down

This is step F of docs/independent.md (#110), and this design only fixes its shape:

- A key that holds something writes a line for another key with **less**: fewer paths, fewer parts, a day it
  ends (`until:`). The line says who lent it (`from:<name>`).
- **Taking back takes the whole branch**: a lender's line removed, or ended, ends every line lent from it.
- So the tree of principals is: the console, owners, the agents owners lent to, the agents those lent to. Nobody
  is asked on the way down; the record has the chain.

### 4.5 One console, and who is at it

- The console stays one: a keyboard and a monitor are the same console the serial line reaches.
- **It says when its other way in is used**: a line typed on one way in is marked on the other
  (`[keyboard]`, `[serial]`), and a line is taken whole from one way in at a time, so two typists cannot mix
  letters.
- **The console is still nobody's key.** Whoever can touch the board is the owner of the board; that is not
  changed here.

## 5. What it breaks

- **Every path the suites know.** `KEYS.TXT`, `BOOT.TXT`, `LOG.TXT`, `OLD/...` appear in most of the test scripts
  and in `tests/checklog.py`. Moving them is one change with all of them, or it is done by reading both places
  for a time (section 7, decision 2).
- **Cards that exist.** One real card holds 0.0.92 with its files at the top. A kernel that looks only in `SYS`
  finds no keys there and lets nobody in over SSH.
- **The record's lines** gain a name. Its fields are what other tools read (CLAUDE.md): the name goes in a new
  last field, as the run did, and a reader takes both lengths.
- **`KEYS.TXT`'s line** gains a word before the key. A line without a name must keep working, named by its
  key's first digits.
- **The grant's room**: four grants a key is too few once `home`, `use:` and lending exist.

## 6. An order

Each step is useful alone and none needs the next.

1. **Names**: the word in `KEYS.TXT`, the record's field, `runs` and `asks` printing it. No file moves.
2. **`home`**: the word, the directory made, `HOME/<name>`.
3. **`use:`** for what exists: `servo-read`, `usb`, `screen`, `net-join`, for the shell's commands over SSH.
4. **`PROGRAMS`**: where a program file is looked for.
5. **`SYS`**: the kernel's files move, with the old places read for one version.
6. **The bus as a handle** for a program, and the arm's commands out to cancho-robot (their own design).
7. **Lending down** (#110).
8. **The console's two ways in told apart.**

## 7. For the owner to decide

1. **Is a name wanted at all**, or is a key's digits enough and the words after the grants stay "for people"?
   Recommended: a name. Ten agents cannot be told apart by digits.
2. **Does `SYS` happen, and how**: at once with every test changed, or both places read for one version and the
   old one refused after. Recommended: both for one version; a card in the field is otherwise locked out.
3. **Does an owner hold every `use:`** without a word, as it holds every path today? Recommended: yes for
   `usb`, `screen`, `net-join` and `servo-read`; **no for `servo-write`**, which only its one program should hold.
4. **May an agent be lent `use:usb`**: a reset of the controller takes the keyboard and the bus from everybody.
   Recommended: yes, it is a grant like another, and the record says who.
5. **Whether a reader's role is still needed** once an agent with only `read:` grants exists. Recommended: keep
   it; it reads everything, which no grant says today.
6. **How many grants a line may hold.** Recommended: twelve.

## 8. Not in this design

- **A second partition** for everything that is not the firmware's.
- **Secrets the card does not give away** (docs/sealed.md): a Wi-Fi key kept in `SYS` is only as safe as the
  host key is, from whoever takes the card.
- **Budgets** (#111): what a key spends.
- **A person who logs in at the console as a key.** The console is whoever is at the board.
- **A card made in one command with its settings** (the owner asked for that too): it writes this tree, and is
  better designed once the tree is decided.
- **Quotas**: how much of the card a home may fill.
