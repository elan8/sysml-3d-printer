/*
 * SPDX-FileCopyrightText: 2026 Elan8
 * SPDX-License-Identifier: MIT
 *
 * Verification of one axis (SYS-006, SYS-007, SYS-008) with the motion controller's firmware in the loop. Run42 runs
 * the Cortex-M firmware in firmware/motion-controller on LabWired's STM32F407 and the axis plant in AxisPlant, and
 * evaluates the case's assertions at every observation of the run. Each scenario below selects one controller: a drive
 * (an open-loop stepper, a closed-loop stepper or a brushless servo) and a move (trapezoidal or input-shaped). The
 * wiring between the firmware and the plant is in the model: the sampled controller interface of the domain library
 * says what the controller reads and drives, and the Run42 LabWired mappings say on which pins and symbols.
 *
 * The test bench, not the firmware, says where the carriage should be: its monitor computes the toolpath the firmware is
 * meant to play and when its motion ends, from the move's parameters. The firmware is the device under test.
 *
 *   run42 verify model --scenario AxisVerification::closedShaped --case AxisVerification::stepperMoveTest
 */
package AxisVerification {
  private import ScalarValues::*;
  private import ISQ::*;
  private import SI::*;
  private import Elan8::PhysicalModeling::*;
  private import Run42Controller::*;

  enum def VerificationMethodKind { test; }
  metadata def VerificationMethod { attribute kind : VerificationMethodKind; }

  /* The bench's monitor on a carriage: its position, the plant's time, and the reference toolpath of a straight 20 mm
     move at 300 mm/s and 10,000 mm/s^2 starting at 2 ms, through an input shaper with the given delay. It applies no
     force. */
  part def BenchMonitor {
    @ModelicaModel { className = "AxisBench.Monitor"; resourceUri = "AxisBench.mo"; pins = ("carriage=flange"); }
    port carriage : Elan8::Mechanical::Interconnection::TranslationalMechanicalPort;
    attribute shaperDelay : DurationValue default 0 [s];   // half a period of the resonance the shaper is tuned to
    attribute direction : Real default 1;                 // the share of the move along this carriage
  }

  /* The axis on the test bench: the plant with the monitor on the carriage's free side. One bench per toolpath; the
     controller sees only its encoder and currents. */
  part def StepperBench :> AxisPlant::BeltAxis {
    part monitor : BenchMonitor;
    connect carriage.sideB to monitor.carriage;
  }
  part def StepperBench6208 :> StepperBench { part :>> monitor { attribute :>> shaperDelay = 0.008054123711340207 [s]; } }
  part def StepperBench6902 :> StepperBench { part :>> monitor { attribute :>> shaperDelay = 0.0072442770211532895 [s]; } }
  part def StepperBench6350 :> StepperBench { part :>> monitor { attribute :>> shaperDelay = 0.007874015748031496 [s]; } }
  part def ServoBench :> AxisPlant::ServoAxis {
    part monitor : BenchMonitor;
    connect carriage.sideB to monitor.carriage;
  }
  part def ServoBench6150 :> ServoBench { part :>> monitor { attribute :>> shaperDelay = 0.008130081300813009 [s]; } }

  /* A stepper drive: the firmware sets the field angle and the phase current. The bench observes the carriage, the
     reference toolpath and the time in the plant. */
  part def StepperController {
    state logic {
      attribute fieldAngle : AngularMeasureValue = 0 [rad];
      attribute currentCommand : ElectricCurrentValue = 0 [A];
      attribute position : LengthValue = 0 [m];
      attribute reference : LengthValue = 0 [m];
      attribute motionEnd : DurationValue = 0 [s];
      attribute elapsed : DurationValue = 0 [s];
      entry;
      then running;
      state running;
    }
  }
  /* A servo drive: the firmware sets the stator voltages in the rotor frame. */
  part def ServoController {
    state logic {
      attribute voltageD : ElectricPotentialValue = 0 [V];
      attribute voltageQ : ElectricPotentialValue = 0 [V];
      attribute position : LengthValue = 0 [m];
      attribute reference : LengthValue = 0 [m];
      attribute motionEnd : DurationValue = 0 [s];
      attribute elapsed : DurationValue = 0 [s];
      entry;
      then running;
      state running;
    }
  }

  /* The move and its checks. The stepper and servo cases are the same test, checked at every observation of a 0.3 s
     run, every 50 us. They differ only in the drive of their subject, because a controller has to supply every
     attribute of its state. */
  verification stepperMoveTest {
    doc /* The move on a stepper axis. Select a controller with one of the stepper scenarios of this package. */
    @VerificationMethod { kind = VerificationMethodKind::test; }
    subject controller : StepperController;
    objective {
      verify FdmPrinter::Requirements::'SYS-006';
      verify FdmPrinter::Requirements::'SYS-007';
      verify FdmPrinter::Requirements::'SYS-008';
    }
    action stimulus { accept after 0.3 [s]; }
    // SYS-008: within 0.1 mm of the toolpath, throughout.
    assert constraint tracks {
      controller.logic.position - controller.logic.reference <= 0.0001 [m] and
        controller.logic.reference - controller.logic.position <= 0.0001 [m]
    }
    // SYS-006: after the motion, a residual vibration of at most 0.05 mm about the end of the toolpath.
    assert constraint ringsLittle {
      controller.logic.elapsed < controller.logic.motionEnd or
        (controller.logic.position - controller.logic.reference <= 0.00005 [m] and
          controller.logic.reference - controller.logic.position <= 0.00005 [m])
    }
    // SYS-007: within 20 um of the end of the toolpath from 50 ms after the end of the motion.
    assert constraint settlesInTime {
      controller.logic.elapsed < controller.logic.motionEnd + 0.05 [s] or
        (controller.logic.position - controller.logic.reference <= 0.00002 [m] and
          controller.logic.reference - controller.logic.position <= 0.00002 [m])
    }
  }
  verification servoMoveTest {
    doc /* The move on a servo axis. Select a controller with one of the servo scenarios of this package. */
    @VerificationMethod { kind = VerificationMethodKind::test; }
    subject controller : ServoController;
    objective {
      verify FdmPrinter::Requirements::'SYS-006';
      verify FdmPrinter::Requirements::'SYS-007';
      verify FdmPrinter::Requirements::'SYS-008';
    }
    action stimulus { accept after 0.3 [s]; }
    assert constraint tracks {
      controller.logic.position - controller.logic.reference <= 0.0001 [m] and
        controller.logic.reference - controller.logic.position <= 0.0001 [m]
    }
    assert constraint ringsLittle {
      controller.logic.elapsed < controller.logic.motionEnd or
        (controller.logic.position - controller.logic.reference <= 0.00005 [m] and
          controller.logic.reference - controller.logic.position <= 0.00005 [m])
    }
    assert constraint settlesInTime {
      controller.logic.elapsed < controller.logic.motionEnd + 0.05 [s] or
        (controller.logic.position - controller.logic.reference <= 0.00002 [m] and
          controller.logic.reference - controller.logic.position <= 0.00002 [m])
    }
  }

  /* The run every controller shares: 0.3 s, observed every 50 us, and the solver settings. */
  abstract analysis def AxisMove :> SimulationScenario {
    subject bench :>> simulatedSystem;
    attribute :>> stopTime = 0.3 [s];
    attribute :>> outputInterval = 50 [micro * s];
    // An absolute tolerance of 10 nm is three orders of magnitude below the 20 um the checks resolve.
    // docs/axis-verification.md compares these settings with a tighter reference run.
    attribute :>> solver {
      :>> name = "auto";
      :>> relativeTolerance = 0.000001;
      :>> absoluteTolerance = 0.00000001;
    }
  }
  abstract analysis def StepperMove :> AxisMove {
    subject stepperBench : StepperBench :>> bench;
    out encoder : LengthValue;      // the belt at the pulley, which the motor's encoder measures
    @ExternalVariable about encoder { variableName = "belt.flange_a.s"; }
  }
  abstract analysis def ServoMove :> AxisMove {
    subject servoBench : ServoBench :>> bench;
    out encoder : LengthValue;
    out currentD : ElectricCurrentValue;
    out currentQ : ElectricCurrentValue;
    @ExternalVariable about encoder { variableName = "belt.flange_a.s"; }
    @ExternalVariable about currentD { variableName = "motor.id"; }
    @ExternalVariable about currentQ { variableName = "motor.iq"; }
  }

  // One scenario per controller: the bench with the toolpath it should play, and the firmware that plays it.
  analysis def openTrapezoid :> StepperMove;
  analysis def openShaped :> StepperMove { subject :>> stepperBench : StepperBench6208; }
  analysis def openMistuned :> StepperMove { subject :>> stepperBench : StepperBench6902; }
  analysis def closedTrapezoid :> StepperMove;
  analysis def closedShaped :> StepperMove { subject :>> stepperBench : StepperBench6350; }
  analysis def servoTrapezoid :> ServoMove;
  analysis def servoShaped :> ServoMove { subject :>> servoBench : ServoBench6150; }

  // Which firmware each scenario runs, sampled every 50 us like the firmware's control period.
  @SampledController about openTrapezoid, StepperController::logic, stepperMoveTest { samplePeriod = 50 [micro * s]; }
  @SampledController about openShaped, StepperController::logic, stepperMoveTest { samplePeriod = 50 [micro * s]; }
  @SampledController about openMistuned, StepperController::logic, stepperMoveTest { samplePeriod = 50 [micro * s]; }
  @SampledController about closedTrapezoid, StepperController::logic, stepperMoveTest { samplePeriod = 50 [micro * s]; }
  @SampledController about closedShaped, StepperController::logic, stepperMoveTest { samplePeriod = 50 [micro * s]; }
  @SampledController about servoTrapezoid, ServoController::logic, servoMoveTest { samplePeriod = 50 [micro * s]; }
  @SampledController about servoShaped, ServoController::logic, servoMoveTest { samplePeriod = 50 [micro * s]; }
  @LabWiredFirmware about openTrapezoid, StepperController::logic {
    imagePath = "../../verification/firmware/axis-open-trapezoid.elf";
    boardPath = "../../verification/board/stm32f407.yaml";
    peripheralCycles = 16;
  }
  @LabWiredFirmware about openShaped, StepperController::logic {
    imagePath = "../../verification/firmware/axis-open-shaped.elf";
    boardPath = "../../verification/board/stm32f407.yaml";
    peripheralCycles = 16;
  }
  @LabWiredFirmware about openMistuned, StepperController::logic {
    imagePath = "../../verification/firmware/axis-open-mistuned.elf";
    boardPath = "../../verification/board/stm32f407.yaml";
    peripheralCycles = 16;
  }
  @LabWiredFirmware about closedTrapezoid, StepperController::logic {
    imagePath = "../../verification/firmware/axis-closed-trapezoid.elf";
    boardPath = "../../verification/board/stm32f407.yaml";
    peripheralCycles = 16;
  }
  @LabWiredFirmware about closedShaped, StepperController::logic {
    imagePath = "../../verification/firmware/axis-closed-shaped.elf";
    boardPath = "../../verification/board/stm32f407.yaml";
    peripheralCycles = 16;
  }
  @LabWiredFirmware about servoTrapezoid, ServoController::logic {
    imagePath = "../../verification/firmware/axis-servo-trapezoid.elf";
    boardPath = "../../verification/board/stm32f407.yaml";
    peripheralCycles = 16;
  }
  @LabWiredFirmware about servoShaped, ServoController::logic {
    imagePath = "../../verification/firmware/axis-servo-shaped.elf";
    boardPath = "../../verification/board/stm32f407.yaml";
    peripheralCycles = 16;
  }

  // What the controller drives. A stepper takes a field angle and a phase current, a servo two stator voltages.
  @ControllerOutput about StepperMove, StepperController::logic::fieldAngle { unit = rad; }
  @FloatSymbolOutput about StepperMove, StepperController::logic::fieldAngle { symbolName = "FIELD_ANGLE_A"; }
  @ExternalVariable about StepperController::logic::fieldAngle { variableName = "fieldAngle"; }
  @ControllerOutput about StepperMove, StepperController::logic::currentCommand { unit = A; }
  @FloatSymbolOutput about StepperMove, StepperController::logic::currentCommand { symbolName = "CURRENT_A"; }
  @ExternalVariable about StepperController::logic::currentCommand { variableName = "currentCommand"; }
  @ControllerOutput about ServoMove, ServoController::logic::voltageD { unit = V; }
  @FloatSymbolOutput about ServoMove, ServoController::logic::voltageD { symbolName = "VOLTAGE_D"; }
  @ExternalVariable about ServoController::logic::voltageD { variableName = "vd"; }
  @ControllerOutput about ServoMove, ServoController::logic::voltageQ { unit = V; }
  @FloatSymbolOutput about ServoMove, ServoController::logic::voltageQ { symbolName = "VOLTAGE_Q"; }
  @ExternalVariable about ServoController::logic::voltageQ { variableName = "vq"; }

  // What the controller reads: its encoder, a magnetic ring of 16 periods per motor revolution (2.5 mm of belt each)
  // read as one 12-bit voltage per period, and for the servo the d and q currents at 250 mV/A around 1.65 V.
  @ControllerInput about StepperMove, StepperMove::encoder { unit = m; }
  @AnalogPadInput about StepperMove, StepperMove::encoder { padName = "PA0"; millivoltsPerUnit = 1300000.0; wrap = 0.0025; }
  @ControllerInput about ServoMove, ServoMove::encoder { unit = m; }
  @AnalogPadInput about ServoMove, ServoMove::encoder { padName = "PA0"; millivoltsPerUnit = 1300000.0; wrap = 0.0025; }
  @ControllerInput about ServoMove, ServoMove::currentD { unit = A; }
  @AnalogPadInput about ServoMove, ServoMove::currentD { padName = "PA1"; millivoltsPerUnit = 250.0; offsetMillivolts = 1650.0; }
  @ControllerInput about ServoMove, ServoMove::currentQ { unit = A; }
  @AnalogPadInput about ServoMove, ServoMove::currentQ { padName = "PA2"; millivoltsPerUnit = 250.0; offsetMillivolts = 1650.0; }

  // What the bench observes in the plant, independently of the firmware.
  @PlantObservation about StepperMove, StepperController::logic::position { variableName = "monitor.position"; unit = m; }
  @PlantObservation about StepperMove, StepperController::logic::reference { variableName = "monitor.reference"; unit = m; }
  @PlantObservation about StepperMove, StepperController::logic::motionEnd { variableName = "monitor.motionEnd"; unit = s; }
  @PlantObservation about StepperMove, StepperController::logic::elapsed { variableName = "monitor.elapsed"; unit = s; }
  @PlantObservation about ServoMove, ServoController::logic::position { variableName = "monitor.position"; unit = m; }
  @PlantObservation about ServoMove, ServoController::logic::reference { variableName = "monitor.reference"; unit = m; }
  @PlantObservation about ServoMove, ServoController::logic::motionEnd { variableName = "monitor.motionEnd"; unit = s; }
  @PlantObservation about ServoMove, ServoController::logic::elapsed { variableName = "monitor.elapsed"; unit = s; }
}
