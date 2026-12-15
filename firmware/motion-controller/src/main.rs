// SPDX-FileCopyrightText: 2026 Elan8
// SPDX-License-Identifier: MIT
//! The motion controller on an STM32F407 (Cortex-M4F at 168 MHz), registers only, no HAL.
//!
//! TIM2 sets the 50 us control period. Each period the firmware reads the sensors it has with ADC1, as conditioned
//! voltages, runs the controller in `lib.rs`, and publishes what it drives in the exported variables below, which the
//! test bench connects to the motor. A closed-loop stepper reads its encoder on PA0 (and the second motor's on PA1 for
//! CoreXY); a servo reads its encoder on PA0 and its d and q currents on PA1 and PA2.
#![no_std]
#![no_main]

use motion_controller::{Controller, Inputs, ENCODER_PERIOD};
use panic_halt as _;

const RCC_AHB1ENR: usize = 0x4002_3830;
const RCC_APB1ENR: usize = 0x4002_3840;
const RCC_APB2ENR: usize = 0x4002_3844;
const ADC1: usize = 0x4001_2000;
const TIM2: usize = 0x4000_0000;
const CPACR: usize = 0xE000_ED88;

const CONTROL_PERIOD: u32 = 8_400; // 50 us at 168 MHz

// The sensor conditioning, which the model's pad mappings reproduce on the plant side. The ADC reads 3.3 V full scale
// over 12 bits.
const ADC_MV_PER_CODE: f32 = 3300.0 / 4095.0;
const ENCODER_MV_PER_M: f32 = 1.3e6; // one 2.5 mm encoder period over 3250 mV
const CURRENT_MV_PER_A: f32 = 250.0; // around 1650 mV, +-6.6 A

// What the controller drives, read by the test bench every period. The names are the model's symbol names.
#[no_mangle]
pub static mut FIELD_ANGLE_A: f32 = 0.0;
#[no_mangle]
pub static mut CURRENT_A: f32 = 0.0;
#[no_mangle]
pub static mut FIELD_ANGLE_B: f32 = 0.0;
#[no_mangle]
pub static mut CURRENT_B: f32 = 0.0;
#[no_mangle]
pub static mut VOLTAGE_D: f32 = 0.0;
#[no_mangle]
pub static mut VOLTAGE_Q: f32 = 0.0;

fn w(address: usize, value: u32) {
    unsafe { core::ptr::write_volatile(address as *mut u32, value) }
}
fn r(address: usize) -> u32 {
    unsafe { core::ptr::read_volatile(address as *const u32) }
}

/// One software-triggered conversion of ADC1 channel `channel`, in millivolts.
fn read_millivolts(channel: u32) -> f32 {
    w(ADC1 + 0x34, channel); // SQR3
    w(ADC1 + 0x08, 1 | (1 << 30)); // ADON | SWSTART
    while r(ADC1) & 2 == 0 {} // SR.EOC
    (r(ADC1 + 0x4c) & 0xfff) as f32 * ADC_MV_PER_CODE
}

fn encoder(channel: u32) -> f32 {
    (read_millivolts(channel) / ENCODER_MV_PER_M).min(ENCODER_PERIOD)
}

fn current(channel: u32) -> f32 {
    (read_millivolts(channel) - 1650.0) / CURRENT_MV_PER_A
}

macro_rules! publish {
    ($symbol:ident, $value:expr) => {
        unsafe { core::ptr::write_volatile(&raw mut $symbol, $value) }
    };
}

#[no_mangle]
pub extern "C" fn Reset() -> ! {
    w(RCC_AHB1ENR, r(RCC_AHB1ENR) | 1); // GPIOA
    w(RCC_APB1ENR, r(RCC_APB1ENR) | 1); // TIM2
    w(RCC_APB2ENR, r(RCC_APB2ENR) | (1 << 8)); // ADC1
    w(CPACR, r(CPACR) | (0xF << 20)); // FPU
    w(TIM2 + 0x28, 0);
    w(TIM2 + 0x2c, CONTROL_PERIOD - 1);
    w(TIM2, 1);
    w(ADC1 + 0x08, 1); // ADON

    let mut controller = Controller::default();
    let mut tick = 0u32;
    loop {
        while r(TIM2 + 0x10) & 1 == 0 {} // SR.UIF
        w(TIM2 + 0x10, 0);
        tick += 1;

        let mut inputs = Inputs::default();
        if cfg!(any(feature = "closed_loop", feature = "servo")) {
            inputs.encoder_a = encoder(0);
        }
        if cfg!(feature = "corexy") {
            inputs.encoder_b = encoder(1);
        }
        if cfg!(feature = "servo") {
            inputs.current_d = current(1);
            inputs.current_q = current(2);
        }
        let out = controller.step(tick, &inputs);
        publish!(FIELD_ANGLE_A, out.field_angle_a);
        publish!(CURRENT_A, out.current_a);
        publish!(FIELD_ANGLE_B, out.field_angle_b);
        publish!(CURRENT_B, out.current_b);
        publish!(VOLTAGE_D, out.voltage_d);
        publish!(VOLTAGE_Q, out.voltage_q);
    }
}
