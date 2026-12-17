#!/bin/sh
# One round of the loop of docs/rounds.md: measure the policy on the arm, fit the arm's model again, train again on
# the simulator with it, and measure whether the new policy is better on the arm. Since round 5 the policy runs closed
# loop on the board (REACH.ELF, docs/policy.md): it reads the arm every cycle and sees the request it holds (D8). Each step that changes something has
# a gate; what passes is kept in the round's folder, and the round adds one line to the table.
#
#     train/round.sh <round>
#
# The round's folder is $ROUNDS/<round>; the one before it ($ROUNDS/<round - 1>) gives the model (model.txt, 25
# numbers, or none: the model in cancho-robot's source) and the policy (policy.f64: every parameter of the policy and
# the value, binary64, as cancho-rl's `reach_ppo` writes them). Round 0's folder is made by hand with a policy in it.
# Nothing here needs torch since 2026-12-15: the trainer is cancho-rl's `reach_ppo`, in cancho. A policy an earlier
# round saved as policy.pt is converted once, by hand: cancho-rl scripts/c2_convert.py <policy.pt> <policy.f64>.
#
#   ROBOT   a cancho-robot checkout, built: build/reach_real (its tools/reach_real.cho), which scores the arm's
#           episodes against the simulator
#   RL      a cancho-rl checkout, built: build/reach_ppo (its scripts/build_reach_ppo.sh, with this ROBOT): the trainer,
#           the board's weights file, the round's targets and the family of models.
#   No Python is run: the round is this script, awk, and programs built from cancho (since 2026-12-15).
#   FIT     the episode files the model is fitted on (a list, the round's own are added for the next round)
#   HELD    the stage 0 episode held out, which a new model must still pass (docs/stage0.md)
#   SEEDS   the seeds of the round's targets, six a seed (default: eight seeds from 10000 * round, 48 targets)
#   SPANS   the arm's ten ticks of range, as `arm pose` gives them (default: the left arm's on 2026-12-09)
#   BOX     the ten whole degrees every request stays in, the least and the most of each joint (default: the
#           simulator's for these targets, cancho-robot `reach.least` and `reach.most`). REACH.ELF reads them from
#           TRAIN/IN/BOX.TXT; the round puts them there when the card holds others, because the policy leans on them:
#           with round 6's wider box on the card, round 5's policy asked the wrist 70 degrees ahead of where it was
#           and was refused at cycle 45, twice, on 2026-12-16 (docs/rounds.md, round 9).
#   ZONE    `basket` for a round over the basket (docs/rounds.md, round 6): its targets are the basket's (`reach_ppo
#           targets --basket`), its box round 6's, its training half over the basket (`--half`), the seed that goes to
#           the arm the one closer over the basket. An episode then begins and ends at the ready pose, the gripper
#           pointing down, so before each stretch of runs the arm is walked there from rest by `arm step`, one joint
#           at a time by round 6's way in (WAY_IN), and back the same way after. Not said: stage 0's targets, from rest.
#           Keep a zone's rounds in a ROUNDS of their own: a round starts from the policy of the one before it.
#   ROUNDS  where the rounds are kept (default build/rounds)
#   TRAIN   arguments for the trainer (default: start from the round before's policy, `--held`, 400 updates, on a
#           family of models: every round's model so far and 5 moved a step from them, cancho-rl `reach_ppo family`;
#           docs/rounds.md, "Training"). The two seeds train at the same time.
#   THREADS the threads each of the two trainings shares its forward passes over (default 4; 0 for none, to 8). The
#           policy trained is the same file whatever the number (cancho-rl's design, section 59); only the time
#           changes: the 400 updates of both seeds took 8 minutes with 4 and 12 with none (docs/rounds.md).
#   BOARD, SSH_OPTS, SAY   as train/bench.sh: the board's SSH address and options, and a command that types a line at
#           its console and prints what came back. SAY is asked for nothing while another program sends a kernel.
#   REPLAY  a folder of episodes already recorded (<name>.EP): the arm is not used, and the round is computed from
#           them. How the loop is tested without a person at the power.
#
# Somebody is at the arm's power for every run until the stop cuts it (docs/self-training.md, section 4): a round that
# uses the arm asks for that person's yes before it moves anything.
set -eu
cd "$(dirname "$0")/.."
round=$1
ROUNDS=${ROUNDS:-build/rounds}
here=$ROUNDS/$round
before=$ROUNDS/$((round - 1))
if [ ! -f "$before/policy.f64" ]; then
  [ -f "$before/policy.pt" ] && echo "round.sh: $before/policy.pt is torch's file: convert it once, cancho-rl scripts/c2_convert.py $before/policy.pt $before/policy.f64" >&2
  echo "round.sh: $before/policy.f64 is missing" >&2; exit 2
fi
[ -x "$RL/build/reach_ppo" ] || { echo "round.sh: $RL/build/reach_ppo is not built (cancho-rl scripts/build_reach_ppo.sh)" >&2; exit 2; }
THREADS=${THREADS:-4}
threads=""
if [ "$THREADS" != 0 ]; then
  # a trainer built before cancho-rl had threads would stop a round after the arm has already moved: asked now
  "$RL/build/reach_ppo" train "$ROUNDS" --seed 0 --threads 9 2>&1 | grep -q -e "--threads is" || { echo "round.sh: $RL/build/reach_ppo has no --threads: build cancho-rl again (scripts/build_reach_ppo.sh), or say THREADS=0" >&2; exit 2; }
  case "$THREADS" in [1-8]) ;; *) echo "round.sh: THREADS is 0 to 8" >&2; exit 2 ;; esac
  threads="--threads $THREADS"
fi
mkdir -p "$here"
model=""
[ -f "$before/model.txt" ] && model=$(cat "$before/model.txt")
SEEDS=${SEEDS:-$(awk -v r="$round" 'BEGIN { for (i = 0; i < 8; i++) printf "%d ", 10000 * r + 100 * i }')}
SPANS=${SPANS:-771 3065 428 2752 836 3053 896 3206 448 3648}
REST="4 -101 96 -95 8"
ZONE=${ZONE:-stage0}
case "$ZONE" in
  stage0) START=$REST; zone=""; half=""
    BOX=${BOX:--3 18 -102 -80 75 97 -95 -74 -20 40} ;;
  basket) START="19 -59 29 97 8"; zone="--basket"; half="--half"
    BOX=${BOX:--3 30 -102 -54 0 97 -95 100 -20 40}
    # rest to ready, a joint at a time: the pan, the shoulder, the elbow to 42, the wrist round in steps of 60 (a step
    # of 180 is refused, ik.jump), and then the elbow to ready's 29 (docs/rounds.md: by (19, -59, 42, 85, 8), 8 mm clear)
    WAY_IN=${WAY_IN:-19 -101 96 -95 8|19 -59 96 -95 8|19 -59 42 -95 8|19 -59 42 -35 8|19 -59 42 25 8|19 -59 42 85 8|19 -59 42 97 8}
    "$RL/build/reach_ppo" targets 1 1 "$here/none" too many 2>&1 | grep -q -e "--basket" || { echo "round.sh: $RL/build/reach_ppo has no targets --basket: build cancho-rl again (scripts/build_reach_ppo.sh)" >&2; exit 2; } ;;
  *) echo "round.sh: ZONE is stage0 or basket" >&2; exit 2 ;;
esac
log() { echo "$*" | tee -a "$here/log.txt"; }

# A policy's weights on the card as TRAIN/IN/<name>.TXT, in the shape REACH.ELF reads (cancho-rl `reach_ppo weights`).
weights() {
  policy=$1; name=$2
  "$RL/build/reach_ppo" weights "$policy" "$here/$name.TXT"
  [ -n "${REPLAY:-}" ] && return 0
  # shellcheck disable=SC2086
  board/put.sh ${SSH_OPTS:-} "$BOARD" "$here/$name.TXT" "TRAIN/IN/$name.TXT" | tail -1
}

# The round's box on the card, written only when the card holds another.
box() {
  [ -n "${REPLAY:-}" ] && return 0
  # shellcheck disable=SC2086
  have=$(ssh ${SSH_OPTS:-} "$BOARD" "cat TRAIN/IN/BOX.TXT" < /dev/null 2> /dev/null | tr -d '\r' | grep "^[0-9][0-9]*	" | cut -f2- | grep -v "^#" | tr '\n' ' ' | sed 's/ $//')
  [ "$have" = "$BOX" ] && return 0
  { echo "# the least and the most each joint may be asked, in degrees: train/round.sh's, the box the simulator keeps a request in (cancho-robot reach.least, reach.most); the safety core judges every request all the same"
    echo "$BOX" | awk '{ for (i = 1; i < 10; i += 2) print $i, $(i + 1) }'; } > "$here/BOX.TXT"
  # shellcheck disable=SC2086
  board/put.sh ${SSH_OPTS:-} "$BOARD" "$here/BOX.TXT" "TRAIN/IN/BOX.TXT" | tail -1
  log "the card's box was \"$have\": the round's is put there"
}

# Where the arm is against the pose $1: `near` when each of its five joints is read within $2 degrees of it, `far`,
# or `not read`.
near() {
  $SAY "arm pose" | tr -d '\r' | awk -v at="$1" -v most="$2" 'BEGIN { split(at, r, " ") }
    /^joint [1-5]: / { j = $2 + 0; d = $3 / 1000 - r[j]; if (d < 0) d = -d; if (d > most) far = 1; n++ }
    END { print (n != 5) ? "not read" : far ? "far" : "near" }'
}

# The arm stepped to each pose given, in turn, by the kernel's own `arm step`, which the safety core judges and which
# moves a few degrees a line: the same line again until it answers `there`. A loaded joint can hold short of its goal
# (the elbow, 2 degrees, on 2026-12-17) and the kernel then says `not there` without refusing: after three of those
# the walk goes on only if the arm is read within 4 degrees of the pose. 1 when it stopped on the way: the arm holds
# there, its torque on.
walk() {
  for pose in "$@"; do
    lines=0; short=0; quiet=0
    while :; do
      lines=$((lines + 1))
      said=$($SAY "arm step $pose" | tr -d '\r')
      echo "$said" | grep -q "^there" && break
      if echo "$said" | grep -q "^refused"; then log "the walk was refused on the way to ($pose): $(echo "$said" | grep "^refused" | head -1)"; return 1; fi
      if echo "$said" | grep -q "^not there"; then
        short=$((short + 1))
        if [ $short -ge 3 ]; then
          [ "$(near "$pose" 4)" = near ] || { log "the walk stopped short of ($pose), more than 4 degrees from it"; return 1; }
          log "the arm holds short of ($pose) under its load, within 4 degrees: the walk goes on"; break
        fi
      elif ! echo "$said" | grep -q "^stopped part of the way"; then
        quiet=$((quiet + 1))
        [ $quiet -ge 4 ] && { log "the walk got no answer on the way to ($pose)"; return 1; }
        sleep "${QUIET:-2}"
      fi
      [ $lines -ge 80 ] && { log "the walk is not at ($pose) after 80 lines"; return 1; }
    done
  done
  return 0
}

# A round over the basket: from rest to where its episodes begin before a stretch of runs, only from within 15 degrees
# of rest, and back to rest after it, only from within 15 degrees of where an episode ends. 1 when the arm is left
# holding somewhere else: a person brings it to rest.
walk_in() {
  [ -n "${REPLAY:-}" ] && return 0
  [ "$ZONE" = basket ] || return 0
  $SAY "arm power on" > /dev/null
  where=$(near "$REST" 15); went=1
  if [ "$where" = near ]; then
    old=$IFS; IFS='|'; set -- $WAY_IN; IFS=$old
    walk "$@" "$START" && went=0
  else
    log "the arm is not near rest ($where): the walk to the basket is not begun"
  fi
  $SAY "arm power off" > /dev/null
  [ $went = 0 ] || log "the arm is not where the episodes begin, and its torque may be on: a person brings it to rest"
  return $went
}
walk_out() {
  [ -n "${REPLAY:-}" ] && return 0
  [ "$ZONE" = basket ] || return 0
  $SAY "arm power on" > /dev/null
  where=$(near "$START" 15); went=1
  if [ "$where" = near ]; then
    old=$IFS; IFS='|'; set -- $(echo "$WAY_IN" | awk -F'|' '{ for (i = NF; i >= 1; i--) printf "%s%s", $i, (i > 1) ? "|" : "" }'); IFS=$old
    walk "$@" "$REST" && went=0
  else
    log "the arm is not near where an episode ends ($where): the walk back to rest is not begun"
  fi
  $SAY "arm power off" > /dev/null
  [ $went = 0 ] || log "the arm is not at rest and its torque is on: a person brings it there"
  return $went
}

# After a stretch of runs the arm holds a few degrees from rest with its torque on. Brought to rest by the kernel's
# own `arm step`, which the safety core judges, and only from within 15 degrees of it; then `arm rest`, torque off.
# 1 when the arm is left holding: a person brings it to rest.
home() {
  [ -n "${REPLAY:-}" ] && return 0
  $SAY "arm power on" > /dev/null
  where=$(near "$REST" 15); [ "$where" = far ] && where="far from rest"
  there=0; tries=0; off=no
  while [ "$where" = near ] && [ $there -lt 2 ] && [ $tries -lt 8 ]; do
    tries=$((tries + 1))
    said=$($SAY "arm step $REST" | tr -d '\r')
    if echo "$said" | grep -q "^there"; then there=$((there + 1)); else there=0; fi
    if echo "$said" | grep -q "^refused"; then where="refused on the way to rest"; fi
  done
  if [ $there = 2 ] && $SAY "arm rest" | tr -d '\r' | grep -q "^torque off"; then off=yes; fi
  $SAY "arm power off" > /dev/null
  [ $off = yes ] && return 0
  [ "$where" = near ] && where="not there after $tries steps"
  log "the arm is not at rest and its torque is on ($where): a person brings it there"
  return 1
}

# The names a round's episodes will have must be free on the card: REACH.ELF makes an episode's file once, and a name
# the card holds is refused with nothing asked of the arm. Asked before anything moves (on 2026-12-17 a round 7 was
# walked to ready and found P71.EP on the card, from a try the day before: docs/rounds.md).
free() {
  [ -n "${REPLAY:-}" ] && return 0
  # shellcheck disable=SC2086
  held=$(ssh ${SSH_OPTS:-} "$BOARD" "ls TRAIN/EP" < /dev/null 2> /dev/null | tr -d '\r' | awk '{ n = split($NF, part, "/"); print part[n] }')
  [ -n "$held" ] || { log "the card's TRAIN/EP is not read: the round's names are not known free, and nothing is moved"; return 1; }
  taken=""
  for name in "$@"; do echo "$held" | grep -q -x "$name.EP" && taken="$taken $name.EP"; done
  [ -z "$taken" ] && return 0
  log "the card holds$taken: an episode's file is made once, so give the round another number (or its ROUNDS), and nothing is moved"
  return 1
}

# The file brought back is this run's: its first line names the weights and the targets it ran with and their SHA-256,
# and they are the round's files. A file of that name from another run, left on the card, is not taken for this one.
ran() {
  w=$1; targets=$2; name=$3
  if command -v sha256sum > /dev/null 2>&1; then sum="sha256sum"; else sum="shasum -a 256"; fi
  want=" weights $w.TXT sha256 $($sum "$here/$w.TXT" | cut -d' ' -f1) targets $targets.TXT sha256 $($sum "$here/$targets.TXT" | cut -d' ' -f1) "
  case "$(head -1 "$here/$name.EP") " in *"$want"*) return 0 ;; esac
  log "episode $name: the card's file is not this run's (it begins \"$(head -1 "$here/$name.EP" | cut -c1-60)\"): REACH.ELF did not run, or ran with other files"
  return 1
}

# One run on the arm: REACH.ELF with weights $1 on the targets file $2, its file brought back and held to the card's
# hash; then <name>.targets, a target a line as reach_real.py reads it, from the file's own `target` lines.
episode() {
  w=$1; targets=$2; name=$3
  if [ -n "${REPLAY:-}" ]; then
    cp "$REPLAY/$name.EP" "$here/$name.EP"
  else
    count=$(grep -c "^-*[0-9]" "$here/$targets.TXT")
    # shellcheck disable=SC2086
    board/put.sh ${SSH_OPTS:-} "$BOARD" "$here/$targets.TXT" "TRAIN/IN/$targets.TXT" | tail -1
    $SAY "arm power on" > /dev/null
    sleep 3
    $SAY "REACH.ELF $w.TXT $targets.TXT $name.EP" > /dev/null
    sleep $((count * 8 + 8))
    # a run over the basket takes a few seconds more (972 cycles for six targets, 924 from rest): the file is read
    # again until it has its last line, for a minute at most
    for again in 1 2 3 4 5 6; do
      # shellcheck disable=SC2086
      ssh ${SSH_OPTS:-} "$BOARD" "cat TRAIN/EP/$name.EP" < /dev/null 2> /dev/null | tr -d '\r' | grep "^[0-9][0-9]*	" | cut -f2- > "$here/$name.EP"
      tail -1 "$here/$name.EP" | grep -q "^end " && break
      sleep 10
    done
    $SAY "arm power off" > /dev/null
    # shellcheck disable=SC2086
    want=$(ssh ${SSH_OPTS:-} "$BOARD" "sum TRAIN/EP/$name.EP" < /dev/null 2> /dev/null | tr -d '\r' | tail -1 | cut -c1-64)
    if command -v sha256sum > /dev/null 2>&1; then have=$(sha256sum "$here/$name.EP" | cut -d' ' -f1); else have=$(shasum -a 256 "$here/$name.EP" | cut -d' ' -f1); fi
    [ "$have" = "$want" ] || { log "episode $name: the file brought back is not the card's"; exit 1; }
    ran "$w" "$targets" "$name" || exit 1
    grep -q "^box $BOX\$" "$here/$name.EP" || { log "episode $name: it ran in \"$(grep "^box" "$here/$name.EP")\", not the round's box"; exit 1; }
    tail -1 "$here/$name.EP" | grep -q "^end targets-end" || { log "episode $name: $(tail -1 "$here/$name.EP"); the arm holds where it stopped, its torque on"; exit 1; }
  fi
  tail -1 "$here/$name.EP" | grep -q "^end targets-end" || { log "episode $name: $(tail -1 "$here/$name.EP")"; exit 1; }
  awk '/^target / { print $2, $4, $5, $6, $7, 0 }' "$here/$name.EP" > "$here/$name.targets"
}

# The k-th seed's episode is <prefix><round><k>, short so that the line typed at the console is short: the serial line
# to the console loses bytes of a long line (corrected 2026-12-09: `EPISODE.ELF P20000.PLN P20000.EP` arrived garbled
# and was answered with the usage; the name's length was not what was refused). SAY should type slowly for long lines.
# The round's targets, six a seed, as T<round><k>.TXT: the points cancho-rl's `reach_ppo targets` gives for the seed
# (the simulator's own, with the round's model), after the rest pose and the arm's ranges.
targets() {
  k=0
  for s in $SEEDS; do
    k=$((k + 1))
    [ -n "${REPLAY:-}" ] && continue
    # shellcheck disable=SC2086
    "$RL/build/reach_ppo" targets "$s" 6 "$here/D$round$k.targets" ${model:+--model "$model"} $zone
    { echo "# round $round, seed $s${zone:+, over the basket}"; echo "rest $START"; echo "spans $SPANS"; awk '{ print $3, $4, $5 }' "$here/D$round$k.targets"; } > "$here/T$round$k.TXT"
  done
}

# How far the gripper ended from the targets, on the arm: the mean in mm over the round's targets, and the mean
# distance between the real gripper and the simulator's with model $2.
score() {
  prefix=$1; m=$2
  k=0
  for s in $SEEDS; do
    k=$((k + 1))
    "$ROBOT/build/reach_real" "$here/$prefix$round$k.EP" "$here/$prefix$round$k.targets" ${m:+--model "$m"} | tail -1
  done | awk '{ r += $3 * $NF; a += $7 * $NF; k += $9; n += $NF } END { printf "%.1f %.1f %d %d\n", r / n, a / n, k, n }'
}

# One column of reach_real's lines, a target a line, over the round's targets in order: 3 how far the real gripper
# ended, 5 how far it was from the simulator's with model $2.
per() {
  prefix=$1; m=$2; col=$3
  k=0
  for s in $SEEDS; do
    k=$((k + 1))
    "$ROBOT/build/reach_real" "$here/$prefix$round$k.EP" "$here/$prefix$round$k.targets" ${m:+--model "$m"} \
      | awk -v c="$col" 'NR > 1 && $1 ~ /^[0-9]+$/ { print $c }'
  done
}

# The gate (docs/rounds.md, "The gate"): B is kept over A only if, target by target, B's numbers are lower by more than
# chance would give: the mean of B - A over its standard error under -2. Prints the mean difference and that t.
better() {
  paste "$1" "$2" | awk '{ d = $2 - $1; s += d; q += d * d; n++ }
    END { m = s / n; v = (q - n * m * m) / (n - 1); se = sqrt(v / n); t = (se > 0) ? m / se : (m < 0 ? -99 : 99)
          printf "%+.1f %+.1f\n", m, t; exit !(t < -2) }'
}

if [ -z "${REPLAY:-}" ]; then
  printf "round %s moves the arm. Is somebody at its power, to cut it? (yes) " "$round"
  read -r yes
  [ "$yes" = yes ] || { echo "round.sh: nothing moved"; exit 1; }
fi

names=""; k=0
for s in $SEEDS; do k=$((k + 1)); names="$names P$round$k N$round$k"; done
# shellcheck disable=SC2086
free $names || exit 1

# 1. Measure: the policy, closed loop, on the round's targets.
targets
box
weights "$before/policy.f64" "A$round"
k=0
walk_in || exit 1
for s in $SEEDS; do k=$((k + 1)); episode "A$round" "T$round$k" "P$round$k"; done
walk_out || exit 1
home || exit 1
set -- $(score P "$model"); p_real=$1; apart_before=$2; p_near=$3; n=$4
k_real=-
log "measured: policy $p_real mm ($p_near of $n within 1 cm); the simulator $apart_before mm from the arm"

# 2. Fit: the model again on what was recorded before this round, judged on this round's runs and on stage 0's.
# shellcheck disable=SC2086
build/fit "$HELD" $FIT > "$here/fit.txt"
candidate=$(awk '/^joint/ { printf "%s %s %s %s %s ", $4, $6, $8, $10, $12 }' "$here/fit.txt" | sed 's/ $//')
stage0=$(tail -1 "$here/fit.txt")
set -- $(score P "$candidate"); apart_after=$2
per P "$model" 5 > "$here/apart-model.txt"; per P "$candidate" 5 > "$here/apart-candidate.txt"
if [ "$stage0" = pass ] && better "$here/apart-model.txt" "$here/apart-candidate.txt" > "$here/gate-model.txt"; then
  model=$candidate; echo "$model" > "$here/model.txt"; kept_model=yes
else
  [ -n "$model" ] && echo "$model" > "$here/model.txt"; kept_model=no
fi
log "fit: the candidate is $apart_after mm from the arm against $apart_before (paired: $(cat "$here/gate-model.txt")), stage 0 $stage0: kept $kept_model"

# 3. Train: two seeds on the simulator with the model; the one that ends closer in the simulator goes to the arm.
ls "$ROUNDS"/*/model.txt > "$here/fits.txt"
# shellcheck disable=SC2046
"$RL/build/reach_ppo" family "$round" 5 $(cat "$here/fits.txt") > "$here/family.txt"
for t in 1 2; do
  mkdir -p "$here/train$t"
  [ -n "${REPLAY:-}" ] && [ -f "$REPLAY/policy$t.f64" ] && { cp "$REPLAY/policy$t.f64" "$here/train$t/policy.f64"; cp "$REPLAY/eval$t.txt" "$here/train$t/eval.txt"; continue; }
  # shellcheck disable=SC2086
  "$RL/build/reach_ppo" train "$here/train$t" --seed "$t" $threads ${model:+--model "$model"} \
    ${TRAIN:---init $before/policy.f64 --held $half --updates 400 --models $here/family.txt} > "$here/train$t.log" 2>&1 &
done
wait
for t in 1 2; do
  grep -c "^policy ppo seed" "$here/train$t/eval.txt" 2> /dev/null | grep -q "^3$" || { log "training seed $t did not end: $(tail -1 "$here/train$t.log")"; exit 1; }
done
# a round over the basket is judged over the basket: the trainer's own eval.txt is of half and half
judged=eval.txt
if [ "$ZONE" = basket ]; then
  judged=eval-basket.txt
  for t in 1 2; do
    # shellcheck disable=SC2086
    "$RL/build/reach_ppo" eval "$here/train$t/policy.f64" ${model:+--model "$model"} --basket > "$here/train$t/$judged"
    grep -c "^policy ppo seed" "$here/train$t/$judged" | grep -q "^3$" || { log "training seed $t was not scored over the basket"; exit 1; }
  done
fi
best=$(for t in 1 2; do awk -v t=$t '/^policy/ { f += $12; n++ } END { print f / n, t }' "$here/train$t/$judged"; done | sort -n | head -1 | cut -d' ' -f2)
log "trained: seed $best ends closer in the simulator ($(awk '/^policy/ { f += $12; n++ } END { printf "%.1f", f / n / 1000 }' "$here/train$best/$judged") mm)"

# 4. Measure the new policy on the same targets, and keep it only if it ends closer on the arm.
weights "$here/train$best/policy.f64" "B$round"
k=0
walk_in || exit 1
for s in $SEEDS; do k=$((k + 1)); episode "B$round" "T$round$k" "N$round$k"; done
at_rest=0; { walk_out && home; } || at_rest=1
set -- $(score N "$model"); n_real=$1; n_near=$3
per P "$model" 3 > "$here/real-before.txt"; per N "$model" 3 > "$here/real-new.txt"
if better "$here/real-before.txt" "$here/real-new.txt" > "$here/gate-policy.txt"; then cp "$here/train$best/policy.f64" "$here/policy.f64"; kept_policy=yes; else cp "$before/policy.f64" "$here/policy.f64"; kept_policy=no; fi
log "new policy: $n_real mm ($n_near of $n within 1 cm) against $p_real (paired: $(cat "$here/gate-policy.txt")): kept $kept_policy"

# 5. The table, and the episodes the next round fits on.
[ -f "$ROUNDS/table.tsv" ] || printf "round\tpolicy_mm\tnear\tscripted_mm\tsim_apart_mm\tcandidate_apart_mm\tmodel_kept\tnew_policy_mm\tnew_near\tpolicy_kept\n" > "$ROUNDS/table.tsv"
printf "%s\t%s\t%s/%s\t%s\t%s\t%s\t%s\t%s\t%s/%s\t%s\n" "$round" "$p_real" "$p_near" "$n" "$k_real" "$apart_before" "$apart_after" "$kept_model" "$n_real" "$n_near" "$n" "$kept_policy" >> "$ROUNDS/table.tsv"
ls "$here"/P*.EP "$here"/N*.EP > "$here/fit-next.txt"
tail -1 "$ROUNDS/table.tsv"
exit $at_rest
