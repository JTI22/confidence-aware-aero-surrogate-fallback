# Two-threshold gate and uncertainty alarm test rules (locked before any Simulink run)

Locked on: 15 Dec 2026

Questions:
1. Upgrade 3: does a gate with two thresholds (switch to the lookup at a high level, switch back only at a lower level) switch less often than the single-threshold gate, without making the flight worse?
2. Upgrade 4: does an alarm built from uncertainty added up over time give an earlier warning than the single-point gate?

New mode, Mode 6, two-threshold gate:
- thr = 0.1055, the flight GP threshold used in Mode 3.
- Start with the GP. If the GP is in use and sd > thr, switch to the lookup.
- If the lookup is in use and sd < 0.8 x thr (0.0844), switch back to the GP.
- The 0.8 is a fixed choice made now, not tuned. The state is updated once per fixed solver step.
- The gate output is 1 when the GP is used and 0 when the lookup is used, as in Mode 3.

Alarm (a warning flag only; it does not change the flight):
- Computed after the run from a new log of sd.
- E(t) = integral of max(0, sd - 0.5 x thr) dt, from the start of the run (no leak, no reset).
- The alarm is raised the first time E >= thr x 1 s (0.1055).
- The level 0.5 x thr and the limit thr x 1 s are fixed choices made now, not tuned.

Tests: the same Test A (gust) and Test B (trim runaway) as docs/fault_test_rules.md, with the same settings and fixed-step ode4 solver. Plus one no-fault run of 90 s in Mode 3 (fault settings [0 0 1 0 0 1]) to check for false alarms.

Runs: all seven modes (0 truth, 1 lookup, 2 GP only, 3 GP + gate, 4 range rule, 5 smooth blend, 6 two-threshold gate) in one script run.

Repeat check: Modes 0 to 5 must give the same numbers as docs/blend_test_output.txt (to the same decimals as printed there, including refusal times). If they do not, stop and report it before reading Mode 6 or the alarm.

Limits and scoring: the same as docs/fault_test_rules.md (pitch within +-30 deg, altitude within 10 m of truth, airspeed within 20% of truth).

Also reported:
- Number of switches between GP and lookup in Modes 3, 4 and 6 (each change of the gate output between 0 and 1 counts as one), and the time the GP was refused.
- Alarm: time of first alarm in Tests A and B and in the no-fault run (or "no alarm"); time of the first gate refusal in Mode 3; and, for Mode 3 in Test B, the time the altitude difference from the truth run first exceeds 10 m (or "never").
- Lead time: the time of the first limit failure minus the time of the first alarm.

Honest note: in Test B the single-point gate already refuses the GP whenever the angle is above 15 deg, so little change is expected in the flight scores, as with the range rule. This is stated before the run. No mode was simulated offline for this test. The sd values near 15 deg are not known to me in advance, so I cannot say whether Mode 6 will switch less often than Mode 3. The alarm is expected to stay silent in Test A and in the no-fault run and to fire in Test B, but this is a prediction, not a result.

How results are read:
- Mode 6 helped if it makes fewer switches than Mode 3 and its altitude difference is within 0.2 m of Mode 3 with no new limit failure.
- Mode 6 hurt if its altitude difference is more than 0.2 m worse than Mode 3, or it fails a limit that Mode 3 passes.
- Otherwise Mode 6 is reported as no different.
- The alarm gave an earlier warning if its time is before the first gate refusal in Mode 3. Alarm timing is also compared with the first limit failure (lead time).
- A false alarm in the no-fault run or in Test A is reported plainly.
- Each finding is reported plainly, whatever it is.

The test is run once.