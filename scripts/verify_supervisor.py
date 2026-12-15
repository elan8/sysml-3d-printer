"""Execute the authored print-supervisor cases with Run42 (the release pinned in config/run42.json, or RUN42)."""
# SPDX-FileCopyrightText: 2026 Elan8
# SPDX-License-Identifier: MIT
import json
import subprocess

from _run42 import run42_executable
from _spec42 import REPO_ROOT, domain_library_path


# The supervisor's cases: the job lifecycle against its requirements, without a plant.
CASES = ("completesPrint", "heaterFaultDuringPrint", "waitsForTemperature", "waitsForHoming", "waitsForMotionHold",
         "temperatureLossBlocksResume", "resumesAfterTemperatureReturns", "cancelWaitsForMotionStop",
         "completedToolpathWaitsForCooldown", "reportsCancellationAfterStopAndCooldown", "newFaultInvalidatesRecovery",
         "resetRequiresOperatorAction", "acceptsNewPrintAfterConfirmedReset")


def main() -> int:
    run42 = run42_executable()
    library = domain_library_path() / "model"
    out = REPO_ROOT / "build" / "supervisor"
    out.mkdir(parents=True, exist_ok=True)
    verdicts = out / "verdicts.json"
    verdicts.unlink(missing_ok=True)
    records, status = [], 0
    for case in CASES:
        # One case per run; their records are collected into one file.
        single = out / f"{case}.json"
        single.unlink(missing_ok=True)
        result = subprocess.run([run42, "verify", "model", str(library), "--case", f"SupervisorVerification::{case}",
                                 "--out", str(single)], cwd=REPO_ROOT)
        status = status or result.returncode
        if not single.is_file():
            return result.returncode or 1
        records += json.loads(single.read_text(encoding="utf-8"))
        single.unlink()
    verdicts.write_text(json.dumps(records, indent=2) + "\n", encoding="utf-8")
    return status


if __name__ == "__main__":
    raise SystemExit(main())
