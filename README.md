<!--
SPDX-FileCopyrightText: 2026 Elan8
SPDX-License-Identifier: MIT
-->

# Desktop 3D Printer (SysML v2)

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
[![SysML v2](https://img.shields.io/badge/SysML-v2-0f8fa8.svg)](https://www.omg.org/spec/SysML/)
[![Spec42](https://img.shields.io/badge/validated%20with-Spec42-0f8fa8.svg)](https://github.com/elan8/spec42)

![A CoreXY desktop 3D printer printing a bracket (AI-generated concept illustration)](docs/assets/printer-concept.webp)

*Concept illustration, generated with AI. It is not a photograph of a built printer.*

A worked [SysML v2](https://www.omg.org/spec/SysML/) example of a mechatronic product: a desktop fused-filament 3D
printer for an engineering team that prints functional prototypes. It goes from what the team needs, through measurable
requirements and an architecture trade study, to **simulation of a motion axis with the real controller firmware in the
loop**, and ends in four generated engineering documents.

It is a small system with real trade-offs. Speed, accuracy and stiffness meet at the axis: the toolhead's moving mass on
the belts and the frame is a spring with a resonance, every acceleration shakes it, and the drive, the belt, the frame
and the control firmware together decide how fast the printer can go before the vibration shows in the part. If you are
interested in model-based systems engineering with control engineering in it, this is a complete, runnable example.

> **A showcase, not a design to build.** The figures are working assumptions (`ProjectAssumptions` in the model), to be
> replaced by sourced or measured values. Nothing here claims compliance with any regulation or standard, and a heated,
> mains-powered machine can start a fire. See [NOTICE.md](NOTICE.md).

## System context

![System boundary showing the engineer, technician, team lead, office neighbour, filament and mains power](docs/system-overview/context.svg)

## System architecture

![The lead printer architecture: motion control commands the motor drive, hotend and heated bed; feedback returns to control; the drive moves the CoreXY structure; a 600 W supply powers the loads](docs/system-overview/architecture.svg)

The lead candidate, `CoreXYClosedShaped`, with its six subsystems and the command, feedback, power and motion paths
between them. The drawing is authored to match the model; the [system overview](docs/system-overview/README.md) explains
it, and the [Design Specification](https://elan8.github.io/sysml-3d-printer/FDM-SDS-001.pdf) has the generated diagram of
the same candidate.

## The decision in one minute

**Requirement → alternatives → choice → simulation → evidence.** The team needs functional prototypes that are fast,
accurate, quiet and cheap. Six candidate architectures are compared against the system requirements the architecture
decides, with every number read from the model ([trade study](docs/trade-study.md)):

| Candidate | Requirements failed | Bill of parts |
| --- | ---: | ---: |
| **CoreXY, closed-loop steppers, input shaping (chosen)** | **0** | **587 EUR** |
| CoreXY, open-loop steppers, input shaping | 1 (noise) | 507 EUR |
| CoreXY, steel frame and servos, input shaping | 3 (power, mass, cost) | 887 EUR |
| CoreXY, basic controller | 7 | 503 EUR |
| Bed-slinger, closed-loop steppers, input shaping | 4 | 547 EUR |
| Budget bed-slinger | 13 | 343 EUR |

These counts cover the requirements the architecture decides, not a physical verification of every requirement
([ADR-001](records/ADR-001-lead-architecture.md) gives the reasoning and what is still open). The choice is then tested
by simulation with the controller's firmware in the loop: Cortex-M code for the printer's STM32F407, run by
[Run42](https://github.com/elan8/run42-release) on an emulation of the chip, against the Modelica plant. On a blended
corner taken at 75 mm/s (about 8 m/s^2) the peak tracking error is **146 um without input shaping (fails the 100 um
limit) and 80 um with it (passes)** ([CoreXY toolpath verification](docs/corexy-study/README.md)).

![Tracking error of the corner with and without input shaping](docs/corexy-study/motion-errors.svg)

All figures are results of the model and its simulations under stated assumptions, not measurements of a built printer.

The part the printer is sized against is the 100 x 100 x 20 mm [reference bracket](docs/reference-part/README.md):

![The reference bracket](docs/reference-part/bracket.svg)

## What you can learn from it

The analysis produced results that were not obvious from the requirements:

- **A bed-slinger cannot reach the 50 Hz resonance requirement, whatever the electronics.** Its worst axis is the 1.6 kg bed
  and part on one belt: 38 Hz, against 69 Hz for a CoreXY toolhead. It also overruns the footprint and cannot track within
  0.1 mm at the required acceleration.
- **Input shaping is what meets the ringing limit, and it needs calibrating.** Without a shaper the carriage never
  settles within 20 um after a 10 m/s^2 move; with one it leaves 6 um. Tuned 11 percent off, to the belt alone, the shaper
  still damps the ringing to 10 um, but the carriage then trails the toolpath by 103 um, just over the 0.1 mm limit.
- **A stepper motor is part of the axis.** Holding its position it is a spring 4.4 times as stiff as the belt, with a rotor
  that adds a fifth of the carriage's mass. That lowers the first resonance from the 69 Hz of the belt and the moving mass
  alone to 62 Hz, which a first estimate misses.
- **The belt, not the drive, limits the acceleration.** In simulation an open-loop stepper, a closed-loop stepper and a
  brushless servo all follow a move without losing steps, even at 120 m/s^2, and all have the same tracking error: the
  belt stretch m a / k times about 1.4. The 0.1 mm tracking requirement caps the acceleration near 14 m/s^2, only 40 percent
  above the 10 m/s^2 required, so the stiffness of the belt path is the number to measure first. That is with an ideal
  controller; the firmware's real sampling delay costs another 10 to 15 um of tracking, so the margin is smaller still.
- **A closed-loop stepper damps the axis.** Its position loop's derivative term lets it settle in 40 ms without a shaper,
  where an open-loop stepper never settles; a servo does no better than a closed-loop stepper on this axis, at twice the
  price.

## Engineering documents

Four documents are defined in [`model/80_documents/Documents.sysml`](model/80_documents/Documents.sysml) with the
`Elan8::Documents` vocabulary and rendered as PDF by [Doc42](https://github.com/elan8/doc42-release). Tables, values and
diagrams are read from the model, so they cannot drift from it.

| Document | Number | Answers |
| --- | --- | --- |
| [Customer Requirements Specification](https://elan8.github.io/sysml-3d-printer/FDM-CRS-001.pdf) | FDM-CRS-001 | What does the team need? Stakeholders, scenarios, 12 customer requirements, the assumptions behind them |
| [System Requirements Specification](https://elan8.github.io/sysml-3d-printer/FDM-SRS-001.pdf) | FDM-SRS-001 | What shall the printer do, and how well? 20 measurable requirements, each with the need it derives from, and why that set is complete |
| [System Design Specification](https://elan8.github.io/sysml-3d-printer/FDM-SDS-001.pdf) | FDM-SDS-001 | How is it designed to do it? Six subsystems and their alternatives, the architecture, the trade study of six candidates, the model of one axis, the decision |
| [Verification Report](https://elan8.github.io/sysml-3d-printer/FDM-VVR-001.pdf) | FDM-VVR-001 | What has the simulation shown? Seven controllers on three drives, the acceleration sweep, the requirements verification matrix, the open points |

**Read the PDFs:** [CRS](https://elan8.github.io/sysml-3d-printer/FDM-CRS-001.pdf),
[SRS](https://elan8.github.io/sysml-3d-printer/FDM-SRS-001.pdf),
[SDS](https://elan8.github.io/sysml-3d-printer/FDM-SDS-001.pdf) and
[VVR](https://elan8.github.io/sysml-3d-printer/FDM-VVR-001.pdf), or the
[index page](https://elan8.github.io/sysml-3d-printer/) that records the commit and Doc42 version they were built from.
CI rebuilds and republishes them on every push to `main`. See
[`model/80_documents/README.md`](model/80_documents/README.md) to build them yourself.

## What is in the repository

| Area | Where |
| --- | --- |
| Context, stakeholders, the reference print and the assumptions | `model/00_context` |
| Operational scenarios | `model/10_usecases` |
| Customer requirements in the stakeholders' own words (12) | `model/20_requirements` |
| The printer specification, limits, 20 system requirements, the architecture, six candidate integrations and the derivation of every requirement | `model/60_systems/00_FdmPrinter` |
| Six subsystems (motion structure, motor drive, hotend, bed, power supply, control), each with a contract and two or three designs | `model/60_systems/*System` |
| The plants of one axis, the CoreXY stage and the hotend, the test bench, and the verification cases and scenarios that run the firmware on them | `model/70_verification` |
| The four engineering documents: their sources, prose, figures and house template | `model/80_documents` |
| The architecture trade study, generated from the model | `docs/trade-study.md`, `scripts/trade_study.py` |
| The decision record for the lead candidate | `records/ADR-001-lead-architecture.md` |
| The axis plant as Modelica, with reference cases that have exact answers | `tests/modelica`, `docs/axis-model.md` |
| The motion controller firmware (Cortex-M, three drives and CoreXY), its built images and the LabWired board | `firmware/motion-controller`, `verification`, `docs/axis-verification.md` |
| An independent integration of the whole axis, where the controller gains were chosen | `scripts/axis_design.py` |
| Two-motor CoreXY plant and its verification | [CoreXY motion model](docs/corexy-model.md) |
| Directional moves and corner design study with its simulation data | [CoreXY toolpath verification](docs/corexy-study/README.md) |
| Print-job lifecycle, supervisor interfaces and software ownership | [Print-job supervision](docs/print-supervisor.md) |
| Hotend warm-up, watchdog and power-cutoff traces | [Hotend verification](docs/hotend-study/README.md) |

Each system requirement constrains a property of the specification against a number in `Limits`, and every customer
requirement has a derivation (`Traceability`) that names the system requirements derived from it and why they are enough.

## Status

1. **Context, use cases and requirements**: done.
2. **Architecture alternatives**: done for the first pass: six candidates compared, with the lead candidate proposed in
   ADR-001 (a CoreXY on an extrusion frame with closed-loop steppers, a high-flow hotend and a 32-bit board with input shaping).
3. **One axis**: a stepper motor, a belt and a carriage with a resonance, as Modelica classes with exact-answer checks
   ([axis model](docs/axis-model.md)).
4. **Verification of the axis** with Run42, with the motion controller's firmware in the loop
   ([axis verification](docs/axis-verification.md)).
5. **CoreXY motion**: two motor and belt paths model simultaneous X/Y motion ([CoreXY motion model](docs/corexy-model.md)),
   with directional moves and a corner design study ([toolpath verification](docs/corexy-study/README.md)).
6. **Print-job supervision and the hotend**: the job lifecycle and supervisor interfaces
   ([print-job supervision](docs/print-supervisor.md)), and hotend warm-up, watchdog and power cut-off
   ([hotend verification](docs/hotend-study/README.md)).
7. **Documents** generated with Doc42, as above.

## Try it

You need Python 3.10 or later with numpy. The scripts download the tools at the releases the repository pins and check
them against the checksums the releases publish: [Spec42](https://github.com/elan8/spec42) (`.spec42-version`), the
[Elan8 domain library](https://github.com/elan8/sysml-domain-libraries) (`config/domain-library.json`) and
[Run42](https://github.com/elan8/run42-release) (`config/run42.json`, for its SysML library and the simulations).

One command runs every check and prints a summary; a step whose tool is missing is reported as skipped, not passed:

```sh
bash scripts/verify-all.sh            # the public checks
bash scripts/verify-all.sh --run42    # also the simulations, and whether the committed results still match
```

The individual checks:

```sh
python3 scripts/validate_spec42.py                 # the model against SysML v2
python3 -B -m unittest discover -s tests           # the trade study, the plant figures, the axis design
python3 scripts/trade_study.py                     # the trade study, printed
python3 scripts/axis_design.py                     # the axis controllers, integrated in Python
bash tests/modelica/run.sh                         # the plant against exact answers; needs the GitHub CLI (gh), Linux x86_64
(cd firmware/motion-controller && cargo test --lib)  # the motion controller's algorithm, on your PC
```

What needs an Elan8 account (an API token from [elan8.com](https://elan8.com), as `ELAN8_TOKEN` or with `run42 login`):

- **Verification with the firmware in the loop** with [Run42](https://github.com/elan8/run42-release), Elan8's simulation
  tool. Run42 runs the controller's Cortex-M firmware on [LabWired](https://github.com/w1ne/labwired-core)'s emulation of an
  STM32F407, which it installs on first use, against the Modelica plant:

  ```sh
  python3 scripts/verify_motion.py     # the axis and the CoreXY toolpaths: 13 runs, about 10 minutes
  python3 scripts/verify_hotend.py     # the hotend warm-up and a failing heater
  python3 scripts/verify_supervisor.py # the print-job supervisor
  ```

  One run on its own: `run42 verify model --scenario AxisVerification::closedShaped --case AxisVerification::stepperMoveTest`.
  The firmware images are committed in `verification/firmware`; `bash firmware/motion-controller/build.sh` rebuilds
  them (it needs the Rust target `thumbv7em-none-eabihf`).
- **Rendering the documents** with [Doc42](https://github.com/elan8/doc42-release). `doc42 check model` works without
  an account. See the [document build instructions](model/80_documents/README.md#build).

Run42 and Doc42 are Elan8 products. The model, the scripts, the firmware, the plant models and the results in this repository
are MIT-licensed, and everything except the verification runs and the PDF rendering can be run with the free tools above.
CI runs all of it on every push and fails if a fresh run changes a committed result.

## How the verification is done

Each verification case is a SysML v2 `verification` with an objective (the requirements it verifies) and assertions that
Run42 checks at every observation of the run, every 50 us. A scenario selects what runs: the plant, the firmware image and
the board, and the wiring between them, all in the model. The firmware is the motion controller as it would run on the
printer's board: it reads its encoder through the ADC and drives the motor. The test bench, not the firmware, says where
the carriage should be: a monitor in the plant computes the toolpath from the move's parameters, so the verdict never
rests on what the device under test reports about itself. Seven controllers run on one axis (an open-loop stepper, a
closed-loop stepper and a brushless servo, each with and without an input shaper) and six toolpaths on the CoreXY stage.
The plant parts are checked against references derived without a simulator, and the verdicts against an independent
Python integration of the axis.

## Method

The folder layout follows the [Elan8 MBSE methodology](https://github.com/elan8/mbse-methodology): numbered model areas, one
system package per system under `60_systems`, and the selected root system in `00_FdmPrinter`. It complements
[sysml-robot-vacuum-cleaner](https://github.com/elan8/sysml-robot-vacuum-cleaner), which shows the model-to-documents path
for a product without simulation: this example adds a plant, firmware and verification by simulation.

## Roadmap

What comes next, in order: reproducible evidence in CI, simulating the printing of a part (the open reference print time,
SYS-020), sensitivity of the decision to the assumed values, and labelling each result by its level of evidence. See the
[roadmap](ROADMAP.md).

## Contributing

Contributions are welcome: see [CONTRIBUTING.md](CONTRIBUTING.md) and the [Code of Conduct](CODE_OF_CONDUCT.md). Report
security concerns as described in [SECURITY.md](SECURITY.md). If you use this example, [CITATION.cff](CITATION.cff) has the
reference.

## License

MIT. See [LICENSE](LICENSE) and [NOTICE.md](NOTICE.md).
