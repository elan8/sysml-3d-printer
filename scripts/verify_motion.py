#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Elan8
# SPDX-License-Identifier: MIT
"""Verify the motion axis and the CoreXY toolpaths with Run42, with the controller's firmware in the loop.

Each run selects one scenario of `model/70_verification` (AxisVerification or CoreXYVerification). The scenario names
the firmware image, the board and the wiring; Run42 runs the Cortex-M firmware on LabWired and the plant natively, and
checks the case's assertions at every observation. The verdicts and traces go to `build/axis/` and `build/corexy/`,
where `scripts/write_verification_report.py` and `scripts/report_corexy.py` read them.

A failing verdict is a result, not an error: without an input shaper the axis is expected to fail. The script checks
every verdict against the expected one below and exits with 1 if any differs, or if a run did not reach a verdict.

    python3 scripts/verify_motion.py                 # all 13 runs
    python3 scripts/verify_motion.py closed-shaped   # one run
    python3 scripts/verify_motion.py --build         # rebuild the firmware first (needs thumbv7em-none-eabihf)

Needs a Run42 production licence (`run42 login` or ELAN8_TOKEN). It uses the Run42 release pinned in
config/run42.json, or the run42 executable RUN42 names.
"""
from __future__ import annotations

import argparse
import json
import subprocess
import sys
from dataclasses import dataclass
from pathlib import Path

from _run42 import run42_executable
from _spec42 import REPO_ROOT, domain_library_path


@dataclass(frozen=True)
class Run:
    scenario: str   # qualified name of the scenario
    case: str       # qualified name of the verification case
    expected: str   # the verdict the model is expected to give
    signals: tuple[str, ...] = ()

    @property
    def directory(self) -> str:
        return "axis" if self.scenario.startswith("AxisVerification") else "corexy"


AXIS = ("carriage.s", "monitor.reference")
XY = ("carriageX.s", "carriageY.s", "monitorX.reference", "monitorY.reference", "motorA.rotorSpeed", "motorA.currentA", "motorA.currentB",
      "motorB.rotorSpeed", "motorB.currentA", "motorB.currentB")
STEPPER, SERVO = "AxisVerification::stepperMoveTest", "AxisVerification::servoMoveTest"
TOOLPATH = "CoreXYVerification::trackToolpath"

RUNS = {
    # Without a shaper the axis rings or does not track; with one tuned to the axis every drive passes. A shaper tuned
    # 11 percent off, to the belt alone, still damps the ringing but just misses the tracking limit.
    "open-trapezoid": Run("AxisVerification::openTrapezoid", STEPPER, "fail", AXIS),
    "open-shaped": Run("AxisVerification::openShaped", STEPPER, "pass", AXIS),
    "open-mistuned": Run("AxisVerification::openMistuned", STEPPER, "fail", AXIS),
    "closed-trapezoid": Run("AxisVerification::closedTrapezoid", STEPPER, "fail", AXIS),
    "closed-shaped": Run("AxisVerification::closedShaped", STEPPER, "pass", AXIS),
    "servo-trapezoid": Run("AxisVerification::servoTrapezoid", SERVO, "fail", AXIS),
    "servo-shaped": Run("AxisVerification::servoShaped", SERVO, "pass", AXIS),
    # Every shaped toolpath passes; the corner without a shaper overshoots.
    "diagonal": Run("CoreXYVerification::diagonal", TOOLPATH, "pass", XY),
    "x": Run("CoreXYVerification::alongX", TOOLPATH, "pass", XY),
    "y": Run("CoreXYVerification::alongY", TOOLPATH, "pass", XY),
    "opposite": Run("CoreXYVerification::oppositeDiagonal", TOOLPATH, "pass", XY),
    "corner-shaped": Run("CoreXYVerification::cornerShaped", TOOLPATH, "pass", XY),
    "corner-unshaped": Run("CoreXYVerification::cornerUnshaped", TOOLPATH, "fail", XY),
}


def verdicts_path(name: str) -> Path:
    run = RUNS[name]
    return REPO_ROOT / "build" / run.directory / name / "verdicts.json"


def verify(run42: str, name: str) -> str | None:
    """Run one scenario; return a problem, or None when the verdict is the expected one."""
    run = RUNS[name]
    out = verdicts_path(name)
    out.parent.mkdir(parents=True, exist_ok=True)
    # A failed start must never leave an earlier verdict to report.
    out.unlink(missing_ok=True)
    command = [run42, "verify", str(REPO_ROOT / "model"), str(domain_library_path() / "model"),
               "--scenario", run.scenario, "--case", run.case,
               "--out", str(out), "--trace-dir", str(out.parent / "trace")]
    for signal in run.signals:
        command += ["--trace-signal", signal]
    completed = subprocess.run(command, cwd=REPO_ROOT, capture_output=True, text=True, encoding="utf-8")
    if not out.is_file():
        return f"{name}: no verdict ({completed.stderr.strip()[-400:]})"
    records = json.loads(out.read_text(encoding="utf-8"))
    if len(records) != 1:
        return f"{name}: {len(records)} verdict records, expected 1"
    verdict = records[0]["verdict"]
    print(f"{name}: {verdict}", flush=True)
    if verdict != run.expected:
        return f"{name}: verdict {verdict!r}, expected {run.expected!r}: {records[0].get('detail') or ''}"
    return None


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("runs", nargs="*", help=f"runs to do, of {', '.join(RUNS)} (default: all)")
    parser.add_argument("--build", action="store_true", help="rebuild the firmware images first")
    args = parser.parse_args()
    unknown = [name for name in args.runs if name not in RUNS]
    if unknown:
        parser.error(f"unknown run(s): {', '.join(unknown)}")
    if args.build:
        subprocess.run(["bash", str(REPO_ROOT / "firmware" / "motion-controller" / "build.sh")], check=True)
    run42 = run42_executable()
    # One at a time: each run starts a Modelica compile and a LabWired host.
    problems = [problem for name in (args.runs or RUNS) if (problem := verify(run42, name))]
    for problem in problems:
        print("PROBLEM", problem, file=sys.stderr)
    print("all verdicts as expected" if not problems else f"{len(problems)} problem(s)")
    return 1 if problems else 0


if __name__ == "__main__":
    raise SystemExit(main())
