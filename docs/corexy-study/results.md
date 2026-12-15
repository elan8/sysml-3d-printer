| Run | Verdict | Tracking (µm) | Post-move (µm) | Settling (ms) | Endpoint (µm) |
| --- | --- | ---: | ---: | ---: | ---: |
| Diagonal | Pass | 67.4 | 4.2 | 0.00 | 1.2 |
| X only | Pass | 67.9 | 5.0 | 0.00 | 1.9 |
| Y only | Pass | 66.9 | 4.2 | 0.00 | 2.0 |
| Opposite diagonal | Pass | 67.4 | 3.9 | 0.00 | 1.5 |
| Corner, unshaped | Fail | 139.1 | 62.6 | 107.79 | 22.6 |
| Corner, shaped | Pass | 68.1 | 7.1 | 0.00 | 2.0 |

| Run | A speed (rpm) | B speed (rpm) | A phase peak (A) | B phase peak (A) |
| --- | ---: | ---: | ---: | ---: |
| Diagonal | 640 | 99 | 0.45 | 0.41 |
| X only | 456 | 456 | 0.44 | 0.44 |
| Y only | 456 | 457 | 0.44 | 0.44 |
| Opposite diagonal | 99 | 640 | 0.41 | 0.44 |
| Corner, unshaped | 465 | 458 | 0.54 | 0.43 |
| Corner, shaped | 458 | 457 | 0.39 | 0.44 |

The unshaped corner **failed** the verification case. The shaped corner **passed**. Peak tracking error was 139.1 µm without shaping and 68.1 µm with shaping, against a 100 µm limit.

The measured path came within 156.7 µm of the sharp vertex without shaping and within 187.5 µm with shaping. The nominal quadratic blend passes 176.8 µm from the vertex. This describes corner geometry, while tracking error is measured against each run's own commanded path.
