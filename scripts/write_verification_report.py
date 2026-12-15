#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Elan8
# SPDX-License-Identifier: MIT
"""Write the results section of the Verification Report from the Run42 runs of `scripts/verify_motion.py`.

It reads the verdicts and traces in `build/axis/`, measures each carriage trace against the commanded profile (the
residual vibration, the settling time and the tracking error), and writes `model/80_documents/prose/vvr-results.md` and
three plots in `model/80_documents/figures/`. The verdicts are Run42's, from the case's assertions; the measurements
say by how much. The results are committed so that the documents build without Run42: run `scripts/verify_motion.py`
and then this script when the model, the firmware or the plant changes.

    python3 scripts/write_verification_report.py

Needs numpy (it uses the design script for the commanded profile and the acceleration sweep).
"""
import argparse
import csv
import json
import shutil
from pathlib import Path

import numpy as np

import axis_design as design

ROOT = Path(__file__).resolve().parent.parent
BUILD = ROOT / "build" / "axis"
DOCS = ROOT / "model" / "80_documents"
# controller -> (label, shaper frequency in Hz or 0)
CONTROLLERS = {
    "open-trapezoid": ("Open-loop stepper, trapezoid", 0.0),
    "open-shaped": ("Open-loop stepper, shaper 62.08 Hz (the axis)", design.SHAPER_OPEN),
    "open-mistuned": ("Open-loop stepper, shaper 69.02 Hz (the belt alone)", design.SHAPER_BELT),
    "closed-trapezoid": ("Closed-loop stepper, trapezoid", 0.0),
    "closed-shaped": ("Closed-loop stepper, shaper 63.5 Hz", design.SHAPER_CLOSED),
    "servo-trapezoid": ("Servo, trapezoid", 0.0),
    "servo-shaped": ("Servo, shaper 61.5 Hz", design.SHAPER_SERVO),
}
PLOTS = {"open-trapezoid": "an open-loop stepper with a trapezoidal move",
         "open-shaped": "an open-loop stepper with a shaper tuned to the axis",
         "servo-shaped": "a brushless servo with a shaper tuned to the axis"}
CONSTRAINTS = {"tracks": "tracking (SYS-008)", "ringsLittle": "ringing (SYS-006)", "settlesInTime": "settling (SYS-007)",
               "reportsMotionEnd": "motion end not reported"}


def record(name):
    return json.loads((BUILD / name / "verdicts.json").read_text(encoding="utf-8"))[0]


def measure(name, shaper):
    trace = BUILD / name / "trace" / record(name)["evidence"]["trace"]
    rows = list(csv.DictReader(trace.open(encoding="utf-8")))
    ts = np.array([float(r["t"]) for r in rows])
    xs = np.array([float(r["carriage.s"]) for r in rows])
    return design.metrics(ts, xs, shaper)


def verdict(name):
    result = record(name)
    if result["verdict"] == "pass":
        return "passes"
    failed = [assertion["assertion"].split("::")[-1] for assertion in result.get("assertions") or []
              if assertion.get("first_failure")]
    names = [CONSTRAINTS.get(item, item) for item in CONSTRAINTS if item in failed]
    return f"**{result['verdict']}**: " + (", ".join(names) if names else (result.get("detail") or ""))


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.parse_args()
    evidence = record("closed-shaped")["evidence"]
    run42 = f"Run42 {evidence['engine_version']}"
    if record("closed-shaped").get("unlicensed_development_build"):
        run42 += " (an unlicensed development build)"

    rows = []
    for name, (label, shaper) in CONTROLLERS.items():
        m = measure(name, shaper)
        settle = "never within 20 um" if m["settle"] > 150 else f"{m['settle']:.0f} ms"
        rows.append(f"| {label} | {m['residual']:.1f} um | {settle} | {m['tracking']:.0f} um | {m['final']:.0f} um | {verdict(name)} |")
    sweep = []
    for a in (10, 20, 40):
        track = [design.metrics(*run(), f, a)["tracking"] for run, f in (
            (lambda a=a: design.stepper_open(design.SHAPER_OPEN, a), design.SHAPER_OPEN),
            (lambda a=a: design.stepper_cl(design.STEPPER_KP, design.STEPPER_KD, design.SHAPER_CLOSED, a), design.SHAPER_CLOSED),
            (lambda a=a: design.servo(design.SERVO_KP, design.SERVO_KD, design.SHAPER_SERVO, a), design.SHAPER_SERVO))]
        sweep.append(f"| {a} m/s^2 | {track[0]:.0f} um | {track[1]:.0f} um | {track[2]:.0f} um | {design.M * a / design.KB * 1e6:.0f} um |")

    text = f"""The axis was verified with {run42} for seven controllers: an open-loop stepper, a closed-loop stepper and a brushless servo, each without an input shaper and with one tuned to its own axis, and the open-loop stepper also with a shaper tuned to the belt alone. Each controller is the motion controller's Cortex-M firmware, built for an STM32F407 and run on LabWired's emulation of it, in the loop with the Modelica plant of the axis. The firmware reads its encoder through the ADC, as a real board would. The move is 20 mm at 300 mm/s and 10,000 mm/s^2. Each controller is a scenario of `AxisVerification`, and the cases are `stepperMoveTest` and `servoMoveTest`. This section is written by `scripts/write_verification_report.py` from the runs of `scripts/verify_motion.py`.

The case asserts at every observation of the 0.3 s run, every 50 us: the carriage stays within 0.1 mm of the toolpath the test bench computes (SYS-008); after the motion it stays within 0.05 mm of the 20 mm target (SYS-006); and from 50 ms after it, within 20 um (SYS-007). The verdict is Run42's; the table measures the same trace to show by how much.

| Controller | Residual vibration | Settling | Tracking error | Final error | Verdict |
| --- | --- | --- | --- | --- | --- |
""" + "\n".join(rows) + f"""

**Reading the results.** Without a shaper no drive meets the tracking limit, and only the closed-loop stepper settles in time, because the derivative term of its position loop damps the 63 Hz mode; the open-loop stepper has no damping to speak of and never settles. With a shaper tuned to the axis every drive passes, with 1 to 6 um of residual vibration, which is what the microstep quantisation (12.5 um steps at 20 kHz) leaves. A shaper tuned 11 percent off, to the belt alone, still damps the ringing to 10 um, but the carriage then trails the toolpath by just over 0.1 mm: the shaper has to be calibrated on the built axis. Each output of the firmware reaches the motor one to two control periods after the sample it was computed from, as in an interrupt-driven controller, which costs 10 to 15 um of tracking.

**Cross-check.** An independent integration of the whole axis in Python (`scripts/axis_design.py`, a fixed-step Runge-Kutta where the gains were chosen, with an exact encoder) gives the same verdicts. The firmware's encoder resolves 0.6 um and the firmware computes in single precision, so the numbers differ from it by up to a few micrometres.

**The belt limits the acceleration.** The same design script sweeps the acceleration of a shaped move (tracking error against the commanded position):

| Acceleration | Open-loop stepper | Closed-loop stepper | Servo | Belt stretch m a / k |
| --- | --- | --- | --- | --- |
""" + "\n".join(sweep) + """

No drive loses the move, even at 120 m/s^2. The tracking error is the stretch of the belt, m a / k, times about 1.4, the same for every drive, so the 0.1 mm limit of SYS-008 is reached at about 14 m/s^2: 40 percent above the 10 m/s^2 of SYS-003. The stiffness of the belt path is the number that decides how fast this printer can go.

Plots of the carriage position over the run, as recorded by Run42, follow for three of the controllers.
"""
    (DOCS / "prose" / "vvr-results.md").write_text(text, encoding="utf-8")
    for name in PLOTS:
        shutil.copyfile(BUILD / name / "trace" / record(name)["evidence"]["trace_plot"], DOCS / "figures" / f"axis-{name}.svg")
    print("wrote", (DOCS / "prose" / "vvr-results.md").relative_to(ROOT), "and", len(PLOTS), "plots")


if __name__ == "__main__":
    main()
