# Rounds: measure, fit, train, measure again

`train/round.sh <n>` is one round of the loop that makes the simulator and the policy better together. A round:

1. **Measure.** The policy of round n-1 and the scripted policy (inverse kinematics) are given 24 new targets on the
   arm, four seeds of six. A plan is the policy's simulated requests (cancho-rl `scripts/c1_reach_plan.py`), every
   cycle approved by the simulator first; `EPISODE.ELF` runs it. cancho-robot's `tests/reach_real.py` says how far the
   real gripper ended from each target and how far the simulator's was.
2. **Fit.** `build/fit` (`train/fit.cho`) fits the joint model on the episodes named in `FIT`, stage 0's held-out
   episode in `HELD`. **Gate:** the candidate is kept only if stage 0 still passes and the simulator with it is closer
   to this round's real runs than the model before.
3. **Train.** Two seeds of PPO on the simulator with the model kept (`c1_reach_ppo.py --model`, which hands it to
   cancho-robot's `reach_env`); the one that ends closer in the simulator goes on.
4. **Measure again.** The new policy on the same 24 targets. **Gate:** it is kept only if it ends closer on the arm.
5. **Write it down.** A line of `table.tsv`; the round's folder keeps plans, episodes, targets, model, policies, a log.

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
round 1's. A first attempt stopped at its first run: `EPISODE.ELF` refused the name `P20000.EP`, so episodes are now
named by round and place (`P21`).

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

## What it is not yet

Open loop: the arm is given the policy's requests and the policy does not see the arm. Closed loop is T8 (the policy
on the board). The trainer is torch, a comparison; in cancho it is cancho-rl's C2. The episodes are kept on the
trainer's machine, not in a repository.
