#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Elan8
# SPDX-License-Identifier: MIT
# Build every variant of the motion controller the model runs, into verification/firmware/<name>.elf:
#   axis-open-trapezoid    open-loop stepper, no input shaper
#   axis-open-shaped       open-loop stepper, a zero-vibration shaper tuned to the axis held by the stepper, 62.08 Hz
#   axis-open-mistuned     open-loop stepper, a shaper tuned to the belt alone, 69.02 Hz (the trade study's estimate)
#   axis-closed-trapezoid, axis-closed-shaped (63.5 Hz)   closed-loop stepper with an encoder and a position loop
#   axis-servo-trapezoid, axis-servo-shaped (61.5 Hz)     brushless servo with a position loop over a current loop
#   corexy-diagonal, corexy-x, corexy-y, corexy-opposite, corexy-corner-shaped (63.5 Hz), corexy-corner-unshaped
# Needs the thumbv7em-none-eabihf target (`rustup target add thumbv7em-none-eabihf`).
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
out="${here}/../../verification/firmware"
cd "${here}"
mkdir -p "${out}"
target=thumbv7em-none-eabihf
build() { # name features
  cargo build --quiet --release --locked --target "${target}" ${2:+--features "$2"}
  cp "target/${target}/release/motion_controller" "${out}/$1.elf"
}
build axis-open-trapezoid ""
build axis-open-shaped shaper6208
build axis-open-mistuned shaper6902
build axis-closed-trapezoid closed_loop
build axis-closed-shaped closed_loop,shaper6350
build axis-servo-trapezoid servo
build axis-servo-shaped servo,shaper6150
build corexy-diagonal corexy,shaper6350
build corexy-x corexy_x,shaper6350
build corexy-y corexy_y,shaper6350
build corexy-opposite corexy_opposite,shaper6350
build corexy-corner-shaped corexy_corner,shaper6350
build corexy-corner-unshaped corexy_corner
ls -l "${out}"/*.elf
