# Rounds: measure, fit, train, measure again

`train/round.sh <n>` is one round of the loop that makes the simulator and the policy better together. A round:

1. **Measure.** The policy of round n-1 is given 48 new targets on the arm, eight seeds of six, and runs **closed
   loop** on the board (`REACH.ELF`, docs/policy.md): it reads the arm every cycle and sees the request it holds. Its
   weights go to the card as `A<n>.TXT` (cancho-rl `reach_ppo weights`), the targets as `T<n><k>.TXT`. cancho-robot's
   `tests/reach_real.py` says how far the real gripper ended from each target and how far the simulator's was, given
   the same requests. Rounds 1 to 3 ran open-loop plans instead (`EPISODE.ELF`, the policy's requests worked out in
   the simulator).
2. **Fit.** `build/fit` (`train/fit.cho`) fits the joint model on the episodes named in `FIT`, stage 0's held-out
   episode in `HELD`. **Gate:** the candidate is kept only if stage 0 still passes and the simulator with it is closer
   to this round's real runs than the model before.
3. **Train.** Two seeds of PPO on the simulator with the model kept, at the same time: cancho-rl's `reach_ppo train
   --held --model`, the trainer in cancho, which calls cancho-robot's task in its own process. No torch since
   2026-12-15 ("Training without torch", below); the one that ends closer in the simulator goes on.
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

## Round 6, as designed (2026-12-11): over the basket, from above

Round 5's policy reaches only the air it was trained in: targets drawn from stage 0's box of angles (cancho-robot
`src/reach.cho`, `least`/`most`/`work_*`), the gripper 6 to 15 cm in front of the base, 31 to 34 cm up, pointing up as
at rest. C3 (docs/camera-reach.md) found no target can be put there: the gripper pointing up has its own body under
its tips, where the target would stand. Round 6 trains the gripper to come down on a target from above.

The basket, measured with the tape on 2026-12-11 from the gripper's tips at rest (`arm pose`: x 69.3, y −3.3,
z 297.0 mm in the arm's base frame, +x forward, +y to the arm's left): the near rim 4 cm behind the tips, the far rim
10 cm ahead, the left wall 8 cm to the left, the right wall 30 cm to the right, the floor 39 cm below. The arm stands
in the basket, its base raised about to the rim (two photographs, and the model's 29.7 cm from base to tips against
the basket's 9.5 cm depth). In the base frame the inside is x 29..169 mm, y −303..+77 mm, floor near z −95 mm, rim
near z 0. A first reading of the rim as 3 cm below the tips did not fit the model and was taken again.

`safety.cho` already holds this basket: its tray is a solid box up to the mount's height over 35 by 45 cm, which
contains the measured inside. With the tower and the link radii as they are (lex-robot's estimates, 5 to 6.5 cm), a
search over a grid of tips 6 to 16 cm out, 10 cm either side and 8 to 32 cm up, keeping the gripper pointing down and
taking for each point the pose with most room (numpy, the arm's model, safety.cho's geometry), finds one small zone
clear by more than the margin: **x 14 to 16 cm, y −6 to −2 cm, z 8 to 17 cm**, clear by 13 to 20 mm. The tower bounds
it (the elbow, behind the base, swings into it), and the gripper cannot point down closer than 10 cm to the base. Its
poses are within the arm's measured ranges (the wrist up to 100 of its 101.5 degrees), and the straight path in
angles from rest to each stays 13 mm clear. Radii of 3 to 3.5 cm would give a zone of about 6 by 16 cm; that is a
change of the safety core the owner did not take.

Decisions for the owner, **taken 2026-12-11: the basket stays solid and the target stands on a support ("Zona
pequeña").** The first design (a box 22 to 30 cm up, a basket box added to the core) was made on the wrong reading of
the rim and is withdrawn.

- **D1. The zone**: targets drawn as now (a pose in a box of angles, then where the gripper is) from joint 0 9 to 30,
  joint 1 −92 to −54, joint 2 0 to 66, joint 3 75 to 100, joint 4 −20 to 40, kept only if the tips are in the zone, the
  gripper points down (its axis within 40 degrees of vertical) and `safety.approve` passes the pose. What the policy
  may ask (`least`/`most`, `BOX.TXT`, `aim`'s box) must also hold rest and the way there: joint 0 −3 to 30, joint 1
  −102 to −54, joint 2 0 to 97, joint 3 −95 to 100, joint 4 −20 to 40. The wrist turns about 185 degrees on the way.
  **Built 2026-12-11** (cancho-robot branch round6-basket: `reach.in_basket`, `reset_in`, `reach_env --basket|--half`,
  `tests/basket_check.py`, seven checks against numpy, eleven mutants each failing one; cancho-rl branch
  round6-basket: `c1_reach_ppo.py --zone`, `c1_reach_plan.py --basket`). The simulator then showed the zone cannot be
  reached from rest within an episode: the left arm's model turns the wrist about a degree a cycle (12 ticks), and
  120 cycles do not turn it 190. **Decided (the owner, 2026-12-11): a basket episode begins at a ready pose**,
  `reach.ready` (19, −59, 29, 97, 8: the tips 15 cm out, 4 cm right, 12 cm up, pointing down), and the way from
  rest to ready is walked before the episodes, a degree a cycle, not learned. From ready, the scripted policy
  (inverse kinematics every cycle) ends 9.1 mm from eight basket targets on average in the simulator; from rest it
  ended 205 mm away. On the arm, REACH.ELF's targets file says `rest 19 -59 29 97 8`, so its hold and its walk back
  between targets are at ready; the arm is walked from rest to ready before it and back after it.
  **Trained in the simulator, 2026-12-11** (D4 before D3, on round 5's family of models: a first look, to be done
  again if D3's refit changes the model): from round 5's policy, `--held --zone half`, two seeds of 400 updates.
  Round 5's policy itself ends 31.7 mm from basket targets, 8% within 1 cm. Seed 1 ends 3.0 mm, 91%; seed 2 4.0 mm,
  85%; 400 more updates of seed 1 do no better (3.4 mm). Every miss was a target 8 to 10 cm up, every refusal
  `collision.tray`: the gripper's capsule (6.5 cm) and the margin (1 cm) leave the tips less than a centimetre there.
  **The zone's floor was raised to 10 cm (the owner, 2026-12-11)**: z 10 to 17 cm. Seed 1's policy on it: 600 targets
  of 600 within 1 cm, 1.9 mm on average, one cycle refused.
- **D2. No change to the safety core**: the tray is the basket, the radii stay the estimates. The support and the
  bottle are not in the model; the gripper comes down on them from above, so only its tips meet them.
- **D3. One walk for both fits**: `poses` over the zone's box, as seeds 9 and 10, giving the camera's rows (seed 11,
  `fitcam --height`) and the simulator's (`train/fit.cho`, gated on a held episode). The wrist turned over loads the
  servos as stage 0 never did; if the refit does not hold, a term for that load is a decision of its own.
  **Before it, 2026-12-11:** `poses` (cancho-robot) and `train/plan.cho` drew poses in a box of angles and knew only the
  workspace bound; over the basket's box their walks put 138 of 956 steps (poses, seeds 9 to 11) into the tower or the
  tray, and the old plans hit in ten of the judge's cases, some of them stage 0's. Both now keep a move only if the arm is
  clear at every whole degree of the way, by `safety.collision_rule` at the left mount, and their judges hold that with
  a numpy model and a plain-Python one (`tests/armclear.py`) that share no code with safety.cho. From rest no walk into
  the basket's box is clear, so a plan takes a way in (`IN="19 -59 29 97 8" train/bench.sh ...`): rest to ready, 7 mm
  clear, then the box, and back the same way.
  **On the arm, 2026-12-11 evening (the owner at the power), D3 was not done.** The camera's walk failed: with the
  gripper pointing down the sticker faces the basket (none of 8 poses), moved to the gripper's upper face it was seen in
  10 of 16 under one lamp, then the light changed and its pink paled under what spot can tell from the background;
  the tower's head camera (on the Pi 5, the head turned by hand) saw it in 9 of 30. Going home, the board refused a
  step (`collision.tray`): the request itself hit, a walk of four degrees from ready to rest that had been checked
  the other way only. Looking at it found what the plans missed: **the joints do not move together** (the elbow is
  ahead of the wrist), so every request clear is not enough. The walk back of a basket plan, every request 2.7 mm
  clear, has poses in between 26.5 mm in the tray. Now `plan.cho` walks one joint at a time (1 to 5 in, 5 to 1 out,
  7 mm clear both ways for rest and ready) and keeps a move only if every pose between it and the two requests
  before it is clear (`box_free`, a grid of two degrees); `poses` checks the box between two steps; the judges check
  the same corners (the plan.cho of earlier that day fails on both basket plans, the poses of earlier on 6 of 910
  steps). Stage 0's plans change: their walks are one joint at a time. `bench.sh` turns the torque off only when the
  arm is where the plan ends: an episode cut short over the basket keeps its torque.
  The first episode then (seed 9) found a second miss: with the wrist still up, the elbow coming down asked for the
  gripper 41 mm from the base, under the core's workspace bound (`limit.workspace`), and the episode ended on three
  refusals at cycle 223, the torque kept, the arm walked home by hand. A request is now also inside the bound
  (`safety.within_workspace`; the poses between are judged for collisions only, since the core judges the request),
  and no walk one joint at a time reaches ready from rest inside it: the way in is (19, −59, 42, 85, 8), 8 mm clear.
  `TRAIN/IN/BOX.TXT` on the board was still stage 0's box and refused the walk; it is now D1's.
  **The two episodes, seeds 9 and 10, ran whole**: 3,864 and 3,858 cycles, none refused, the arm home and the torque
  off by itself. `fit` on them, each held out once, passes both ways (held error 1,572 to 6,332 quarter ticks a joint,
  against 7,728 to 50,068 for the at-once model). Over the basket the wrist's model moves from round 5's
  (d 3, k 3, v 16, b 3, o −3) to (3, 3, 16, 6, +3): the turned-over wrist loads its servo the other way, as D3 expected;
  no new term was needed. The camera's rows (seed 11) are still to take, in daylight.
  Trained again in the simulator on round 6's family (rounds 1 to 5, the basket's fit, moved a step: `c1_family.py 6`),
  from the policy trained before it, `--held --zone half`, two seeds of 400 updates. On the basket's fit, 600 targets
  (three seeds of 200), `--zone basket`:

  | | mean final distance | within 1 cm | refused cycles |
  |---|---|---|---|
  | the policy before (trained on round 5's family) | 1.90 mm | 600 / 600 | 22 |
  | seed 1, 400 updates more | **0.99 mm** | 600 / 600 | **1** |
  | seed 2 | 1.23 mm | 600 / 600 | 8 |

  The fit it is measured on is in the family it trained on: this says the policy fits the new model, not that it holds
  on the arm. That is the next run on the arm (seed 1's policy, `stage0/build/rounds/6/train1/policy.pt`).
  **On the arm, the same night (the owner at the power):** the arm walked rest to ready one joint at a time by way of
  (19, −59, 42, 85, 8); `REACH.ELF B6.TXT T61.TXT` (seed 60000, six basket targets) ended on the first target at cycle
  148 on three `ik.jump` refusals of joint 2. The policy took the shoulder down to −98 degrees (its reading at the
  range's end) and, asking it back up 4 degrees a cycle, got more than the core's jump ahead of where the loaded
  shoulder was. The simulator's shoulder climbs faster than the arm's under the basket's load: episodes 9 and 10 moved
  it a few degrees a second, never for long. Before 200 walks back to ready had been judged clear in the simulator
  (2.6 mm least); the arm was walked home joint by joint, the torque off. Next: fit joint 2 on this run's file
  (`stage0/build/rounds/6/N61.EP`), whose moves are the policy's own, and train again.
  **Found the same night, and done:** replayed in the simulator, that run's first target was REACHED (1.7 mm on the arm,
  1.5 in the simulator); the refusals were REACH.ELF's own walk back to ready, 4 degrees a cycle (80 a second), with
  the loaded shoulder climbing about 44 at most. `servo temp` (docs/servo-temp.md, built for this) read the arm at
  37 to 41 C and under 7 % of load holding still, so neither heat nor torque. The walk is now 2 degrees a cycle;
  REACH.ELF rebuilt, approved by the owner's word, and run again on the same 48 targets (eight seeds of six):

  | round 6's policy, on the arm over the basket | mean final distance | within 1 cm | refused cycles | the simulator apart |
  |---|---|---|---|---|
  | seed 1, trained on round 6's family | **1.9 mm** | **48 / 48** | 3 of 7,775 | 1.1 mm |

  D5's bar for C3's policy (under 5 mm, 46 of 48) is passed. Round 5's policy was not run on these targets (it ends
  31.7 mm from basket targets in the simulator), so the gate's paired comparison was not made. The servos read 38 to
  45 C over the eight runs. Next: C3, the bottle on its support, and the camera's rows (seed 11) in daylight.
- **D4. Training from round 5's policy**: `c1_reach_ppo.py --held` on the family, targets half from the zone and half
  from stage 0, two seeds, 400 updates. The new pose shares little with the old, so this may start no closer than
  zero; from zero lost every time it was tried, so it is the second try, not the first.
- **D5. The judge**: 48 targets in the zone on the arm (eight seeds of six), by the servos' readings. Round 5's policy
  on them is the baseline; round 6's is kept if the gate (t under −2) says closer, and is C3's policy if its mean is
  under 5 mm with 46 of 48 within 1 cm. Then C3: the bottle on a support that puts its cap 19.5 to 26.5 cm above the
  basket's floor, at 14 to 16 cm out and 2 to 6 cm to the right of the base.

The board is not changed by any of this until D1's box is built and the simulator has judged it.

## Round 7, proposed (2026-12-11, night): the gripper round the bottle

**What the owner showed.** C3 as designed needs the camera's fit over the basket, which the evening's light did not
give (the front camera's frame at 16 to 77 of brightness; spot found only edge noise). The owner then held the arm, its
torque off, and read it with `arm pose`: the gripper's jaws round the top of a small ink bottle that stands on a
speaker inside the basket, the jaws' tips about the basket's rim. Two poses, each read five times the same:

| what | joints (degrees) | gripper in the arm's frame (mm) | the safety core's model |
|---|---|---|---|
| the tip on the cap | 11.0 −31.8 52.5 89.6 8.4 | 97.8, −12.6, 37.6 | 37 mm into the tray |
| the jaws round the cap: **the goal** | 5.5 −31.6 60.0 80.3 8.4 | 96.4, −6.7, 19.2 | 56 mm into the tray |

Both are clear in the room. The owner: the bottle's place is right; the limits are what is wrong; and grasping it is
the round's end.

**Measured by touch** (2026-12-12, the tip pointing down, five readings each, all alike):

| touch | joints (degrees) | gripper (mm) |
|---|---|---|
| the basket's rim, front corner | 8.2 7.1 24.8 68.8 8.7 | 189.0, −22.8, 2.9 |
| the speaker's top | 41.2 7.0 33.1 69.2 8.4 | 127.1, −78.9, −5.7 |
| the cap's top (the bottle moved since the night) | 14.8 −12.9 37.7 89.1 8.4 | 121.3, −22.9, 38.4 |

The rim is at the height of the arm's mount, where the model's tray already ends. What refuses the grasp is the
gripper's capsule: 6.5 cm round a 98 mm segment whose end is the tip, so it reaches 6.5 cm past the tip, below it.
The judge's clearance (mm, after the 1 cm margin) of each pose under three models:

| pose | today | radius 3.5 cm | radius 3.5 cm, its round end AT the tip |
|---|---|---|---|
| tip on the cap (night) | −37.4 | −7.4 | +10.3 |
| **the grasp** | −55.7 | −25.7 | **+6.4** |
| tip on the cap (day) | −36.7 | −6.7 | +11.4 |
| touching the speaker | −80.7 | −50.7 | −18.7 |
| touching the rim | −72.0 | −42.0 | −8.3 |

The last column clears the three poses that are free and still refuses the two that touch. Lowering the tray to the
speaker's top (6 mm) changes the grasp to +10.1 and refuses both touches still.

 `safety.cho` takes the tray as one solid box, ±17.5 by ±22.5 cm, from the floor to the
arms' mounts: the basket's inside, and the air over the speaker, are solid in it. And the gripper's capsule is 6.5 cm
in radius (and 1 cm of margin), where the jaws are 3 to 4 cm across and the wrist's block, measured by the owner with a ruler on 2026-12-12, 7 cm
across: a capsule of 3.5 cm would hold it.

**On the arm** (2026-12-12, this branch's kernel loaded from memory, the owner at the power): from rest, joint by
joint, to 2 cm over the cap, then down in 5 mm steps, offset 6 mm as the night's grasp was from its touch. Every
step was accepted, down to a request whose tip is at z 23 mm, which the old capsule refused. The arm stopped at
27.7 mm (loads 12 % at most): the jaws were **closed**, and their tips rested on the cap. The owner had opened them by
hand for the night's grasp; the kernel does not write servo 6, so nothing opens them. Back at rest, torque off.

, in cancho-robot first, where the core is held to its tests):
- **R7.1 The basket as a container**: its floor, its walls up to the rim, at their measured places, in place of the
  solid box; the speaker and the bottle as boxes of their own. Measured by touch, as above: the rim nearest the
  bottle, the speaker's top, the cap's top (three touches, five readings each). The wrist block's width is measured: 7 cm.
- **R7.2 The gripper's capsule its real size**: radius 3.5 cm from the 7 cm width, keeping the 1 cm margin (6.5 cm today).
- **The judge**: both poses above clear in the new model, by `tests/armclear.py` and cancho-robot's numpy check, each
  seen refusing them first (as now); every pose a walk passes through still judged as round 6 does.
- **R7.3 The jaws**: closing the gripper is a write to servo 6, which the kernel does not make today (`arm.cho`'s
  `write_one` refuses all but `safety.approve`'s 1 to 5). A design of its own: its torque, how a grasp is known to
  hold, and what stops it: proposed in docs/gripper.md (G1 to G8).
- Then the zone lowered to the grasp's height, the policy trained again, and the arm.



The trainer is torch, a comparison; in cancho it is cancho-rl's C2. The episodes are kept on the trainer's machine,
not in a repository. A round needs somebody at the arm's power.

## Training without torch, 2026-12-15

`train/round.sh` no longer calls torch. The trainer is cancho-rl's `reach_ppo` (its docs/design.md, sections 53 to
55): PPO written in cancho, with cancho-robot's task called in the trainer's own process. A round's policy is
`policy.f64` (every parameter, binary64); `reach_ppo weights` writes the file the board reads. The two seeds train at
the same time. A `policy.pt` of an earlier round is converted once with cancho-rl `scripts/c2_convert.py`, and the
script says so when it finds one. The round's targets and the family of models come from the same program
(`reach_ppo targets`, `reach_ppo family`; cancho-rl's design, section 56): for round 5's eight seeds `targets` writes
byte for byte the files that round used on the arm, and round 5 replayed with the family made in cancho gives the
same lines of the table. A seed's family is another one than Python drew, of the same kind. The arm's
episodes are scored by cancho-robot's `reach_real` (`tools/reach_real.cho`), which gives byte for byte the lines its
Python did on the 48 episodes kept from rounds 2, 3, 5 and 6, with three models. With it a round runs no Python at
all: this script, awk, and programs built from cancho. Round 5 replayed with no Python on the PATH gives the same
log and the same line of the table.

Tried on round 5's recorded runs (`REPLAY`, no arm), from round 4's policy converted:

- The weights file for the board, `A5.TXT`, is byte for byte the one torch's export wrote that day.
- The measured line is the recorded one: 1.9 mm, 48 of 48, the simulator 1.1 mm from the arm. The table's row is
  `5 1.9 48/48 - 1.1 1.2 no 2.1 48/48 no`; the recorded row has 1.1 for the candidate model, because this replay
  fitted on a list of episodes chosen today (W2, W3 and rounds 3 and 4's), not the list of that day, which was not
  kept.
- Training, 400 updates on the same family of models: the two seeds end 2.26 and 1.99 mm from the targets in the
  simulator; torch's two ended 1.98 and 1.63 mm that day. The policy they both start from scores 1.65 mm. So neither
  trainer improved on a policy this good in the simulator, and this one's seeds ended about 0.3 mm behind torch's.
  cancho-rl's design, sections 55 and 57, has twelve seeds from nothing: this trainer equals torch run in float64,
  and torch in float32, as it was used, ends 9% closer. Trained in binary32 this trainer ends where it does in
  binary64, so the precision is not the cause; what is, is not known. **Corrected 2026-12-17:** cancho-rl's design,
  sections 61 and 62, trained round 6's 24 seeds each way: over the basket the three are not told apart, torch in
  float32 is behind torch in float64 there by as much as it was ahead here, and the 9% was chance.
- Time: each training shares its forward passes over `THREADS` threads (default 4; cancho-rl's design, section 59),
  and the policy is the same file whatever the number. cancho-rl measured 200 updates from nothing at 215 s with
  eight threads, where they took 820 to 870 s when this was first tried, and torch 107 s. An old `reach_ppo` with
  no `--threads` is refused before anything moves, unless `THREADS=0`.
- A round's own training timed, 2026-12-16: round 5 replayed with its 400 updates on the family, both seeds at once,
  took 498 s with `THREADS=4`, 730 s with none and 526 s with 6, about 8 s of each being the round's other steps;
  it was 28 minutes when first tried. Another program held four of the machine's twelve cores throughout, so these
  are a shared machine's times. The three wrote the same two policies and the same log. Trained with four threads on
  the family the first trial used (Python's), both seeds' `policy.f64` are byte for byte the ones kept from that
  trial. On the family `reach_ppo family` draws, the seeds ended 1.99 and 3.45 mm in the simulator: the second
  ended worse than the 1.65 mm it started from, which is why two are trained.
- On the arm: round 9, below.

## Round 9, 2026-12-16: the first round with the trainer in cancho

The owner at the power. `train/round.sh` as it is on main, from round 5's policy and model (the policy round 4
trained, converted once with cancho-rl's `scripts/c2_convert.py`; its weights file is byte for byte the `A5.TXT`
round 5 ran), 48 new targets (seeds 90000 to 90700), kept in a folder of its own beside the basket's rounds. No
Python ran, and no torch: the trainer was cancho-rl's `reach_ppo` with four threads a seed.

| round | policy before | within 1 cm | the simulator apart | candidate model | kept | new policy | within 1 cm | kept |
|---|---|---|---|---|---|---|---|---|
| 9 | 1.8 mm | 48 / 48 | 0.9 mm | 1.4 mm | no | 2.0 mm | 48 / 48 | no |

- Sixteen runs of six targets, 924 cycles each, none refused.
- The fit on 35 episode files (stage 0's two and rounds 1 to 5's) passed stage 0 and was further from the arm than
  the model in use (paired +0.5 mm, t +6.6): not kept.
- The two seeds ended 1.88 and 1.28 mm from the targets in the simulator, where the policy they start from ends
  about 1.6 mm. The second went to the arm and ended 2.0 mm against 1.8 mm (paired +0.3 mm, t +1.9): not kept. Round 5
  with torch read the same way, 2.1 mm against 1.9 mm. So at this distance, near the arm's floor, a seed that is
  closer in the simulator is not closer on the arm, with either trainer.

**Two rounds stopped before it, and why.** The same script, first from round 6's policy and then from round 5's,
stopped in its first run at cycles 49 and 45: `ik.jump` on the wrist, three requests in a row. `TRAIN/IN/BOX.TXT`
on the card was still round 6's box, in which the wrist may be asked −95 to 100 degrees. The policy leans on the box
of rounds 1 to 5, where the wrist's request stays at −74: with the wide one it asked on to −5, 70 degrees ahead of
the wrist, and the safety core refused it. The simulator keeps a request in the narrow box for these targets and
showed nothing. An episode that ends refused leaves the arm where it stopped with its torque on; both times it was
walked back to rest with `arm step`, at the owner's word.

**What changed in the script after it.** A round puts its own box on the card when the card holds another (`BOX`,
by default the simulator's for these targets) and refuses an episode that ran in another box. After each stretch
of runs it brings the arm to rest with `arm step` and turns its torque off (`arm rest`), only from within 15
degrees of rest; otherwise it says that a person brings it there. Before, the last run left the arm a few degrees
from rest with its torque on. `tests/round_home.sh` tries both with a console that is a script (18 checks; 13
faults planted in the script, each failing one). The walk to rest has not run on the arm from the script: the same
lines typed by hand did it three times that day. A round over the basket is `ZONE=basket` (below).

## The basket again, 2026-12-17: a policy trained in cancho beside torch's

The owner at the power; the Pi 4 on the card's kernel, 0.0.118. Not a round: no fit, nothing kept or dropped. Two
policies ran round 6's 48 basket targets (`T61.TXT` to `T68.TXT`, six each) on the arm, to see whether a policy
trained with no torch reaches over the basket as round 6's does.

- **torch's:** round 6's policy, `B6.TXT`, as it ran on 2026-12-11.
- **cancho's:** round 6's training repeated with cancho-rl's `reach_ppo` (from the policy before round 6, `--held
  --half`, 400 updates, round 6's family and model), seed 7: of twelve seeds the one that ended closest over the
  basket in the simulator, 0.93 mm. Its weights file is `C6.TXT`, written by `reach_ppo weights`.

| policy, on the arm over the basket | mean final distance | the worst | within 1 cm | refused cycles | the simulator apart |
|---|---|---|---|---|---|
| torch's, round 6's | 1.7 mm | 3.4 mm | 48 / 48 | 0 of 7,776 | 1.1 mm |
| cancho's, seed 7 | **1.2 mm** | 2.2 mm | 48 / 48 | 0 of 7,776 | 1.1 mm |

- Sixteen runs, 972 cycles each, in round 6's box. The two policies took turns at who ran a target file first;
  the first to run ended 0.16 mm further than the second (t +1.2), so the order is not what tells them apart.
- Paired by target, cancho's less torch's: −0.49 mm (sd 0.84, t −4.1). The simulator said 1.56 against 1.83 mm for
  the same runs.
- **What it shows, and what not.** A policy trained by the trainer in cancho reaches over the basket on the real
  arm, and this one closer than round 6's. It is two policies, one picked from twelve seeds by the simulator and
  one from two: it does not say that trainer is the better one. In the simulator, over 24 seeds each, the two are
  not told apart (cancho-rl's design, sections 61 and 62).
- torch's policy ended 1.9 mm on these files on 2026-12-11, with 3 cycles refused; 1.7 mm and none today. The same
  policy and targets six days apart differ by 0.2 mm: that much between two rounds is no difference.

**How it was run.** By hand: `train/round.sh` drew stage 0's targets and started from rest that day (it runs a
basket round since, below). Round 6's box was put on the card, and the general one put back and read back after. The
arm was walked from rest to ready with `arm step`, one joint at a time by round 6's way in: the pan, the shoulder,
the elbow to 42, the wrist to 97 in steps of 60 degrees (a step of 180 is refused, `ik.jump`), the elbow to 29. Home
was the same walk backwards, then `arm rest`. Nothing was refused either way. Under its load the elbow stops about 2
degrees short of 42, and `arm step` then answers "not there" after 2 s without refusing: the next joint was moved
from there.

## A round over the basket from the script (2026-12-17)

`ZONE=basket train/round.sh <round>` is what was done by hand above. Its first round on the arm is round 10, below.

- **Targets:** the basket's, from cancho-rl's `reach_ppo targets --basket`. With round 6's seeds and model the eight
  files it writes are byte for byte round 6's `T61.TXT` to `T68.TXT`.
- **Box:** round 6's, put on the card when the card holds another, as any round's.
- **The walk:** before each stretch of runs the arm is stepped from rest to ready by `arm step`, a joint at a time by
  the way in walked on 2026-12-17, and back the same way after; then the rest and torque off of every round. It
  begins only within 15 degrees of rest (or of ready, for the way back). A refusal stops it, as do four lines with
  no answer and eighty lines on one pose. A joint that holds short under its load, which the kernel reports as "not
  there", is passed only when the arm is read within 4 degrees of the pose. Where it stops the arm holds with its
  torque on, the log says so, and a person brings it to rest.
- **Training:** half the targets over the basket (`--half`), as round 6's. The seed that goes to the arm is the one
  closer over the basket (`reach_ppo eval --basket`), not on the trainer's own half-and-half score.
- **A run's end is waited for:** a basket run is 972 cycles where one from rest is 924, so the file is read again
  until it has its last line, for a minute more at most.
- **The names are free, and the file is the run's** (added after the first try on the arm, below): before anything
  moves, the round reads the card's `TRAIN/EP` and stops when it holds any of the round's sixteen names. A file
  brought back is taken only when its first line names the round's weights and targets files with their SHA-256.

**Tried without the arm.** `tests/round_home.sh` runs the walk against an arm that is a script (it moves 20 degrees
a line, refuses a joint asked more than 90 degrees at once, can hold short, can stay silent): 56 checks with the
box's, the rest's and the two on an episode's file, and each of 22 faults planted in the script fails at least one. The episodes of 2026-12-17,
replayed through the script as a round (`REPLAY`), give that day's numbers: 1.7 mm, then the seed closer over the
basket, 1.2 mm, paired -0.5 mm (t -4.1), kept; its weights file is byte for byte the `C6.TXT` that ran.

Keep basket rounds in a `ROUNDS` of their own: a round starts from the policy of the one before it.

## Round 10, 2026-12-17: the script's first round over the basket on the arm

The round began from the policy trained in cancho that measured 1.2 mm that afternoon (seed 7), with round 6's
model, in a `ROUNDS` of its own. A person was at the arm's power throughout.

| | on the arm | within 1 cm |
|---|---|---|
| the policy the round began from | **1.3 mm** | 48 / 48 |
| the same, trained 400 more updates | 2.2 mm | 48 / 48 |

- **Nothing was kept.** The new policy ended 0.9 mm further on the same 48 targets (paired, t +6.3). The model
  fitted on the round's episodes was 2.3 mm from the arm where the one it would replace was 1.1 (paired +1.3,
  t +11.4).
- **The simulator did not see the difference.** Over the basket the seed that went to the arm scored 1.1 mm in the
  simulator and the other 1.5; on the arm it gave 2.2. The policy it began from was the closest of 24 seeds, and
  two seeds of 400 updates are a thin try against that. [derived] What the simulator misses here is not known.
- **The arm.** 16 runs of 972 cycles, none refused. The walk from rest to ready and back was done twice by the
  script; at 16 steps the kernel answered "not there" and the arm was read within 4 degrees of the pose, the elbow
  holding short under its load, and the walk went on. The arm ended at rest with its torque off.
- **The targets are another draw than that afternoon's:** the seeds follow the round's number, so 1.3 mm here and
  1.2 mm there are the same policy on different points.

**The first try was refused, and the script did not see it.** The round was first asked as round 7. The card held
a `P71.EP` from a try on 2026-12-16, so `REACH.ELF` answered "refused, and nothing asked of the arm: TRAIN/EP has
a file of that name". The script did not read the console's answer: it brought the old file back, held it to the
card's hash, which it matched, and reported that file's last line, "refused-three-in-a-row", as this run's. The arm
had been walked to ready and stood there with its torque on; it was walked back to rest by hand, and the round was
run again as round 10, whose names the card did not hold. The two checks above are what this changed. Held to
the files of that day, the old `P71.EP` is refused (its targets file is another's), round 10's sixteen pass, and
a round-10 file read under the other policy's name is refused.
