"""Run the nominal and weak-heater hotend cases with Run42 (the release pinned in config/run42.json, or RUN42)."""
# SPDX-FileCopyrightText: 2026 Elan8
# SPDX-License-Identifier: MIT
import json
import subprocess

from _run42 import run42_executable
from _spec42 import REPO_ROOT, domain_library_path

OUT = REPO_ROOT / "build" / "hotend"
CASES = {
    "nominal": ("NominalWarmup", "NominalHotendVerification::warmupKeepsHeatPermission"),
    "weak-heater": ("WeakHeaterWarmup", "WeakHeaterVerification::weakHeaterRevokesPermission"),
}
PHASES = ("idle", "preparing", "printing", "pausing", "paused", "cooling", "complete", "cancelled", "fault")
SIGNALS = ("hotend.temperature", "controller.commandedPower", "hotend.deliveredPower", "hotend.faultActive",
           "controller.reachedTarget")


def driver(root, case):
    state = "PrinterSoftware::JobSupervisor::job"
    return {
        "schema_version": 1,
        "root": f"HotendThermalPlant::{root}",
        "state": state,
        "case": case,
        "bindings": [
            {"attribute": f"{state}::heatPermitted", "input": "heatPermit", "enum_values": {}},
            {"attribute": f"{state}::phase", "input": "supervisorPhase",
             "enum_values": {f"PrinterInterfaces::JobPhase::{phase}": code for code, phase in enumerate(PHASES)}},
        ],
        "plant_observations": [{"attribute": f"{state}::warmupAlarm", "variable": "controller.warmupAlarm", "unit": None}],
        "initial_inputs": {},
        "rtol": 1e-8,
        "atol": 1e-10,
        # The thermostat and watchdog are sampled with Modelica clocks (`sample`), which Run42 0.3's native solver
        # does not run yet; Rumoca's simulation, deprecated in the 0.3 series, still does.
        "physical_backend": "rumoca",
    }


def main():
    run42 = run42_executable()
    library = domain_library_path() / "model"
    outcomes = []
    for name, (root, case) in CASES.items():
        evidence = OUT / name
        evidence.mkdir(parents=True, exist_ok=True)
        configuration = evidence / "driver.json"
        configuration.write_text(json.dumps(driver(root, case), indent=2) + "\n", encoding="utf-8")
        verdicts = evidence / "verdicts.json"
        verdicts.unlink(missing_ok=True)
        args = [run42, "verify", str(REPO_ROOT / "model"), str(library), "--driver", str(configuration), "--case", case,
                "--out", str(verdicts), "--trace-dir", str(evidence / "trace")]
        for signal in SIGNALS:
            args.extend(("--trace-signal", signal))
        outcomes.append(subprocess.run(args, cwd=REPO_ROOT).returncode)
    return int(any(outcomes))


if __name__ == "__main__":
    raise SystemExit(main())
