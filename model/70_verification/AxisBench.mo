// SPDX-FileCopyrightText: 2026 Elan8
// SPDX-License-Identifier: MIT
within ;
package AxisBench "The test bench's measurement: where the carriage is, and where the toolpath says it should be"
  model Monitor "Measures one carriage without loading it, and gives the reference of a straight move along it"
    parameter Real start(unit = "s") = 0.002 "When the move begins";
    parameter Real distance(unit = "m") = 0.020;
    parameter Real speed(unit = "m/s") = 0.300;
    parameter Real acceleration(unit = "m/s2") = 10.0;
    parameter Real direction = 1 "The share of the move along this carriage, for a straight CoreXY move";
    parameter Real shaperDelay(unit = "s") = 0 "Half a period of the resonance the input shaper is tuned to; 0 without one";
    final parameter Real duration(unit = "s") = distance / speed + speed / acceleration "Of the unshaped move";
    Modelica.Mechanics.Translational.Interfaces.Flange_a flange;
    output Real position(unit = "m");
    output Real elapsed(unit = "s");
    output Real reference(unit = "m") "Where the toolpath puts the carriage now";
    output Real motionEnd(unit = "s") "When the toolpath's motion ends";
  protected
    final parameter Real rampTime(unit = "s") = speed / acceleration;
    Real now(unit = "s") "Time since the move began";
    Real late(unit = "s") "The same, for the shaper's delayed half";
  equation
    flange.f = 0;
    position = flange.s;
    elapsed = time;
    now = time - start;
    late = time - start - shaperDelay;
    // The trapezoid's acceleration is +a from 0 to rampTime and -a from duration - rampTime to duration. Integrated
    // twice that is a sum of ramps squared, exact and without a state. A zero-vibration shaper plays half the move now
    // and half the move delayed by half a period.
    reference = direction * 0.25 * acceleration * (
        max(now, 0) ^ 2 - max(now - rampTime, 0) ^ 2 - max(now - duration + rampTime, 0) ^ 2 + max(now - duration, 0) ^ 2
      + max(late, 0) ^ 2 - max(late - rampTime, 0) ^ 2 - max(late - duration + rampTime, 0) ^ 2 + max(late - duration, 0) ^ 2);
    motionEnd = start + duration + shaperDelay;
  end Monitor;

  model CornerMonitor "Measures one carriage of a rounded corner: 20 mm along X, then 20 mm along Y"
    parameter Real start(unit = "s") = 0.002;
    parameter Real distance(unit = "m") = 0.020 "Each leg to the nominal corner";
    parameter Real blend(unit = "m") = 0.0005 "Where the rounding begins and ends, from the nominal corner";
    parameter Real speed(unit = "m/s") = 0.300;
    parameter Real junction(unit = "m/s") = 0.075 "The speed through the rounding";
    parameter Real acceleration(unit = "m/s2") = 10.0;
    parameter Real alongY = 0 "0 for the X carriage, 1 for the Y carriage";
    parameter Real shaperDelay(unit = "s") = 0;
    final parameter Real approachTime(unit = "s") = speed / acceleration
      + (distance - blend - 0.5 * speed ^ 2 / acceleration
         - 0.5 * (speed + junction) * (speed - junction) / acceleration) / speed
      + (speed - junction) / acceleration "Up to speed and down to the junction speed over the leg";
    final parameter Real blendTime(unit = "s") = 2 * blend / junction;
    final parameter Real cornerTime(unit = "s") = 2 * approachTime + blendTime;
    Modelica.Mechanics.Translational.Interfaces.Flange_a flange;
    output Real position(unit = "m");
    output Real elapsed(unit = "s");
    Real reference(unit = "m", start = 0, fixed = true);
    output Real motionEnd(unit = "s");
  protected
    Real now(unit = "s") "Time since the move began";
    Real late(unit = "s") "The same, for the shaper's delayed half";
    Real speedNow(unit = "m/s");
    Real speedLate(unit = "m/s");
  equation
    flange.f = 0;
    position = flange.s;
    elapsed = time;
    now = time - start;
    late = time - start - shaperDelay;
    // Along X: up to speed and down to the junction speed, then a quadratic Bezier through the rounding that slows
    // to zero along X. Along Y the same, mirrored in time.
    speedNow = if alongY < 0.5 then
        (if now < approachTime then max(0, min(min(acceleration * now, speed), junction + acceleration * (approachTime - now)))
         elseif now < approachTime + blendTime then junction * (1 - (now - approachTime) / blendTime)
         else 0)
      else
        (if now < approachTime then 0
         elseif now < approachTime + blendTime then junction * (now - approachTime) / blendTime
         else max(0, min(min(acceleration * (cornerTime - now), speed),
           junction + acceleration * (approachTime - cornerTime + now))));
    speedLate = if alongY < 0.5 then
        (if late < approachTime then max(0, min(min(acceleration * late, speed), junction + acceleration * (approachTime - late)))
         elseif late < approachTime + blendTime then junction * (1 - (late - approachTime) / blendTime)
         else 0)
      else
        (if late < approachTime then 0
         elseif late < approachTime + blendTime then junction * (late - approachTime) / blendTime
         else max(0, min(min(acceleration * (cornerTime - late), speed),
           junction + acceleration * (approachTime - cornerTime + late))));
    der(reference) = 0.5 * (speedNow + speedLate);
    motionEnd = start + cornerTime + shaperDelay;
  end CornerMonitor;
end AxisBench;
