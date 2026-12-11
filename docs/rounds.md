# Rounds: measure, fit, train, measure again

`train/round.sh <n>` is one round of the loop that makes the simulator and the policy better together. A round:

1. **Measure.** The policy of round n-1 is given 48 new targets on the arm, eight seeds of six, and runs **closed
   loop** on the board (`REACH.ELF`, docs/policy.md): it reads the arm every cycle and sees the request it holds. Its
   weights go to the card as `A<n>.TXT` (cancho-rl `c1_export.py`), the targets as `T<n><k>.TXT`. cancho-robot's
   `tests/reach_real.py` says how far the real gripper ended from each target and how far the simulator's was, given
   the same requests. Rounds 1 to 3 ran open-loop plans instead (`EPISODE.ELF`, the policy's requests worked out in
   the simulator).
2. **Fit.** `build/fit` (`train/fit.cho`) fits the joint model on the episodes named in `FIT`, stage 0's held-out
   episode in `HELD`. **Gate:** the candidate is kept only if stage 0 still passes and the simulator with it is closer
   to this round's real runs than the model before.
3. **Train.** Two seeds of PPO on the simulator with the model kept (`c1_reach_ppo.py --held --model`, which hands it
   to cancho-robot's `reach_env`); the one that ends closer in the simulator goes on.
4. **Measure again.** The new policy (`B<n>.TXT`) on the same 48 targets. **Gate:** it is kept only if it ends closer on the arm.
5. **Write it down.** A line of `table.tsv`; the round's folder keeps targets, weights, episodes, model, policies, a log.

Somebody is at the arm's power for every run until the stop cuts it (docs/self-training.md, section 4): a round that
moves the arm asks for that yes first. `REPLAY=<folder>` computes a round from episodes already recorded, with no arm.

## Round 1, 2026-12-09

Done by hand on the left arm, then run again through the script on its recorded episodes, which gives the same line:

| | on the arm, mean final distance | within 1 cm |
|---|---|---|
| policy trained on stage 0's model | 9.2 mm | 14 / 24 |
| policy trained on the refitted model | **6.1 mm** | **21 / 24** |
| scripted | 14.8 mm | 8 / 24 |

The refitted model put the simulated gripper 3.7 mm from the real one, against 5.8 mm. Both gates were seen refusing:
swapped episodes keep the old policy, and a fit on small moves alone keeps the old model.

## Round 2, 2026-12-09

The first round run by the script on the arm, 12 runs, none refused:

| | on the arm, mean final distance | within 1 cm |
|---|---|---|
| policy of round 1 | **4.7 mm** | **24 / 24** |
| policy trained on round 2's model | 6.6 mm | 20 / 24 |
| scripted | 12.3 mm | 13 / 24 |

The refit (all reach runs so far) brought the simulator from 3.0 to 2.1 mm of the arm and was kept. It makes joint 3
slower (delay 3 cycles, gain 3), and both training seeds ended 8.1 mm from the targets in that simulator, against
5.3 to 6.0 mm in round 1's: a harder simulator gave a more cautious policy, worse on the arm, and the gate kept
round 1's. A first attempt stopped at its first run: the line `EPISODE.ELF P20000.PLN P20000.EP` lost bytes on the console's
serial line and was answered with the usage (first read as the name being refused; corrected the same day). Episodes
are now named by round and place (`P21`), which keeps the line short.

## Round 3, 2026-12-09

Training started from round 2's policy (round 1's), 400 updates; 12 runs, none refused. Nothing was kept:

| | on the arm | within 1 cm |
|---|---|---|
| policy of round 1 | **6.8 mm** | 17 / 24 |
| the same, trained 400 more updates on round 2's model | 8.0 mm | 17 / 24 |
| scripted | 13.5 mm | 7 / 24 |

The refit was no closer to the arm (4.5 mm both) and was not kept. Round 1's policy has now ended 4.7 and 6.8 mm
from two sets of 24 targets of the same kind: a set's draw moves the mean by about 2 mm, as much as the differences
rounds 2 and 3 were judging. Before another round: more targets a round, or the same targets held between the
policies compared (as now) with the gate asking for a margin larger than that spread.

## The gate

From the three rounds' episodes (2026-12-09): over 72 targets, round 1's policy ends with a spread of 3.6 mm a target,
so a mean of 24 has a spread of about 0.7 mm; and comparing two policies on the same targets, the standard error of
the mean difference was 1.0 to 1.5 mm. A change is therefore judged target by target: B is kept over A only if the
mean of B - A, over its standard error, is under -2. Run again on the recorded rounds, that gate keeps round 1's refit
(t -2.3) and refuses round 1's new policy (t -2.0, on the line), round 2's and round 3's: with 24 targets round 1's
3 mm was likely, not shown. A round is now 48 targets (eight seeds), and the scripted policy is measured only with
`SCRIPTED=1`: it lost every round, t 2.5 to 5.3.

## Training

Round 2 trained from zero on its fit and its policy was worse on the arm; round 3 trained further from round 1's on
one fit and gained nothing. A round now trains from the policy before, on a family of models: every round's model
and five moved a step from them (cancho-rl `scripts/c1_family.py`, `c1_reach_ppo.py --models`). On six models moved
from the current fit that no training saw, in the simulator, mean final distance:

| policy | the six models |
|---|---|
| round 1's | 6.3 3.5 4.7 5.6 5.7 3.8 |
| from round 1's, 400 updates on the family | **4.9 3.3 4.2 4.9 5.0 3.5** |
| from zero, 400 updates on the family | 7.6 4.8 6.4 5.5 5.4 4.9 |

Better on all six. Whether that holds on the arm is round 4's to say.

## Round 4, 2026-12-09: closed loop

Not run through the script: docs/policy.md, sections 5 and 6. Round 1's policy run closed loop swung away from its
targets (8 to 9 mm at the end); the same policy trained to see the request it holds (D8, `--held`) ended **2.0 mm** from
twelve targets on the arm, eleven within 5 mm, none refused, against 6.3 mm for round 3's open-loop plans on the same
targets (paired t 4.3). That policy is round 5's starting point, and the script now measures closed loop. Run on that
recorded run (`REPLAY`, one seed), it gives the line `5 2.0 12/12 - 0.9 0.9 no 2.0 12/12 no`; a run that ended on
refusals stops it.

## Round 5, 2026-12-09: the first round closed loop

Through the script on the arm, 16 runs of `REACH.ELF`, none refused, 48 targets (eight seeds of six; the targets
drawn with cancho-rl `c1_reach_plan.py --targets-only`, two first attempts having stopped before the arm moved: the plan
maker read only a policy of 8 inputs, then its scripted plan, not used, was refused in the simulator):

| | on the arm, mean final distance | within 1 cm |
|---|---|---|
| policy of round 4 (closed loop, sees its request) | **1.9 mm** | **48 / 48** |
| the same, trained 400 more updates (`--held`, the family) | 2.1 mm | 48 / 48 |

Nothing was kept: the refit was no closer to the arm (1.1 mm both, t -0.6), and the new policy no better (t +1.9). The
simulator is now 1.1 mm from the arm on these runs, and round 4's policy holds 1.9 mm over 48 new targets after 2.0 on
round 4's twelve. What is left is near what the arm can show: a tick is 0.088 degree, and a joint's dead band is 3 to 10
ticks in the fit.

## What it is not yet

The trainer is torch, a comparison; in cancho it is cancho-rl's C2. The episodes are kept on the trainer's machine,
not in a repository. A round needs somebody at the arm's power.
