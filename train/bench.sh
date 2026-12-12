#!/bin/sh
# One stage 0 episode on a real board (docs/stage0.md): a plan made here from where the arm is, put on the card, run,
# and the episode's file brought back and held to the card's own hash.
#
#   BOARD=user@address SAY='<a command that types its one argument at the board's console and prints what came back>' \
#     train/bench.sh <seed> <cycles> <name> <ten degrees: the box>
#
#   SSH_OPTS   options for ssh to the board (a jump host, a host key's name)
#   OUT        where the plan and the episode's file are kept here (default build/bench)
#   IN         five whole degrees inside the box the plan walks in through and back out of (plan's way in): round
#              6's ready pose, `19 -59 29 97 8`, for the basket's box, which has no clear way in from rest
#
# The run itself is typed at the console (SAY), because a key holds `use:arm` only if the owner wrote it so
# (docs/arm-key.md) and none does yet. Everything else is SSH. The plan is build/plan's (train/plan.cho): build it first.
# Somebody is at the arm's power for every run until the stop cuts it (docs/training.md, decision 1).
set -eu
cd "$(dirname "$0")/.."
seed=$1; cycles=$2; name=$3; shift 3
[ $# -eq 10 ] || { echo "bench.sh: the box is ten whole degrees" >&2; exit 2; }
OUT=${OUT:-build/bench}
mkdir -p "$OUT"
# shellcheck disable=SC2086
board() { ssh ${SSH_OPTS:-} "$BOARD" "$1" < /dev/null 2> /dev/null | tr -d '\r'; }
pose=$(board "arm pose" | awk '/^joint/ { v = $3 / 1000; printf "%d ", (v < 0 ? int(v - 0.5) : int(v + 0.5)) }')
[ "$(echo "$pose" | wc -w | tr -d ' ')" = 5 ] || { echo "bench.sh: the arm did not answer" >&2; exit 1; }
# shellcheck disable=SC2086
build/plan "$seed" "$cycles" $pose "$@" ${IN:-} > "$OUT/$name.PLN"
awk '!/^#/ { n++; c += $6 } END { print "plan: " n " requests, " c " cycles" }' "$OUT/$name.PLN"
# shellcheck disable=SC2086
board/put.sh ${SSH_OPTS:-} "$BOARD" "$OUT/$name.PLN" "TRAIN/IN/$name.PLN" | tail -1
$SAY "arm power on" > /dev/null
sleep 3
$SAY "EPISODE.ELF $name.PLN $name.EP" > /dev/null
sleep $((cycles / 20 + 8))
$SAY "arm pose" | grep -a "^episode" || true
# Torque off only where the plan ends (where the arm began, at rest): an episode cut short by refusals may leave the
# arm over the basket, where torque off would drop it on the tray (docs/rounds.md, round 6).
end=$(board "arm pose" | awk '/^joint [1-5]:/ { v = $3 / 1000; printf "%d ", (v < 0 ? int(v - 0.5) : int(v + 0.5)) }')
last=$(grep -v "^#" "$OUT/$name.PLN" | tail -1 | cut -d' ' -f1-5)
# shellcheck disable=SC2086
if echo $end $last | awk 'NF == 10 { for (i = 1; i <= 5; i++) { d = $i - $(i + 5); if (d > 3 || d < -3) exit 1 } exit 0 } { exit 1 }'; then
  $SAY "arm rest" | grep -a "^torque" || true
else
  echo "bench.sh: the arm is at $end, not where the plan ends ($last): torque left on; walk it home before turning it off" >&2
fi
$SAY "arm power off" > /dev/null
board "cat TRAIN/EP/$name.EP" | grep "^[0-9][0-9]*	" | cut -f2- > "$OUT/$name.EP"
want=$(board "sum TRAIN/EP/$name.EP" | tail -1 | cut -c1-64)
if command -v sha256sum > /dev/null 2>&1; then have=$(sha256sum "$OUT/$name.EP" | cut -d' ' -f1); else have=$(shasum -a 256 "$OUT/$name.EP" | cut -d' ' -f1); fi
[ "$have" = "$want" ] || { echo "bench.sh: the file brought back is not the card's (its hash differs)" >&2; exit 1; }
tail -1 "$OUT/$name.EP"
