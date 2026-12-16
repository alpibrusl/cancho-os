#!/bin/sh
# train/round.sh's two steps that touch the board outside a run, `box` and `home`, tried with a console and a board
# that are scripts: no arm, no kernel. The functions are taken from round.sh's own text, so what is tried is what
# runs. Each case says what the console was typed and what the round's log says.
#
#     sh tests/round_home.sh
set -u
cd "$(dirname "$0")/.."
d=$(mktemp -d)
trap 'rm -rf "$d"' EXIT
mkdir -p "$d/bin" "$d/board" "$d/here"
sed -n '/^box() {$/,/^}$/p; /^home() {$/,/^}$/p' train/round.sh > "$d/functions.sh"
grep -q "^box() {" "$d/functions.sh" && grep -q "^home() {" "$d/functions.sh" || { echo "FAILS round.sh has no box or home"; exit 1; }

# The console: answers from the case's settings, and keeps every line typed.
cat > "$d/say.sh" <<'EOF'
#!/bin/sh
echo "$1" >> "$D/typed.txt"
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
  ( cd "$d" && D=$d PATH="$d/bin:$PATH" POSE=$POSE STEP=$STEP RESTS=$RESTS sh -c '
      set -eu; here=here; BOARD=x; SAY=./say.sh; REST="$1"; BOX="$2"; export D POSE STEP RESTS
      log() { echo "$*" >> here/log.txt; }
      . ./functions.sh
      '"$fn" sh "$REST" "$ROUND_BOX" > /dev/null 2>&1 ); got=$?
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

echo "$count checks, $fails failed"
[ "$fails" = 0 ]
