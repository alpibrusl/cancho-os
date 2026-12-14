#!/bin/sh
# C3 (docs/camera-reach.md, section 9): reach a point the camera sees. For each target the owner places, the camera
# finds the ball, cancho-robot's `aim` gives the point 3 cm above its top, REACH.ELF reaches for it with a stay, and a
# look during the stay gives `miss`'s two answers, the picture's and the servos'.
#
#     BOARD=user@address SAY='<types its argument at the console>' train/reach.sh <run> <targets> <height>
#
# <height> is the ball's centre above the arm's base origin in micrometres (D8: the rest pose's tips are 306 mm up;
# the owner's ruler gives the stand's top down from them, and the ball's radius is added).
#
#   ROBOT    a cancho-robot checkout with build/aim and build/miss
#   CAMERA   the calibration's fit (default $ROBOT/build/calib/910h/fit.txt: seeds 9 and 10, the height held at the ruler's, section 10): its `projection` and `offset` lines
#   PI5      the machine with the camera and spot (default `pi`); spot and look.sh in its ~/spot
#   BALL     the ball's colour box for spot (ylo yhi ulo uhi vlo vhi least)
#   COLOUR   the sticker's (default the pink sticker in lamplight, 2026-12-10)
#   CONSOLE  the console's log on the Pi 5 (default cancho-os-console/console.log)
#   WEIGHTS  the policy's weights on the card, TRAIN/IN/<name> (default B5.TXT, round 5's)
#   LIFT     how far above the ball's top, micrometres (default 30000)
#   STAY     the stay's cycles (default 240: twelve seconds)
#   SSH_OPTS options for ssh to the board
#
# Only numbers leave the Pi 5: look.sh pipes one picture into spot and nothing is written. The angles `miss` takes are
# the servos' readings during the stay, from the episode's own lines (the program holds the arm's line meanwhile). The
# run's folder is build/reach/<run>: a targets file and an episode a target, and log.txt with a `miss` line each.
# Somebody is at the arm's power the whole time.
set -eu
cd "$(dirname "$0")/.."
run=$1; count=$2; height=$3
ROBOT=${ROBOT:-../cancho-robot}
CAMERA=${CAMERA:-$ROBOT/build/calib/910h/fit.txt}
PI5=${PI5:-pi}
COLOUR=${COLOUR:-100 230 145 175 165 230 50}
CONSOLE=${CONSOLE:-cancho-os-console/console.log}
WEIGHTS=${WEIGHTS:-B5.TXT}
LIFT=${LIFT:-30000}
STAY=${STAY:-240}
SPANS=${SPANS:-771 3065 428 2752 836 3053 896 3206 448 3648}
REST="4 -101 96 -95 8"
here=build/reach/$run
mkdir -p "$here"
log() { echo "$*" | tee -a "$here/log.txt"; }
# shellcheck disable=SC2086
board() { ssh ${SSH_OPTS:-} "$BOARD" "$1" < /dev/null 2> /dev/null | tr -d '\r'; }
look1() { ssh "$PI5" "SPOT=\$HOME/spot/spot sh \$HOME/spot/look.sh $1" < /dev/null 2> /dev/null; }
# Five looks and the median of their centres, as tools/calib.sh in cancho-robot does.
look() {
  ls=""
  for _ in 1 2 3 4 5; do ls="$ls$(look1 "$1")
"; done
  echo "$ls" | awk '
    $1 == "spot" { n++; c[n] = $2; x[n] = $3; y[n] = $4 }
    $1 != "" { last = $0 }
    function median(a,   i, j, t) { for (i = 1; i <= n; i++) for (j = i + 1; j <= n; j++) if (a[j] < a[i]) { t = a[i]; a[i] = a[j]; a[j] = t } return a[int((n + 1) / 2)] }
    END { if (n >= 3) printf "spot %d %d %d\n", median(c), median(x), median(y); else print last }'
}
lines() { ssh "$PI5" "wc -l < $CONSOLE" < /dev/null 2> /dev/null | tr -d ' '; }

[ -n "${BALL:-}" ] || { echo "reach.sh: BALL, the ball's colour box for spot" >&2; exit 2; }
[ -x "$ROBOT/build/aim" ] && [ -x "$ROBOT/build/miss" ] || { echo "reach.sh: $ROBOT/build/aim and build/miss first" >&2; exit 2; }
projection=$(awk '$1 == "projection" { $1 = ""; print }' "$CAMERA")
offset=$(awk '$1 == "offset" { print $2, $3, $4 }' "$CAMERA")
[ "$(echo "$projection" | wc -w | tr -d ' ')" = 12 ] && [ "$(echo "$offset" | wc -w | tr -d ' ')" = 3 ] \
  || { echo "reach.sh: $CAMERA has no projection and offset" >&2; exit 2; }

printf "reach.sh moves the arm. Is somebody at its power, to cut it? (yes) "
read -r yes
[ "$yes" = yes ] || { echo "reach.sh: nothing moved"; exit 1; }

k=0
while [ "$k" -lt "$count" ]; do
  k=$((k + 1))
  printf "target %s: put the ball on its stand where the arm can reach it, then press return " "$k"
  read -r _
  ball=$(look "$BALL")
  # shellcheck disable=SC2086
  set -- $ball
  [ "${1:-}" = spot ] || { log "target $k: the camera did not see the ball: $ball"; continue; }
  # shellcheck disable=SC2086
  aimed=$("$ROBOT/build/aim" $projection "$3" "$4" "$height" "$LIFT") || { log "target $k: ball at $3 $4: $aimed"; continue; }
  # shellcheck disable=SC2086
  set -- $aimed
  aim="$2 $3 $4"
  name=C$k
  { echo "# C3, run $run, target $k: the ball seen at $(echo "$ball" | cut -d' ' -f3-4)"; echo "rest $REST"; echo "spans $SPANS"
    echo "stay $STAY"; echo "$aim"; } > "$here/$name.TXT"
  # shellcheck disable=SC2086
  board/put.sh ${SSH_OPTS:-} "$BOARD" "$here/$name.TXT" "TRAIN/IN/$name.TXT" | tail -1
  before=$(lines)
  $SAY "arm power on" > /dev/null
  sleep 3
  $SAY "REACH.ELF $WEIGHTS $name.TXT $name.EP" > /dev/null
  waited=0
  until ssh "$PI5" "tail -n +$((before + 1)) $CONSOLE | grep -q 'reach: staying at target 1'" < /dev/null 2> /dev/null; do
    waited=$((waited + 1))
    [ "$waited" -lt 60 ] || break
    sleep 1
  done
  seen=""
  # the reach's last steps are still settling when the stay begins (in QEMU, 2026-12-10: 27 ticks a cycle for a few)
  [ "$waited" -lt 60 ] && { sleep 2; seen=$(look "$COLOUR"); }
  sleep $((STAY / 20 + 8))
  $SAY "arm power off" > /dev/null
  # shellcheck disable=SC2086
  ssh ${SSH_OPTS:-} "$BOARD" "cat TRAIN/EP/$name.EP" < /dev/null 2> /dev/null | tr -d '\r' | grep "^[0-9][0-9]*	" | cut -f2- > "$here/$name.EP"
  tail -1 "$here/$name.EP" | grep -q "^end targets-end" || { log "target $k: aim $aim: $(tail -1 "$here/$name.EP")"; continue; }
  [ "$waited" -lt 60 ] || { log "target $k: aim $aim: the console never said the stay"; continue; }
  # shellcheck disable=SC2086
  set -- $seen
  [ "${1:-}" = spot ] || { log "target $k: aim $aim: the camera did not see the sticker: $seen"; continue; }
  u=$3; v=$4
  # The servos' angles during the stay: the median of its second half's readings (ticks to thousandths of a degree),
  # when the look was taken and the arm had settled.
  angles=$(awk -v spans="$SPANS" '
    BEGIN { split(spans, s, " ") }
    $7 == "cycle" && $1 == "1" { last = NR; for (j = 2; j <= 6; j++) asked[j] = $j; n = 0; next }
    $7 == "cycle" && $1 == "0" && last && NR == last + n + 1 {
      same = 1; for (j = 2; j <= 6; j++) if ($j != asked[j]) same = 0
      if (same) { n++; for (j = 0; j < 5; j++) t[j, n] = $(9 + j) }
    }
    END {
      h = int(n / 2) + 1
      for (j = 0; j < 5; j++) {
        for (a = h; a <= n; a++) for (b = a + 1; b <= n; b++) if (t[j, b] < t[j, a]) { x = t[j, a]; t[j, a] = t[j, b]; t[j, b] = x }
        m = t[j, h + int((n - h) / 2)]
        d = (m - (s[2 * j + 1] + s[2 * j + 2]) / 2) * 360 / 4095 * 1000
        printf "%d ", (d < 0 ? int(d - 0.5) : int(d + 0.5))
      }
    }' "$here/$name.EP" | sed 's/ $//')
  # shellcheck disable=SC2086
  said=$("$ROBOT/build/miss" $projection $offset $aim $angles "$u" "$v" | tr '\n' ' ') || { log "target $k: aim $aim: $said"; continue; }
  log "target $k: aim $aim angles $angles sticker $u $v: $said"
done
awk '/^target [0-9]+: aim .*picture / { n++; for (i = 1; i <= NF; i++) if ($i == "picture") d = $(i + 4); if (d <= 10000) near++ }
     END { printf "C3 %s: %d of %d targets within 1 cm by the picture\n", run, near, n }' run="$run" "$here/log.txt" | tee -a "$here/log.txt"
