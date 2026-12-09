#!/bin/sh
# One round of the loop of docs/rounds.md: measure the policy on the arm, fit the arm's model again, train again on
# the simulator with it, and measure whether the new policy is better on the arm. Each step that changes something has
# a gate; what passes is kept in the round's folder, and the round adds one line to the table.
#
#     train/round.sh <round>
#
# The round's folder is $ROUNDS/<round>; the one before it ($ROUNDS/<round - 1>) gives the model (model.txt, 25
# numbers, or none: the model in cancho-robot's source) and the policy (policy.pt). Round 0's folder is made by hand
# with a policy in it.
#
#   ROBOT   a cancho-robot checkout, built: build/reach_env, build/sim_driver
#   RL      a cancho-rl checkout (scripts/c1_reach_plan.py, scripts/c1_reach_ppo.py)
#   PY      a python with torch, for those two (comparison helpers: the package itself is cancho)
#   FIT     the episode files the model is fitted on (a list, the round's own are added for the next round)
#   HELD    the stage 0 episode held out, which a new model must still pass (docs/stage0.md)
#   SEEDS   the seeds of the round's targets, six a seed (default: eight seeds from 10000 * round, 48 targets)
#   SCRIPTED 1 to measure the scripted policy too (default 0: rounds 1 to 3 showed it worse every time, t 2.5 to 5.3)
#   ROUNDS  where the rounds are kept (default build/rounds)
#   TRAIN   arguments for the trainer (default: start from the round before's policy, 400 updates, on a family of
#           models: every round's model so far and 5 moved a step from them, cancho-rl scripts/c1_family.py;
#           docs/rounds.md, "Training")
#   BOARD, SSH_OPTS, SAY   as train/bench.sh: the board's SSH address and options, and a command that types a line at
#           its console and prints what came back. SAY is asked for nothing while another program sends a kernel.
#   REPLAY  a folder of episodes and targets already recorded (<name>.EP, <name>.targets): the arm is not used, and
#           the round is computed from them. How the loop is tested without a person at the power.
#
# Somebody is at the arm's power for every run until the stop cuts it (docs/self-training.md, section 4): a round that
# uses the arm asks for that person's yes before it moves anything.
set -eu
cd "$(dirname "$0")/.."
round=$1
ROUNDS=${ROUNDS:-build/rounds}
here=$ROUNDS/$round
before=$ROUNDS/$((round - 1))
mkdir -p "$here"
[ -f "$before/policy.pt" ] || { echo "round.sh: $before/policy.pt is missing" >&2; exit 2; }
model=""
[ -f "$before/model.txt" ] && model=$(cat "$before/model.txt")
SEEDS=${SEEDS:-$(awk -v r="$round" 'BEGIN { for (i = 0; i < 8; i++) printf "%d ", 10000 * r + 100 * i }')}
SCRIPTED=${SCRIPTED:-0}
REST="4 -101 96 -95 8"
log() { echo "$*" | tee -a "$here/log.txt"; }

# One episode on the arm: the plan put on the card, run, and its file brought back and held to the card's hash.
episode() {
  plan=$1; name=$2
  if [ -n "${REPLAY:-}" ]; then
    cp "$REPLAY/$name.EP" "$here/$name.EP"; cp "$REPLAY/$name.targets" "$here/$name.targets"; return 0
  fi
  cycles=$(awk '!/^#/ { c += $6 } END { print c }' "$plan")
  # shellcheck disable=SC2086
  board/put.sh ${SSH_OPTS:-} "$BOARD" "$plan" "TRAIN/IN/$name.PLN" | tail -1
  $SAY "arm power on" > /dev/null
  sleep 3
  $SAY "EPISODE.ELF $name.PLN $name.EP" > /dev/null
  sleep $((cycles / 20 + 8))
  $SAY "arm rest" > /dev/null
  $SAY "arm power off" > /dev/null
  # shellcheck disable=SC2086
  ssh ${SSH_OPTS:-} "$BOARD" "cat TRAIN/EP/$name.EP" < /dev/null 2> /dev/null | tr -d '\r' | grep "^[0-9][0-9]*	" | cut -f2- > "$here/$name.EP"
  # shellcheck disable=SC2086
  want=$(ssh ${SSH_OPTS:-} "$BOARD" "sum TRAIN/EP/$name.EP" < /dev/null 2> /dev/null | tr -d '\r' | tail -1 | cut -c1-64)
  if command -v sha256sum > /dev/null 2>&1; then have=$(sha256sum "$here/$name.EP" | cut -d' ' -f1); else have=$(shasum -a 256 "$here/$name.EP" | cut -d' ' -f1); fi
  [ "$have" = "$want" ] || { log "episode $name: the file brought back is not the card's"; exit 1; }
  tail -1 "$here/$name.EP" | grep -q "^end plan-end" || { log "episode $name: $(tail -1 "$here/$name.EP")"; exit 1; }
}

# The k-th seed's episode is <prefix><round><k>, short so that the line typed at the console is short: the serial line
# to the console loses bytes of a long line (corrected 2026-12-09: `EPISODE.ELF P20000.PLN P20000.EP` arrived garbled
# and was answered with the usage; the name's length was not what was refused). SAY should type slowly for long lines.
# The plans of one policy for the round's targets, made in the simulator with the model the policy was trained on.
plans() {
  policy=$1; prefix=$2; m=$3
  k=0
  for s in $SEEDS; do
    k=$((k + 1))
    [ -n "${REPLAY:-}" ] && continue
    # shellcheck disable=SC2086
    "$PY" "$RL/scripts/c1_reach_plan.py" "$policy" "$ROBOT/build/reach_env" "$ROBOT/build/sim_driver" "$s" 6 $REST \
      "$here" "$prefix$round$k" ${m:+--model "$m"} > /dev/null
  done
}

# How far the gripper ended from the targets, on the arm: the mean in mm over the round's targets, and the mean
# distance between the real gripper and the simulator's with model $2.
score() {
  prefix=$1; m=$2
  k=0
  for s in $SEEDS; do
    k=$((k + 1))
    python3 "$ROBOT/tests/reach_real.py" "$ROBOT/build/sim_driver" "$here/$prefix$round$k.EP" "$here/$prefix$round$k.targets" ${m:+--model "$m"} | tail -1
  done | awk '{ r += $3 * $NF; a += $7 * $NF; k += $9; n += $NF } END { printf "%.1f %.1f %d %d\n", r / n, a / n, k, n }'
}

# One column of reach_real's lines, a target a line, over the round's targets in order: 3 how far the real gripper
# ended, 5 how far it was from the simulator's with model $2.
per() {
  prefix=$1; m=$2; col=$3
  k=0
  for s in $SEEDS; do
    k=$((k + 1))
    python3 "$ROBOT/tests/reach_real.py" "$ROBOT/build/sim_driver" "$here/$prefix$round$k.EP" "$here/$prefix$round$k.targets" ${m:+--model "$m"} \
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

# 1. Measure: the policy and the scripted policy on the round's targets.
plans "$before/policy.pt" P "$model"
[ "$SCRIPTED" = 1 ] && plans scripted K "$model"
k=0
for s in $SEEDS; do
  k=$((k + 1)); episode "$here/P$round$k.PLN" "P$round$k"
  [ "$SCRIPTED" = 1 ] && episode "$here/K$round$k.PLN" "K$round$k"
done
set -- $(score P "$model"); p_real=$1; apart_before=$2; p_near=$3; n=$4
k_real=-; k_near=-
[ "$SCRIPTED" = 1 ] && { set -- $(score K "$model"); k_real=$1; k_near=$3; }
log "measured: policy $p_real mm ($p_near of $n within 1 cm), scripted $k_real mm ($k_near of $n); the simulator $apart_before mm from the arm"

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
python3 "$RL/scripts/c1_family.py" "$round" 5 $(cat "$here/fits.txt") > "$here/family.txt"
for t in 1 2; do
  [ -n "${REPLAY:-}" ] && [ -f "$REPLAY/policy$t.pt" ] && { mkdir -p "$here/train$t"; cp "$REPLAY/policy$t.pt" "$here/train$t/policy.pt"; cp "$REPLAY/eval$t.txt" "$here/train$t/eval.txt"; continue; }
  # shellcheck disable=SC2086
  "$PY" "$RL/scripts/c1_reach_ppo.py" "$ROBOT/build/reach_env" "$here/train$t" --seed "$t" ${model:+--model "$model"} \
    ${TRAIN:---init $before/policy.pt --updates 400 --models $here/family.txt} > "$here/train$t.log" 2>&1
done
best=$(for t in 1 2; do awk -v t=$t '/^policy/ { f += $12; n++ } END { print f / n, t }' "$here/train$t/eval.txt"; done | sort -n | head -1 | cut -d' ' -f2)
log "trained: seed $best ends closer in the simulator ($(awk '/^policy/ { f += $12; n++ } END { printf "%.1f", f / n / 1000 }' "$here/train$best/eval.txt") mm)"

# 4. Measure the new policy on the same targets, and keep it only if it ends closer on the arm.
plans "$here/train$best/policy.pt" N "$model"
k=0
for s in $SEEDS; do k=$((k + 1)); episode "$here/N$round$k.PLN" "N$round$k"; done
set -- $(score N "$model"); n_real=$1; n_near=$3
per P "$model" 3 > "$here/real-before.txt"; per N "$model" 3 > "$here/real-new.txt"
if better "$here/real-before.txt" "$here/real-new.txt" > "$here/gate-policy.txt"; then cp "$here/train$best/policy.pt" "$here/policy.pt"; kept_policy=yes; else cp "$before/policy.pt" "$here/policy.pt"; kept_policy=no; fi
log "new policy: $n_real mm ($n_near of $n within 1 cm) against $p_real (paired: $(cat "$here/gate-policy.txt")): kept $kept_policy"

# 5. The table, and the episodes the next round fits on.
[ -f "$ROUNDS/table.tsv" ] || printf "round\tpolicy_mm\tnear\tscripted_mm\tsim_apart_mm\tcandidate_apart_mm\tmodel_kept\tnew_policy_mm\tnew_near\tpolicy_kept\n" > "$ROUNDS/table.tsv"
printf "%s\t%s\t%s/%s\t%s\t%s\t%s\t%s\t%s\t%s/%s\t%s\n" "$round" "$p_real" "$p_near" "$n" "$k_real" "$apart_before" "$apart_after" "$kept_model" "$n_real" "$n_near" "$n" "$kept_policy" >> "$ROUNDS/table.tsv"
ls "$here"/P*.EP "$here"/N*.EP > "$here/fit-next.txt"
tail -1 "$ROUNDS/table.tsv"
