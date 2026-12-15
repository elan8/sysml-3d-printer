// SPDX-FileCopyrightText: 2026 Elan8
// SPDX-License-Identifier: MIT
//! Link the firmware for the board, only when building for the Cortex-M target.
use std::{env, fs, path::PathBuf};

fn main() {
    if !env::var("TARGET").unwrap_or_default().starts_with("thumbv7em") {
        return;
    }
    let out = PathBuf::from(env::var_os("OUT_DIR").unwrap());
    fs::copy("memory.x", out.join("memory.x")).unwrap();
    fs::copy("link.ld", out.join("link.ld")).unwrap();
    println!("cargo:rustc-link-search={}", out.display());
    println!("cargo:rustc-link-arg-bins=-Tlink.ld");
    println!("cargo:rerun-if-changed=memory.x");
    println!("cargo:rerun-if-changed=link.ld");
}
