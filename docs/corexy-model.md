<!--
SPDX-FileCopyrightText: 2026 Elan8
SPDX-License-Identifier: MIT
-->

# CoreXY motion model

The lead printer's XY stage has two fixed [stepper drives and elastic belts](../model/70_verification/CoreXYPlant.sysml).
The [transmission](../model/70_verification/CoreXYTransmission.mo) maps Cartesian displacement to belt displacement as
`a = x + y`, `b = x - y`. Equal belt motion drives X, while opposite belt motion drives Y. The corresponding carriage
forces are the sum and difference of the belt forces, which preserves mechanical power.
[CoreXY principle of operation](https://corexy.com/theory.html)

Each axis uses the existing 0.67 kg worst-axis moving-mass estimate. Two equal 63 kN/m belt paths give the existing
126 kN/m Cartesian stiffness with the pulleys held, since both belts extend by the displacement in a pure-axis move.
The model includes individual rotor inertia, phase currents and belt stretch. Axis-specific gantry mass,
position-dependent belt stiffness, friction and racking remain uncharacterized. The bed is fixed in Z.

## Verification with Run42

The motion controller's firmware (`firmware/motion-controller`, built for an STM32F407 and run on LabWired) drives both
motors with the closed-loop stepper drive and the 63.5 Hz shaper of the equivalent-axis case. It reads only the two
motor-side encoders, through the ADC. On the diagonal, the 20 mm move at 300 mm/s and 10 m/s² ends at X = 16 mm and
Y = 12 mm, and the motors receive unequal belt commands of 28 mm and 4 mm.

The case is [`CoreXYVerification::trackToolpath`](../model/70_verification/CoreXYVerification.sysml), with one scenario
per toolpath. The test bench, not the firmware, gives the toolpath: a monitor on each carriage
([`AxisBench.mo`](../model/70_verification/AxisBench.mo)) computes the toolpath, shaped where the scenario says so: in
closed form for the straight moves, and by integrating the path's speed through the rounded corner. At every observation, every 50 µs, Run42 checks the planar distance between the toolhead and the toolpath
against SYS-008 (100 µm throughout), SYS-006 (50 µm after the motion) and SYS-007 (20 µm from 50 ms after it).

From the repository root, with a Run42 licence (`run42 login` or `ELAN8_TOKEN`):

```sh
python3 scripts/verify_motion.py diagonal x y opposite corner-shaped corner-unshaped
python3 scripts/report_corexy.py
```

The first script uses the Run42 release `config/run42.json` pins and writes each verdict and its traces to
`build/corexy/`. The unshaped corner is expected to fail; the script checks every verdict against the expected one. The
second, which needs NumPy and Matplotlib, recomputes the metrics from each hashed trace, refuses to write a report when
they disagree with Run42's verdict, and generates the [design study and charts](corexy-study/README.md).

The Modelica reference check in `tests/modelica/run.sh` holds the pulleys at unequal fixed positions. Starting both
masses at rest, it compares the X and Y trajectories with the closed-form spring response about the transformed
equilibrium.
