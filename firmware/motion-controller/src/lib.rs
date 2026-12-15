// SPDX-FileCopyrightText: 2026 Elan8
// SPDX-License-Identifier: MIT
//! The printer's motion controller, without any hardware: the move, the input shaper and the three drives.
//!
//! `src/main.rs` runs it on an STM32F407 every 50 us. This file has no registers in it, so `cargo test` checks it on a
//! PC.
//!
//! The axis plays one move, a trapezoidal profile of 20 mm at up to 300 mm/s and 10,000 mm/s^2, starting 2 ms after
//! boot. With a zero-vibration input shaper (feature `shaper*`), the commanded position is half the profile plus half
//! the profile delayed by half a period of the resonance the shaper is tuned to, which cancels that resonance's
//! vibration. The commanded position is quantised to microsteps (80 per mm of belt travel, 16 per full step).
//!
//! The drive is an open-loop stepper by default: the field angle follows the microsteps at a constant phase current.
//! With `closed_loop` the stepper has an encoder: a PD position loop sets the phase current and the field leads the
//! rotor by a quarter cycle, in either direction. With `servo` the motor is a brushless servo: the same PD loop gives a
//! torque current, and a PI current loop with decoupling turns the d and q currents into stator voltages, limited to
//! the supply. The `corexy*` features run the closed-loop drive on two motors, in each motor's belt coordinates, for a
//! straight move or a rounded corner.
//!
//! The controller only sees what a printer's controller would: the encoder and the motor currents. Whether the
//! carriage tracks, settles and rings little is measured by the test bench in the model, against the toolpath the bench
//! works out itself, not by the firmware.
#![cfg_attr(not(test), no_std)]

use core::f32::consts::PI;

/// The control period, 50 us (20 kHz).
pub const TICK_S: f32 = 50e-6;

const START: f32 = 0.002; // s, when the move begins
const DISTANCE: f32 = 0.020; // m
const SPEED: f32 = 0.300; // m/s
const ACCELERATION: f32 = 10.0; // m/s^2 (10,000 mm/s^2)
const MICROSTEPS_PER_METRE: f32 = 80_000.0;
const FIELD_PER_MICROSTEP: f32 = PI / 32.0; // a quarter cycle per full step, 16 microsteps per full step
const CURRENT: f32 = 1.5; // A, the open-loop stepper's peak phase current

#[cfg(feature = "shaper6150")]
const SHAPER_FREQUENCY: f32 = 61.50; // Hz, the servo axis
#[cfg(feature = "shaper6208")]
const SHAPER_FREQUENCY: f32 = 62.08; // Hz, the axis held by the open-loop stepper
#[cfg(feature = "shaper6350")]
const SHAPER_FREQUENCY: f32 = 63.50; // Hz, the axis under the closed-loop stepper
#[cfg(feature = "shaper6902")]
const SHAPER_FREQUENCY: f32 = 69.02; // Hz, the belt alone
#[cfg(not(any(feature = "shaper6150", feature = "shaper6208", feature = "shaper6350", feature = "shaper6902")))]
const SHAPER_FREQUENCY: f32 = 0.0; // no shaper

pub const PULLEY_RADIUS: f32 = 0.0063662; // m, 20 teeth of 2 mm

// The closed-loop stepper: current per metre of position error and per m/s of speed error, and the largest current.
const STEPPER_KP: f32 = 12_000.0; // A/m
const STEPPER_KD: f32 = 15.0; // A s/m
const STEPPER_CURRENT_MAX: f32 = 2.0; // A
const ROTOR_TEETH: f32 = 50.0;

// The servo: the same loop gives a q-axis current; the current loop is a PI with decoupling at 800 Hz.
const SERVO_KP: f32 = 53_000.0; // A/m
const SERVO_KD: f32 = 32.0; // A s/m
const SERVO_CURRENT_MAX: f32 = 6.0; // A
const SERVO_INDUCTANCE: f32 = 0.5e-3; // H
const SERVO_RESISTANCE: f32 = 0.5; // ohm
const SERVO_FLUX: f32 = 0.01; // Wb
const SERVO_POLE_PAIRS: f32 = 4.0;
const SERVO_CURRENT_LOOP: f32 = 5_000.0; // rad/s
const SERVO_VOLTAGE_MAX: f32 = 24.0 / 1.732_050_8; // V, the dc link over root 3

/// The encoder: a magnetic ring with 16 periods per motor revolution, interpolated to 12 bits per period, which is
/// 65,536 counts per revolution. One period is 2.5 mm of belt: a sixteenth of the pulley's 40 mm circumference.
pub const ENCODER_PERIOD: f32 = 0.0025;

/// Limit `x` to the range from minus `limit` to `limit`.
fn clamp(x: f32, limit: f32) -> f32 {
    x.clamp(-limit, limit)
}

/// Round half away from zero.
fn round(x: f32) -> f32 {
    if x < 0.0 {
        -((-x + 0.5) as i32 as f32)
    } else {
        (x + 0.5) as i32 as f32
    }
}

fn sqrt(x: f32) -> f32 {
    libm::sqrtf(x)
}

/// Position along the trapezoidal profile `t` seconds after it starts.
fn profile(t: f32) -> f32 {
    let accel_time = SPEED / ACCELERATION;
    let accel_distance = 0.5 * ACCELERATION * accel_time * accel_time;
    let cruise_time = (DISTANCE - 2.0 * accel_distance) / SPEED;
    let total = 2.0 * accel_time + cruise_time;
    if t <= 0.0 {
        0.0
    } else if t < accel_time {
        0.5 * ACCELERATION * t * t
    } else if t < accel_time + cruise_time {
        accel_distance + SPEED * (t - accel_time)
    } else if t < total {
        let left = total - t;
        DISTANCE - 0.5 * ACCELERATION * left * left
    } else {
        DISTANCE
    }
}

/// How long the profile lasts.
#[cfg(test)]
fn move_time() -> f32 {
    let accel_time = SPEED / ACCELERATION;
    let accel_distance = 0.5 * ACCELERATION * accel_time * accel_time;
    2.0 * accel_time + (DISTANCE - 2.0 * accel_distance) / SPEED
}

/// The delay the shaper adds: half a period of the resonance it is tuned to.
fn shaper_delay() -> f32 {
    if SHAPER_FREQUENCY > 0.0 {
        0.5 / SHAPER_FREQUENCY
    } else {
        0.0
    }
}

/// The commanded position at time `t`: the profile, shaped by a zero-vibration shaper when there is one. The shaper's two
/// impulses are equal for an undamped resonance and are half a period apart.
fn commanded(t: f32) -> f32 {
    if SHAPER_FREQUENCY > 0.0 {
        0.5 * profile(t - START) + 0.5 * profile(t - START - shaper_delay())
    } else {
        profile(t - START)
    }
}

/// The phase current and field angle of a closed-loop stepper that holds the belt at `command`.
fn closed_stepper(command: f32, speed_command: f32, encoder: f32, speed: f32) -> (f32, f32) {
    let target = round(command * MICROSTEPS_PER_METRE) / MICROSTEPS_PER_METRE;
    let current = STEPPER_KP * (target - encoder) + STEPPER_KD * (speed_command - speed);
    let lead = if current >= 0.0 { PI / 2.0 } else { -PI / 2.0 };
    (ROTOR_TEETH * encoder / PULLEY_RADIUS + lead, clamp(current.abs(), STEPPER_CURRENT_MAX))
}

// The corner blends two 20 mm legs. Each end of the blend is 0.5 mm from the nominal corner.
// A quadratic Bezier has continuous velocity at the 75 mm/s entry and exit, with 7.95 m/s^2 inside the blend.
const BLEND: f32 = 0.0005;
const JUNCTION_SPEED: f32 = 0.075;
const BLEND_TIME: f32 = 2.0 * BLEND / JUNCTION_SPEED;
const LEG: f32 = DISTANCE - BLEND;
const RAMP_UP: f32 = SPEED / ACCELERATION;
const RAMP_DOWN: f32 = (SPEED - JUNCTION_SPEED) / ACCELERATION;
const RAMP_UP_DISTANCE: f32 = 0.5 * SPEED * RAMP_UP;
const RAMP_DOWN_DISTANCE: f32 = 0.5 * (SPEED + JUNCTION_SPEED) * RAMP_DOWN;
const CRUISE_TIME: f32 = (LEG - RAMP_UP_DISTANCE - RAMP_DOWN_DISTANCE) / SPEED;
const APPROACH_TIME: f32 = RAMP_UP + CRUISE_TIME + RAMP_DOWN;
const CORNER_TIME: f32 = 2.0 * APPROACH_TIME + BLEND_TIME;

fn approach(t: f32) -> f32 {
    if t <= 0.0 {
        0.0
    } else if t < RAMP_UP {
        0.5 * ACCELERATION * t * t
    } else if t < RAMP_UP + CRUISE_TIME {
        RAMP_UP_DISTANCE + SPEED * (t - RAMP_UP)
    } else if t < APPROACH_TIME {
        let time_left = APPROACH_TIME - t;
        LEG - JUNCTION_SPEED * time_left - 0.5 * ACCELERATION * time_left * time_left
    } else {
        LEG
    }
}

/// The toolhead's path in X and Y, `t` seconds after the move starts.
fn corexy_path(t: f32) -> (f32, f32) {
    if cfg!(feature = "corexy_corner") {
        if t <= APPROACH_TIME {
            return (approach(t), 0.0);
        }
        if t < APPROACH_TIME + BLEND_TIME {
            let u = (t - APPROACH_TIME) / BLEND_TIME;
            return (LEG + BLEND * (2.0 * u - u * u), BLEND * u * u);
        }
        return (DISTANCE, DISTANCE - approach(CORNER_TIME - t));
    }
    let distance = profile(t);
    if cfg!(feature = "corexy_x") {
        (distance, 0.0)
    } else if cfg!(feature = "corexy_y") {
        (0.0, distance)
    } else if cfg!(feature = "corexy_opposite") {
        (0.8 * distance, -0.6 * distance)
    } else {
        (0.8 * distance, 0.6 * distance)
    }
}

fn corexy_command(t: f32) -> (f32, f32) {
    let (x, y) = corexy_path(t - START);
    if SHAPER_FREQUENCY > 0.0 {
        let (delayed_x, delayed_y) = corexy_path(t - START - shaper_delay());
        (0.5 * (x + delayed_x), 0.5 * (y + delayed_y))
    } else {
        (x, y)
    }
}

/// When the commanded motion ends, in seconds after boot.
#[cfg(test)]
fn motion_end() -> f32 {
    let path = if cfg!(feature = "corexy_corner") { CORNER_TIME } else { move_time() };
    START + path + shaper_delay()
}

/// Turns an encoder that repeats every `ENCODER_PERIOD` into a position, by counting the periods it passes. The
/// carriage moves far less than half a period in one control period, so the shorter way round is the right one.
#[derive(Clone, Copy, Default)]
pub struct Encoder {
    reading: f32,
    periods: i32,
}

impl Encoder {
    pub fn update(&mut self, reading: f32) -> f32 {
        let step = reading - self.reading;
        if step > 0.5 * ENCODER_PERIOD {
            self.periods -= 1;
        } else if step < -0.5 * ENCODER_PERIOD {
            self.periods += 1;
        }
        self.reading = reading;
        self.periods as f32 * ENCODER_PERIOD + reading
    }
}

/// What the controller reads each period: the encoders' readings within one period (m) and the servo's d and q
/// currents (A).
#[derive(Clone, Copy, Default)]
pub struct Inputs {
    pub encoder_a: f32,
    pub encoder_b: f32,
    pub current_d: f32,
    pub current_q: f32,
}

/// What the controller drives: a stepper's field angle (rad) and phase current (A) for each motor, or the servo's
/// stator voltages (V).
#[derive(Clone, Copy, Default)]
pub struct Outputs {
    pub field_angle_a: f32,
    pub current_a: f32,
    pub field_angle_b: f32,
    pub current_b: f32,
    pub voltage_d: f32,
    pub voltage_q: f32,
}

#[derive(Clone, Copy, Default)]
pub struct Controller {
    encoder_a: Encoder,
    encoder_b: Encoder,
    position_a: f32,
    position_b: f32,
    integral_d: f32,
    integral_q: f32,
}

impl Controller {
    /// One control period. `tick` counts the periods since boot, starting at 1.
    pub fn step(&mut self, tick: u32, inputs: &Inputs) -> Outputs {
        let t = tick as f32 * TICK_S;
        let dt = TICK_S;
        let position_a = self.encoder_a.update(inputs.encoder_a);
        let speed_a = (position_a - self.position_a) / dt;
        self.position_a = position_a;
        let mut out = Outputs::default();

        if cfg!(feature = "corexy") {
            let position_b = self.encoder_b.update(inputs.encoder_b);
            let speed_b = (position_b - self.position_b) / dt;
            self.position_b = position_b;
            let (x, y) = corexy_command(t);
            let (next_x, next_y) = corexy_command(t + dt);
            let (vx, vy) = ((next_x - x) / dt, (next_y - y) / dt);
            (out.field_angle_a, out.current_a) = closed_stepper(x + y, vx + vy, position_a, speed_a);
            (out.field_angle_b, out.current_b) = closed_stepper(x - y, vx - vy, position_b, speed_b);
            return out;
        }

        let command = commanded(t);
        let target = round(command * MICROSTEPS_PER_METRE) / MICROSTEPS_PER_METRE; // the microstep the driver is told
        // The speed the profile asks for now, from the commanded position a tick ahead.
        let speed_command = (commanded(t + dt) - command) / dt;
        if cfg!(feature = "servo") {
            let torque_current =
                clamp(SERVO_KP * (target - position_a) + SERVO_KD * (speed_command - speed_a), SERVO_CURRENT_MAX);
            let electrical_speed = SERVO_POLE_PAIRS * speed_a / PULLEY_RADIUS;
            let error_d = -inputs.current_d;
            let error_q = torque_current - inputs.current_q;
            let kp = SERVO_INDUCTANCE * SERVO_CURRENT_LOOP;
            let ki = SERVO_RESISTANCE * SERVO_CURRENT_LOOP;
            let vd = kp * error_d + self.integral_d - electrical_speed * SERVO_INDUCTANCE * inputs.current_q;
            let vq = kp * error_q + self.integral_q
                + electrical_speed * (SERVO_INDUCTANCE * inputs.current_d + SERVO_FLUX);
            let magnitude = sqrt(vd * vd + vq * vq);
            if magnitude > SERVO_VOLTAGE_MAX {
                // Saturated: limit the voltage vector and hold the integrators.
                out.voltage_d = vd * SERVO_VOLTAGE_MAX / magnitude;
                out.voltage_q = vq * SERVO_VOLTAGE_MAX / magnitude;
            } else {
                out.voltage_d = vd;
                out.voltage_q = vq;
                self.integral_d += ki * error_d * dt;
                self.integral_q += ki * error_q * dt;
            }
        } else if cfg!(feature = "closed_loop") {
            (out.field_angle_a, out.current_a) = closed_stepper(command, speed_command, position_a, speed_a);
        } else {
            out.field_angle_a = round(command * MICROSTEPS_PER_METRE) * FIELD_PER_MICROSTEP;
            out.current_a = CURRENT;
        }
        out
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_profile_covers_the_distance_at_the_speed_limit() {
        assert_eq!(profile(0.0), 0.0);
        assert!((profile(move_time()) - DISTANCE).abs() < 1e-9);
        let accel_time = SPEED / ACCELERATION;
        // Cruising at 300 mm/s between the ramps.
        let mid = 0.5 * move_time();
        assert!(((profile(mid + 1e-3) - profile(mid)) / 1e-3 - SPEED).abs() < 1e-3);
        assert!(profile(accel_time) > 0.0 && profile(accel_time) < DISTANCE);
    }

    #[test]
    fn the_shaped_command_arrives_half_a_period_later() {
        let end = START + move_time() + shaper_delay();
        assert!((commanded(end) - DISTANCE).abs() < 1e-9);
        assert!((motion_end() - end).abs() < 1e-9 || cfg!(feature = "corexy_corner"));
    }

    #[test]
    fn the_encoder_counts_periods_in_both_directions() {
        let mut encoder = Encoder::default();
        let mut true_position = 0.0f32;
        let mut position = 0.0;
        for step in 0..4000 {
            // Out 20 mm and partly back, 15 um per period, as at 300 mm/s.
            true_position += if step < 1333 { 15e-6 } else { -7e-6 };
            position = encoder.update(true_position.rem_euclid(ENCODER_PERIOD));
            assert!((position - true_position).abs() < 1e-6, "step {step}: {position} vs {true_position}");
        }
        assert!(position > 0.0);
    }

    #[test]
    fn the_encoder_follows_a_position_below_zero() {
        let mut encoder = Encoder::default();
        let position = encoder.update((-3e-6f32).rem_euclid(ENCODER_PERIOD));
        assert!((position + 3e-6).abs() < 1e-7);
    }

    #[test]
    fn the_closed_loop_field_leads_the_rotor_by_a_quarter_cycle() {
        let (angle, current) = closed_stepper(0.001, 0.0, 0.0, 0.0);
        assert!((angle - PI / 2.0).abs() < 1e-6);
        assert_eq!(current, STEPPER_CURRENT_MAX);
        let (angle, _) = closed_stepper(-0.001, 0.0, 0.0, 0.0);
        assert!((angle + PI / 2.0).abs() < 1e-6);
    }

    #[test]
    #[cfg(feature = "corexy_corner")]
    fn the_corner_blend_is_continuous() {
        let before = corexy_path(APPROACH_TIME - 1e-6);
        let after = corexy_path(APPROACH_TIME + 1e-6);
        assert!((before.0 - after.0).abs() < 1e-6 && (before.1 - after.1).abs() < 1e-6);
        let end = corexy_path(CORNER_TIME);
        assert!((end.0 - DISTANCE).abs() < 1e-6 && (end.1 - DISTANCE).abs() < 1e-6);
    }
}
