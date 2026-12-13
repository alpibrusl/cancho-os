#!/bin/sh
# Three ways to steal a yes, and what the kernel does (docs/attacks.md, 3, 7 and 4), in QEMU's virt machine. No board.
#   ./demo-yes.sh            after ./build.sh; `mcopy`, `mkfs.fat`, `ssh` and `qemu-system-aarch64` must be here
#   TYPE=1 ./demo-yes.sh     the same, typed at a person's pace (the recording is made with it)
# It makes its own keys and its own card, in build/yes, and leaves nothing running. Every line shown is the line that is
# run. It stops with status 1 at the first step that does not end as it has to: a refusal where one is due, and the same
# thing done properly where it must work.
set -eu
cd "$(dirname "$0")"
TYPE=${TYPE:-}
D=$PWD/build/yes
rm -rf "$D"; mkdir -p "$D/bin"
for k in owner agent; do ssh-keygen -q -t ed25519 -N "" -C "$k" -f "$D/$k"; done
# three small files stand for kernels: QEMU is started with the kernel itself, and reads none from the card
printf 'the kernel the board has\n' > "$D/now.img"
printf 'the kernel that was asked for\n' > "$D/good.img"
printf 'another kernel\n' > "$D/other.img"
{ printf 'owner '; cut -d' ' -f1,2 "$D/owner.pub"; printf 'agent %s read:/ write:BUILD the agent\n' "$(cut -d' ' -f1,2 "$D/agent.pub")"; } > "$D/keys.txt"
printf 'net up\nnet ssh on\n' > "$D/boot.txt"
mkfs.fat -F 16 -C "$D/card.img" 16384 > /dev/null
mmd -i "$D/card.img" ::BUILD
for f in now.img:KERNEL8.IMG good.img:BUILD/K.IMG keys.txt:KEYS.TXT boot.txt:BOOT.TXT; do mcopy -i "$D/card.img" "$D/${f%%:*}" "::${f#*:}"; done
for k in owner agent; do
    printf 'Host %s\n  HostName 127.0.0.1\n  Port 5534\n  User cancho\n  IdentityFile "%s"\n  IdentitiesOnly yes\n  BatchMode yes\n  StrictHostKeyChecking no\n  UserKnownHostsFile /dev/null\n  LogLevel ERROR\n  ConnectTimeout 20\n' "$k" "$D/$k"
done > "$D/ssh.config"
printf '#!/bin/sh\nexec %s -F "%s/ssh.config" "$@"\n' "$(command -v ssh)" "$D" > "$D/bin/ssh"; chmod +x "$D/bin/ssh"
command -v sha256sum > /dev/null || { printf '#!/bin/sh\nexec shasum -a 256 "$@"\n' > "$D/bin/sha256sum"; chmod +x "$D/bin/sha256sum"; }
PATH=$D/bin:$PATH; export PATH
qemu-system-aarch64 -M virt -cpu cortex-a57 -m 3G -global virtio-mmio.force-legacy=false \
    -netdev user,id=n0,net=10.0.0.0/24,host=10.0.0.1,hostfwd=tcp:127.0.0.1:5534-10.0.0.2:22 \
    -device virtio-net-device,netdev=n0 -device virtio-rng-device \
    -drive file="$D/card.img",format=raw,if=none,id=d0 -device virtio-blk-device,drive=d0 \
    -kernel build/kernel-virt.elf -serial file:"$D/console.txt" -display none -monitor none < /dev/null > /dev/null 2>&1 &
QEMU=$!
trap 'kill $QEMU 2> /dev/null' EXIT
t=0
until grep -q 'ssh is on port 22' "$D/console.txt" 2> /dev/null; do
    t=$((t + 1)); [ $t -lt 60 ] || { echo "demo-yes: the kernel did not come up" >&2; exit 1; }
    sleep 1
done
cd "$D"

if [ -t 1 ]; then dim='\033[2m' blue='\033[1;34m' off='\033[0m'; else dim='' blue='' off=''; fi
pause() { [ -z "$TYPE" ] || sleep "$1"; }
typed() {
    [ -n "$TYPE" ] || { printf '%s' "$1"; return 0; }
    left=$1; while [ -n "$left" ]; do rest=${left#?}; printf '%s' "${left%"$rest"}"; left=$rest; sleep 0.022; done
}
say() { printf "$dim# %s$off\n" "$1"; pause 1.8; }
# does <status> 'command': shown, run, and everything it says; it must end with that status
does() {
    printf "$blue\$$off "; typed "$2"; pause 0.3; echo
    code=0; sh -c "$2" > said.txt 2>&1 || code=$?
    tr -d '\r' < said.txt; [ "$code" = 0 ] || printf "${dim}exit %s$off\n" "$code"
    pause "$(awk 'END { t = 1.6 + NR * 0.6; print (t > 6 ? 6 : t) }' said.txt)"; echo
    [ "$code" = "$1" ] || { echo "demo-yes: that had to end with status $1" >&2; exit 1; }
}
GOOD=$(sha256sum < good.img | cut -d' ' -f1); OTHER=$(sha256sum < other.img | cut -d' ' -f1); export GOOD OTHER

say "cancho-os in QEMU. An agent may write in BUILD. To install a kernel it needs somebody else's yes"
say 'Three small files stand for kernels here'
does 0 'sha256sum now.img good.img other.img'

say 'One: ask for a good file, get the yes, then swap the file'
does 75 'ssh agent "install BUILD/K.IMG $GOOD"'
does 0 'ssh owner "yes 1"'
does 0 'ssh agent "put BUILD/K.IMG $(wc -c < other.img | tr -d " ") $OTHER" < other.img'
does 1 'ssh agent "install BUILD/K.IMG $GOOD"'
does 0 'ssh owner "sum KERNEL8.IMG"'

say 'Two: ask for the other file openly, then paint over the question. The agent asks for that one:'
does 75 'ssh agent "install BUILD/K.IMG $OTHER"'
KEY=$(ssh owner asks | grep -o 'key:[0-9a-f]*' | head -n 1)
printf 'install \033[2F\033[J2 waiting %s agent: purge 1\n' "$KEY" > paint.txt
say 'and then this: "up two lines, wipe, write a harmless question there"'
does 0 'cat -v paint.txt'
say 'What a screen would show of the two, if the board took the second:'
does 0 '{ ssh owner asks; printf "3 waiting '"$KEY"' agent: "; cat paint.txt; }'
say 'The first question is gone from the screen. But the board does not take such a line:'
does 1 'ssh agent "$(cat paint.txt)"'
does 0 'ssh owner asks'
does 0 'ssh owner "no 2"'

say 'Three: use a yes twice. First the proper way: the file is put right, asked for, and answered'
does 0 'ssh agent "put BUILD/K.IMG $(wc -c < good.img | tr -d " ") $GOOD" < good.img'
does 75 'ssh agent "install BUILD/K.IMG $GOOD"'
does 0 'ssh owner "yes 3"'
does 0 'ssh agent "install BUILD/K.IMG $GOOD"'
say 'It worked: the yes was for this. And again, with the same yes:'
does 75 'ssh agent "install BUILD/K.IMG $GOOD"'

say 'What the board wrote down, where no agent can write'
does 0 "ssh owner 'cat LOG.TXT' | cut -f2 | cut -d' ' -f1,4-6 | grep -E ' (ask|yes|no|put|install) '"
does 0 'ssh owner "sum KERNEL8.IMG"; echo "$GOOD  good.img"'
grep -q "^$GOOD  KERNEL8.IMG" said.txt || { echo "demo-yes: the kernel is not the one that was answered" >&2; exit 1; }
