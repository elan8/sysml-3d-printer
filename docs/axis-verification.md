<!--
SPDX-FileCopyrightText: 2026 Elan8
SPDX-License-Identifier: MIT
-->

# Verification of one axis by simulation

The motion controller's firmware (`firmware/motion-controller`) runs as it would on the printer's board: Cortex-M4F code
for an STM32F407, executed by Run42 on [LabWired](https://github.com/w1ne/labwired-core)'s emulation of the chip, in the
loop with the axis plant (`docs/axis-model.md`). It plays a 20 mm move at 300 mm/s and 10,000 mm/s^2. Every 50 us a
timer interrupt makes it read its sensors through the ADC, run the controller, and write what it drives: the field
angle and phase current of a stepper, or the stator voltages of a servo.

The test bench, not the firmware, says where the carriage should be. A monitor on the carriage
(`model/70_verification/AxisBench.mo`) computes the toolpath from the move's parameters, shaped where the scenario says
so, and the time the motion ends. The cases are `AxisVerification::stepperMoveTest` and `servoMoveTest`; at every
observation of the 0.3 s run, every 50 us, Run42 checks:

- SYS-008: the carriage is within 0.1 mm of the toolpath, throughout;
- SYS-006: after the motion, it is within 0.05 mm of the 20 mm target;
- SYS-007: from 50 ms after the motion, it is within 20 um of it.

Each controller is a scenario of `AxisVerification`, which names the bench, the firmware image and the board. The
wiring is in the model: the domain library's `@SampledController`, `@ControllerInput` and `@ControllerOutput` say what
the controller reads and drives, and the Run42 library's LabWired mappings say on which pins and symbols.

```bash
python3 scripts/verify_motion.py                # all controllers and the CoreXY toolpaths; verdicts and traces in build/
run42 verify model --scenario AxisVerification::closedShaped --case AxisVerification::stepperMoveTest   # one of them
```

## What the controller sees

The closed-loop stepper and the servo read an encoder on the motor: a magnetic ring with 16 periods per revolution,
2.5 mm of belt each, read as one voltage per period by the 12-bit ADC. That is 65,536 counts per revolution, 0.6 um of
belt per count. The firmware counts the periods to get the position. The servo also reads its d and q currents, at
250 mV/A. The open-loop stepper reads nothing. The firmware computes in single precision, as a Cortex-M4F does in
hardware.

## Seven controllers on three drives

The firmware has three drives, each run without a shaper and with one tuned to its own axis (the open-loop stepper also with
one tuned to the belt alone): an **open-loop stepper** (the field follows the step count at a constant 1.5 A), a
**closed-loop stepper** (a PD position loop on the encoder sets the current, the field a quarter cycle ahead of the
rotor) and a **brushless servo** (the same PD loop gives a torque current, a PI current loop with decoupling sets the
stator voltages, limited to the supply; the library's dq-frame PMSM model). The servo axis is `AxisPlant::ServoAxis`.

| Controller | Residual vibration | Settling | Tracking error | Final error | Verdict |
| --- | --- | --- | --- | --- | --- |
| Open-loop stepper, trapezoid | 47.6 um | never (201 ms) | 162 um | -44 um | **fails** tracking, settling |
| Open-loop stepper, shaper 62.08 Hz | 6.4 um | 0 ms | 93 um | -6 um | passes |
| Open-loop stepper, shaper 69.02 Hz (belt alone) | 10.1 um | 0 ms | 103 um | -8 um | **fails** tracking |
| Closed-loop stepper, trapezoid | 39.9 um | 47 ms | 131 um | 1 um | **fails** tracking |
| Closed-loop stepper, shaper 63.5 Hz | 1.0 um | 0 ms | 86 um | 0 um | passes |
| Servo, trapezoid | 37.0 um | 97 ms | 144 um | -6 um | **fails** tracking, settling |
| Servo, shaper 61.5 Hz | 2.8 um | 0 ms | 84 um | 0 um | passes |

The verdicts are Run42's, from the assertions; the measurements are of the same traces, against the bench's toolpath.

- **Without a shaper no drive meets the tracking limit**, and only the closed-loop stepper settles in time: its position
  loop has a derivative term, which damps the 63 Hz mode. The open-loop stepper has no damping to speak of and never settles.
- **With a shaper tuned to the axis every drive passes**, with 1 to 6 um of residual vibration, which is what the
  microstep quantisation (12.5 um steps at 20 kHz) leaves.
- **A mistuned shaper still damps the ringing, but costs tracking margin.** Tuned 11 percent off, to the belt alone, it
  leaves 10 um of vibration but the carriage trails the toolpath by 103 um, just over the limit. The shaper needs
  calibrating on the built axis.
- **The sampled loop costs about 13 um of tracking.** Each output reaches the motor one to two control periods after the
  sample it was computed from, as in a real interrupt-driven controller that writes its outputs on the next tick. That
  delay alone is about 15 um of travel at 300 mm/s, and it is why every drive tracks 10 to 15 um worse here than in an
  idealised controller that acts at the instant it samples (`scripts/axis_design.py`, and this repository's earlier
  WebAssembly runs).
- **The closed-loop axes resonate where the stepper's holding stiffness used to be.** The position loop gives a stiffness
  of about 5.6e5 N/m at the belt for the closed-loop stepper and 5.0e5 for the servo, so the first mode is 63.5 and 61.5 Hz,
  close to the open-loop stepper's 62.08 Hz. A softer loop would lower it (a stiffness of 1e5 gives 44 Hz, under the 50 Hz
  required): the gains are chosen to keep it up.

## Solver settings

The scenarios simulate with a relative tolerance of 1e-6 and an absolute tolerance of 10 nm. With the closed-loop stepper
and its shaper, the carriage trajectory differs at every sample by at most 1.4 um from a reference run with Rumoca's
simulator at 1e-8 and 0.1 nm, and Run42's native solver at those tight settings agrees with that reference to 1.0 um.
Both are far below the 20 um the checks resolve. The native solver of Run42 0.3 does not finish the open-loop stepper
cases at the tight settings: it gives up mid-move (too many failed error tests), while Rumoca's finishes them. The
looser settings run every case on the native solver.

## The belt limits the acceleration, not the drive

`scripts/axis_design.py` also sweeps the acceleration of a shaped 20 mm move at 300 mm/s:

| Acceleration | Open-loop stepper | Closed-loop stepper | Servo | Belt stretch m a / k |
| --- | --- | --- | --- | --- |
| 10 m/s^2 | 80 um | 72 um | 73 um | 53 um |
| 20 m/s^2 | 146 um | 143 um | 144 um | 106 um |
| 40 m/s^2 | 278 um | 253 um | 281 um | 213 um |

(tracking error against the commanded position.) **No drive loses the move**, even at 120 m/s^2, so the motors' force is not
the limit. The tracking error is the stretch of the belt, m a / k, times about 1.4, and it is the same for every drive. The
0.1 mm limit of SYS-008 is reached at about 14 m/s^2: only 40 percent above the 10 m/s^2 of SYS-003. The trade study estimated that
the motors allow 59 to 104 m/s^2 and the ringing limit 78 m/s^2; the belt allows 13. The stiffness of the belt path is the
number that decides how fast this printer can go, which makes a measurement of it the most valuable next step.

## What it means for the architecture

The trade study chose a candidate with input shaping (`ADR-001`), and the simulation agrees: without a shaper no drive
meets the tracking limit. It also shows that the resonance estimate was off by 10 percent, and that a shaper tuned to that
estimate damps the ringing but loses the tracking margin. The printer needs its shaper calibrated on the built axis, and
its belt stiffness measured: together they decide how much of the 0.1 mm tracking budget is left.

## Not yet

A measured belt stiffness, a calibrated shaper and the reference print time (SYS-020) are still open. The two axes of a
CoreXY acting together are verified in the [CoreXY toolpath study](corexy-study/README.md).
