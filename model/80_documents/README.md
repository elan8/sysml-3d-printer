<!--
SPDX-FileCopyrightText: 2026 Elan8
SPDX-License-Identifier: MIT
-->

# Engineering document sources

`Documents.sysml` selects authoritative model content using the shared `Elan8::Documents` vocabulary. `prose/`, `figures/`
and `template/` contain authored publication inputs. Paths in document metadata are relative to this directory. The four
documents are the customer requirements specification (`PrinterDocuments::crs`), the system requirements specification
(`srs`), the system design specification (`sds`) and the verification report (`vvr`).

Two prose files and the plots of the verification report are **generated and committed**, so that the documents build without
a simulator:

| File | Written by | Run again when |
| --- | --- | --- |
| `prose/sds-trade-study.md` (and `docs/trade-study.md`) | `python3 scripts/trade_study.py --write` | a design value, a limit or a candidate changes |
| `prose/vvr-results.md`, `figures/axis-*.svg` (the plots) | `python3 scripts/write_verification_report.py` after `python3 scripts/verify_motion.py` | the firmware, the plant or the model changes |

`figures/axis-plant.svg` is an authored drawing and is not checked against the model.

## Build

[Doc42](https://github.com/elan8/doc42-release) renders the documents as PDF with the house template in `template/`.
`doc42 list model` and `doc42 check model` need no account; to build, create an API token and set it as `ELAN8_TOKEN`.
Use a Doc42 release that bundles the domain library `config/domain-library.json` pins (0.12.1). The verification
scenarios use the LabWired mappings of the Run42 library, which comes with the Run42 release `config/run42.json` pins.
From the repository root:

```sh
run42_library="$(PYTHONPATH=scripts python3 -c 'from _run42 import run42_library; print(run42_library())')"
doc42 check model --workspace-root . --library-path "$run42_library"
doc42 build model --workspace-root . --library-path "$run42_library" --doc PrinterDocuments::sds --out generated/documents
```

Rendered PDFs go to `generated/documents/`; never commit them. CI builds all four on every run.
