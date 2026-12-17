#!/bin/sh
# train/round.sh's steps that touch the board outside a run, `box`, `home`, `free`, `ran` and a basket round's `walk_in` and
# `walk_out`, tried with a console and a board that are scripts: no arm, no kernel. The functions are taken from round.sh's own text, so what is tried is what
# runs. Each case says what the console was typed and what the round's log says.
#
#     sh tests/round_home.sh
set -u
cd "$(dirname "$0")/.."
d=$(mktemp -d)
trap 'rm -rf "$d"' EXIT
mkdir -p "$d/bin" "$d/board" "$d/here"
sed -n '/^box() {$/,/^}$/p; /^home() {$/,/^}$/p; /^near() {$/,/^}$/p; /^walk() {$/,/^}$/p; /^walk_in() {$/,/^}$/p; /^walk_out() {$/,/^}$/p; /^free() {$/,/^}$/p; /^ran() {$/,/^}$/p' train/round.sh > "$d/functions.sh"
for f in box home near walk walk_in walk_out free ran; do grep -q "^$f() {" "$d/functions.sh" || { echo "FAILS round.sh has no $f"; exit 1; }; done
# the basket's way in and where its episodes begin, as round.sh has them
READY=$(sed -n 's/^  basket) START="\([^"]*\)".*/\1/p' train/round.sh)
WAY=$(sed -n 's/^    WAY_IN=\${WAY_IN:-\(.*\)}$/\1/p' train/round.sh)
[ -n "$READY" ] && [ -n "$WAY" ] || { echo "FAILS round.sh has no basket way in"; exit 1; }

# The console: answers from the case's settings, and keeps every line typed.
cat > "$d/say.sh" <<'EOF'
#!/bin/sh
echo "$1" >> "$D/typed.txt"
if [ -n "${ARM:-}" ]; then
  # an arm that moves: its pose is a file. A line of `arm step` moves each joint at most 20 degrees; a joint asked
  # more than 90 from where it is is refused, as the real wrist is (ik.jump); ARM names what else goes wrong.
  case "$1" in
    "arm pose") [ "$ARM" = unread ] || awk '{ for (j = 1; j <= NF; j++) printf "joint %d: %d mdeg, its range 1 to 2\n", j, $j * 1000 }' "$D/pose.txt" ;;
    "arm step "*)
      goal=${1#arm step }
      case "$ARM" in
        busy) echo "BUSY: a sender runs" ;;
        slow) echo "stopped part of the way: the request was 300 ms old (the same line again goes on)" ;;
        *) if [ "$ARM" = "refuse $goal" ]; then echo "refused: collision.tray"; else
             echo "$goal" | awk -v arm="$ARM" -v out="$D/pose.txt" -v was="$(cat "$D/pose.txt")" 'BEGIN { split(was, p, " "); split(arm, a, " ") }
               { for (j = 1; j <= 5; j++) { d = $j - p[j]; if (d > 90 || d < -90) { printf "refused: ik.jump (joint %d)\n", j; exit } }
                 there = 1; short = 0
                 for (j = 1; j <= 5; j++) { d = $j - p[j]; g = $j
                   if (a[1] == "short" && j == 3 && $3 == 42) { g = $j + a[2]; d = g - p[j]; short = 1 }
                   if (d > 20) { p[j] += 20; there = 0 } else if (d < -20) { p[j] -= 20; there = 0 } else p[j] = g }
                 printf "%s %s %s %s %s\n", p[1], p[2], p[3], p[4], p[5] > out
                 if (!there) print "stopped part of the way: the request was 300 ms old (the same line again goes on)"
                 else if (short) print "not there: the goals were written, and 2 s later joint 3 was more than 1.5 degrees from its goal"
                 else print "there" }'
           fi ;;
      esac ;;
    "arm rest") echo "torque off on servos 1 to 5" ;;
  esac
  echo "> "; exit 0
fi
case "$1" in
  "arm pose") [ -n "$POSE" ] && echo "$POSE" | awk '{ for (j = 1; j <= NF; j++) printf "joint %d: %d mdeg, its range 1 to 2\n", j, $j * 1000 }'; echo "gripper at x 1 y 2 z 3 um" ;;
  "arm step "*) n=$(grep -c "^arm step" "$D/typed.txt"); if [ "$STEP" = refuse ]; then echo "refused: collision.tower"; elif [ "$n" -le "$STEP" ]; then echo "stopped part of the way: the request was 300 ms old (the same line again goes on)"; else echo "there"; fi ;;
  "arm rest") [ "$RESTS" = yes ] && echo "torque off on servos 1 to 5" ;;
esac
echo "> "
EOF
# The board over SSH: `cat TRAIN/IN/BOX.TXT` as the kernel's `cat` gives a file, a number and a tab before each line.
cat > "$d/bin/ssh" <<'EOF'
#!/bin/sh
# `ls TRAIN/EP` as the kernel's `ls` gives it: a size, a time and the path, a file a line
case "$*" in *"ls TRAIN/EP"*) for f in $(cat "$D/card-eps.txt" 2> /dev/null); do printf "82390\t315532800\tTRAIN/EP/%s\r\n" "$f"; done; exit 0 ;; esac
awk '{ printf "%d\t%s\r\n", NR, $0 }' "$D/card-box.txt"
EOF
cat > "$d/board/put.sh" <<'EOF'
#!/bin/sh
for a in "$@"; do last2=${last:-}; last=$a; done
cp "$last2" "$D/card-box.txt"; echo "put $last" >> "$D/typed.txt"; echo "kept: as given"
EOF
chmod +x "$d/say.sh" "$d/bin/ssh" "$d/board/put.sh"

REST="4 -101 96 -95 8"
ROUND_BOX="-3 18 -102 -80 75 97 -95 -74 -20 40"
fails=0; count=0
# try <name> <function> <wanted status> <wanted in typed.txt, a pattern or -> <wanted in the log, a pattern or ->
try() {
  name=$1; fn=$2; want=$3; typed=$4; logged=$5
  : > "$d/typed.txt"; : > "$d/here/log.txt"
  ( cd "$d" && D=$d PATH="$d/bin:$PATH" POSE=$POSE STEP=$STEP RESTS=$RESTS ARM=${ARM:-} ZONE=${ZONE:-stage0} sh -c '
      set -eu; here=here; BOARD=x; SAY=./say.sh; REST="$1"; BOX="$2"; START="$3"; WAY_IN="$4"; QUIET=0; export D POSE STEP RESTS ARM
      log() { echo "$*" >> here/log.txt; }
      . ./functions.sh
      '"$fn" sh "$REST" "$ROUND_BOX" "$READY" "${WAY_NOW:-$WAY}" > /dev/null 2>&1 ); got=$?
  ok=yes
  [ "$got" = "$want" ] || ok="status $got, not $want"
  [ "$typed" = - ] || grep -q "$typed" "$d/typed.txt" || ok="not typed: $typed"
  [ "$logged" = - ] && [ -s "$d/here/log.txt" ] && ok="a log line: $(cat "$d/here/log.txt")"
  [ "$logged" = - ] || grep -q "$logged" "$d/here/log.txt" || ok="not in the log: $logged"
  count=$((count + 1))
  if [ "$ok" = yes ]; then echo "ok   $name"; else echo "FAILS $name ($ok)"; fails=$((fails + 1)); fi
}
also() { count=$((count + 1)); if [ "$1" = yes ]; then echo "ok   $2"; else echo "FAILS $2"; fails=$((fails + 1)); fi; }
never() { count=$((count + 1)); if grep -q "$1" "$d/typed.txt"; then echo "FAILS $2"; fails=$((fails + 1)); else echo "ok   $2"; fi; }

# home
POSE="8 -96 92 -88 -4"; STEP=1; RESTS=yes
try "near rest: stepped to rest until it is there twice, then torque off" home 0 "^arm rest$" -
also "$([ "$(grep -c "^arm step $REST$" "$d/typed.txt")" = 3 ] && echo yes)" "and the steps typed were three, each the rest pose"
also "$([ "$(head -1 "$d/typed.txt")" = "arm power on" ] && [ "$(tail -1 "$d/typed.txt")" = "arm power off" ] && echo yes)" "and the supply was asked for first and given up last"
POSE="4 -97 82 -59 -10"
try "36 degrees from rest in one joint: nothing is stepped, and the log says a person brings it" home 1 "^arm power off$" "far from rest"
never "^arm step\|^arm rest" "and neither a step nor torque off was typed"
POSE=""
try "the pose is not read: nothing is stepped" home 1 - "not read"
never "^arm step\|^arm rest" "and neither a step nor torque off was typed"
POSE="4 -101 96 -95"
try "four joints of the pose are read, each at rest: nothing is stepped" home 1 - "not read"
never "^arm step\|^arm rest" "and neither a step nor torque off was typed"
POSE="8 -96 92 -88 -4"; STEP=refuse
try "the safety core refuses the step: torque is left on, and the log says so" home 1 "^arm step" "refused on the way"
never "^arm rest" "and torque off was not typed"
STEP=99
try "the arm never gets there: eight steps and no more, torque left on" home 1 - "not there after 8 steps"
never "^arm rest" "and torque off was not typed"
STEP=1; RESTS=no
try "torque off is not answered: the round does not say the arm is at rest" home 1 "^arm rest$" "not at rest"

# box
STEP=1; RESTS=yes
printf '# round 6\n-3 30\n-102 -54\n0 97\n-95 100\n-20 40\n' > "$d/card-box.txt"
try "the card holds another box: the round's is put, and the log names the one that was there" box 0 "^put TRAIN/IN/BOX.TXT$" "was \"-3 30 -102 -54 0 97 -95 100 -20 40\""
also "$([ "$(grep -v "^#" "$d/card-box.txt" | tr '\n' '|')" = "-3 18|-102 -80|75 97|-95 -74|-20 40|" ] && echo yes)" "and the file put is the round's ten numbers, a joint a line under a comment"
try "the card holds the round's box: nothing is put" box 0 - -
never "^put" "and no file was put"

# a round over the basket: the walk from rest to where its episodes begin, and back
POSE=""; STEP=1; RESTS=yes; ZONE=basket
at() { echo "$1" > "$d/pose.txt"; }
# the poses stepped to, each once, in the order they were first typed
stepped() { grep "^arm step" "$d/typed.txt" | sed 's/^arm step //' | awk '!seen[$0]++' | tr '\n' '|'; }
ARM=moves; at "$REST"
try "from rest: walked to where the episodes begin" walk_in 0 "^arm step $READY$" -
also "$([ "$(cat "$d/pose.txt")" = "$READY" ] && echo yes)" "and the arm is there"
also "$([ "$(stepped)" = "$WAY|$READY|" ] && echo yes)" "and the poses stepped to are round.sh's way in, in order, then ready"
also "$([ "$(head -1 "$d/typed.txt")" = "arm power on" ] && [ "$(tail -1 "$d/typed.txt")" = "arm power off" ] && echo yes)" "and the supply was asked for first and given up last"
never "^arm rest" "and torque off was not typed"
back=$(echo "$WAY" | awk -F'|' '{ for (i = NF; i >= 1; i--) printf "%s|", $i }')
try "from there: walked back to rest" walk_out 0 "^arm step $REST$" -
also "$([ "$(cat "$d/pose.txt")" = "$REST" ] && echo yes)" "and the arm is at rest"
also "$([ "$(stepped)" = "$back$REST|" ] && echo yes)" "and the poses stepped to are the way in backwards, then rest"
at "$READY"
try "not near rest: the walk in is not begun, and the log says so" walk_in 1 "^arm power off$" "not near rest"
never "^arm step" "and no step was typed"
at "$REST"
try "not near where an episode ends: the walk back is not begun" walk_out 1 "^arm power off$" "not near where an episode ends"
never "^arm step" "and no step was typed"
ARM=unread
try "the pose is not read: the walk in is not begun" walk_in 1 - "not read"
never "^arm step" "and no step was typed"
ARM="refuse 19 -59 42 25 8"; at "$REST"
try "the safety core refuses a step on the way: the walk stops, and the log names the pose" walk_in 1 "^arm power off$" "refused on the way to (19 -59 42 25 8): refused: collision.tray"
also "$([ "$(grep "^arm step" "$d/typed.txt" | tail -1)" = "arm step 19 -59 42 25 8" ] && echo yes)" "and nothing was stepped after the refusal"
also "$([ "$(grep -c "^arm step 19 -59 42 25 8$" "$d/typed.txt")" = 1 ] && echo yes)" "and the refused step was typed once"
ARM=moves; at "$REST"; WAY_NOW="19 -101 96 -95 8|19 -59 96 -95 8|19 -59 42 -95 8|19 -59 42 97 8"
try "a way that turns the wrist 192 degrees in one step is refused by this arm too" walk_in 1 - "ik.jump (joint 4)"
WAY_NOW=""
ARM="short 2"; at "$REST"
try "the elbow holds 2 degrees short of 42: the walk goes on, and the log says it held short" walk_in 0 "^arm step $READY$" "holds short of (19 -59 42 -95 8)"
also "$([ "$(grep -c "^arm pose" "$d/typed.txt")" -ge 2 ] && echo yes)" "and the pose was read before going on"
ARM="short 6"; at "$REST"
try "the elbow holds 6 degrees short: the walk stops there" walk_in 1 - "more than 4 degrees"
never "^arm step 19 -59 42 -35 8" "and the next pose was not stepped to"
ARM=busy; at "$REST"
try "the console does not answer: four lines and no more" walk_in 1 - "no answer"
also "$([ "$(grep -c "^arm step" "$d/typed.txt")" = 4 ] && echo yes)" "and four steps were typed"
ARM=slow; at "$REST"
try "the arm never gets to the first pose: eighty lines and no more" walk_in 1 - "after 80 lines"
also "$([ "$(grep -c "^arm step" "$d/typed.txt")" = 80 ] && echo yes)" "and eighty steps were typed"
ARM=moves; at "$REST"; ZONE=stage0
try "a round of stage 0's targets: nothing is walked" walk_in 0 - -
also "$([ ! -s "$d/typed.txt" ] && echo yes)" "and nothing was typed"

# the round's episode names are free on the card, asked before anything moves
echo "C61.EP NP71.EP P711.EP P81.EP" > "$d/card-eps.txt"
try "the card holds none of the round's names: the round goes on" "free P71 N71 P72 N72" 0 - -
also "$([ ! -s "$d/typed.txt" ] && echo yes)" "and nothing was typed"
echo "C61.EP P71.EP P81.EP N72.EP" > "$d/card-eps.txt"
try "the card holds two of them, from another try: the round stops, and the log names them" "free P71 N71 P72 N72" 1 - "the card holds P71.EP N72.EP:"
also "$([ ! -s "$d/typed.txt" ] && echo yes)" "and nothing was typed"
: > "$d/card-eps.txt"
try "the card's folder is not read: the round stops" "free P71 N71" 1 - "is not read"

# the file brought back is the run that was asked for
if command -v sha256sum > /dev/null 2>&1; then sum="sha256sum"; else sum="shasum -a 256"; fi
echo "weights of round 7" > "$d/here/A7.TXT"; echo "targets of round 7" > "$d/here/T71.TXT"
wsum=$($sum "$d/here/A7.TXT" | cut -d' ' -f1); tsum=$($sum "$d/here/T71.TXT" | cut -d' ' -f1)
other=$(echo "another day's targets" | $sum | cut -d' ' -f1)
printf 'reach 1 weights A7.TXT sha256 %s targets T71.TXT sha256 %s count 6\nend targets-end\n' "$wsum" "$tsum" > "$d/here/P71.EP"
try "the file names the round's weights and targets and their sums: it is this run's" "ran A7 T71 P71" 0 - -
printf 'reach 1 weights A7.TXT sha256 %s targets T71.TXT sha256 %s count 6\nend refused-three-in-a-row\n' "$wsum" "$other" > "$d/here/P71.EP"
try "the file is of other targets under the same names, as on 2026-12-17: not this run's" "ran A7 T71 P71" 1 - "is not this run's"
printf 'reach 1 weights B7.TXT sha256 %s targets T71.TXT sha256 %s count 6\n' "$wsum" "$tsum" > "$d/here/P71.EP"
try "the file is of the other weights file: not this run's" "ran A7 T71 P71" 1 - "is not this run's"
printf 'reach 1 weights A7.TXT sha256 %s targets T71.TXT sha256 %s count 6\n' "$other" "$tsum" > "$d/here/P71.EP"
try "the weights' sum is another's: not this run's" "ran A7 T71 P71" 1 - "is not this run's"
: > "$d/here/P71.EP"
try "the file is empty: not this run's" "ran A7 T71 P71" 1 - "is not this run's"

echo "$count checks, $fails failed"
[ "$fails" = 0 ]
