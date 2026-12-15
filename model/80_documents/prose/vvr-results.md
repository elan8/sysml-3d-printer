The axis was verified with Run42 0.3.0 for seven controllers: an open-loop stepper, a closed-loop stepper and a brushless servo, each without an input shaper and with one tuned to its own axis, and the open-loop stepper also with a shaper tuned to the belt alone. Each controller is the motion controller's Cortex-M firmware, built for an STM32F407 and run on LabWired's emulation of it, in the loop with the Modelica plant of the axis. The firmware reads its encoder through the ADC, as a real board would. The move is 20 mm at 300 mm/s and 10,000 mm/s^2. Each controller is a scenario of `AxisVerification`, and the cases are `stepperMoveTest` and `servoMoveTest`. This section is written by `scripts/write_verification_report.py` from the runs of `scripts/verify_motion.py`.

The case asserts at every observation of the 0.3 s run, every 50 us: the carriage stays within 0.1 mm of the toolpath the test bench computes (SYS-008); after the motion it stays within 0.05 mm of the 20 mm target (SYS-006); and from 50 ms after it, within 20 um (SYS-007). The verdict is Run42's; the table measures the same trace to show by how much.

| Controller | Residual vibration | Settling | Tracking error | Final error | Verdict |
| --- | --- | --- | --- | --- | --- |
| Open-loop stepper, trapezoid | 47.6 um | never within 20 um | 162 um | -44 um | **fail**: tracking (SYS-008), settling (SYS-007) |
| Open-loop stepper, shaper 62.08 Hz (the axis) | 6.4 um | 0 ms | 93 um | -6 um | passes |
| Open-loop stepper, shaper 69.02 Hz (the belt alone) | 10.1 um | 0 ms | 103 um | -8 um | **fail**: tracking (SYS-008) |
| Closed-loop stepper, trapezoid | 39.9 um | 40 ms | 131 um | 2 um | **fail**: tracking (SYS-008) |
| Closed-loop stepper, shaper 63.5 Hz | 1.0 um | 0 ms | 86 um | -0 um | passes |
| Servo, trapezoid | 37.0 um | 97 ms | 144 um | -6 um | **fail**: tracking (SYS-008), settling (SYS-007) |
| Servo, shaper 61.5 Hz | 2.8 um | 0 ms | 84 um | 0 um | passes |

**Reading the results.** Without a shaper no drive meets the tracking limit, and only the closed-loop stepper settles in time, because the derivative term of its position loop damps the 63 Hz mode; the open-loop stepper has no damping to speak of and never settles. With a shaper tuned to the axis every drive passes, with 1 to 6 um of residual vibration, which is what the microstep quantisation (12.5 um steps at 20 kHz) leaves. A shaper tuned 11 percent off, to the belt alone, still damps the ringing to 10 um, but the carriage then trails the toolpath by just over 0.1 mm: the shaper has to be calibrated on the built axis. Each output of the firmware reaches the motor one to two control periods after the sample it was computed from, as in an interrupt-driven controller, which costs 10 to 15 um of tracking.

**Cross-check.** An independent integration of the whole axis in Python (`scripts/axis_design.py`, a fixed-step Runge-Kutta where the gains were chosen, with an exact encoder) gives the same verdicts. The firmware's encoder resolves 0.6 um and the firmware computes in single precision, so the numbers differ from it by up to a few micrometres.

**The belt limits the acceleration.** The same design script sweeps the acceleration of a shaped move (tracking error against the commanded position):

| Acceleration | Open-loop stepper | Closed-loop stepper | Servo | Belt stretch m a / k |
| --- | --- | --- | --- | --- |
| 10 m/s^2 | 80 um | 72 um | 73 um | 53 um |
| 20 m/s^2 | 146 um | 143 um | 144 um | 106 um |
| 40 m/s^2 | 278 um | 253 um | 281 um | 213 um |

No drive loses the move, even at 120 m/s^2. The tracking error is the stretch of the belt, m a / k, times about 1.4, the same for every drive, so the 0.1 mm limit of SYS-008 is reached at about 14 m/s^2: 40 percent above the 10 m/s^2 of SYS-003. The stiffness of the belt path is the number that decides how fast this printer can go.

Plots of the carriage position over the run, as recorded by Run42, follow for three of the controllers.
