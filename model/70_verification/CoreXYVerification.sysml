/*
 * SPDX-FileCopyrightText: 2026 Elan8
 * SPDX-License-Identifier: MIT
 *
 * Verification of CoreXY toolpaths (SYS-006, SYS-007, SYS-008) with both motors' closed-loop drive in the firmware.
 * Run42 runs the Cortex-M firmware on LabWired's STM32F407 and the XY stage of CoreXYPlant, and checks the toolhead
 * against the toolpath the bench gives, in X and Y together, at every observation. Each scenario selects one
 * toolpath: straight moves along X, along Y and on both diagonals, and a rounded corner with and without input shaping.
 *
 *   run42 verify model --scenario CoreXYVerification::cornerShaped --out verdicts.json
 */
package CoreXYVerification {
  private import ISQ::*;
  private import SI::*;
  private import ScalarValues::*;
  private import Elan8::PhysicalModeling::*;
  private import Run42Controller::*;
  private import AxisVerification::BenchMonitor;
  private import Elan8::Mechanical::Interconnection::TranslationalMechanicalPort;
  private import AxisVerification::VerificationMethod;
  private import AxisVerification::VerificationMethodKind;

  /* The bench's monitor on a carriage for the rounded corner: 20 mm along X, then 20 mm along Y, through a 0.5 mm
     rounding at 75 mm/s. */
  part def CornerMonitor {
    @ModelicaModel { className = "AxisBench.CornerMonitor"; resourceUri = "AxisBench.mo"; pins = ("carriage=flange"); }
    port carriage : TranslationalMechanicalPort;
    attribute shaperDelay : DurationValue default 0 [s];
    attribute alongY : Real default 0;                  // 0 on the X carriage, 1 on the Y carriage
  }

  /* The XY stage on the test bench, with a monitor on each carriage that gives the toolpath it should follow. One bench
     per toolpath; the shaped ones delay half the move by half a period of 63.5 Hz. */
  part def StraightBench :> CoreXYPlant::XYStage {
    part monitorX : BenchMonitor { attribute :>> shaperDelay = 0.007874015748031496 [s]; }
    part monitorY : BenchMonitor { attribute :>> shaperDelay = 0.007874015748031496 [s]; }
    connect carriageX.sideB to monitorX.carriage;
    connect carriageY.sideB to monitorY.carriage;
  }
  part def DiagonalBench :> StraightBench {
    part :>> monitorX { attribute :>> direction = 0.8; }
    part :>> monitorY { attribute :>> direction = 0.6; }
  }
  part def AlongXBench :> StraightBench {
    part :>> monitorX { attribute :>> direction = 1; }
    part :>> monitorY { attribute :>> direction = 0; }
  }
  part def AlongYBench :> StraightBench {
    part :>> monitorX { attribute :>> direction = 0; }
    part :>> monitorY { attribute :>> direction = 1; }
  }
  part def OppositeBench :> StraightBench {
    part :>> monitorX { attribute :>> direction = 0.8; }
    part :>> monitorY { attribute :>> direction = -0.6; }
  }
  part def CornerBench :> CoreXYPlant::XYStage {
    part monitorX : CornerMonitor { attribute :>> alongY = 0; }
    part monitorY : CornerMonitor { attribute :>> alongY = 1; }
    connect carriageX.sideB to monitorX.carriage;
    connect carriageY.sideB to monitorY.carriage;
  }
  part def ShapedCornerBench :> CornerBench {
    part :>> monitorX { attribute :>> shaperDelay = 0.007874015748031496 [s]; }
    part :>> monitorY { attribute :>> shaperDelay = 0.007874015748031496 [s]; }
  }

  /* The firmware drives both motors' field angle and phase current. The bench observes the toolhead, the toolpath and
     the time in the plant. */
  part def XYController {
    state logic {
      attribute fieldAngleA : AngularMeasureValue = 0 [rad];
      attribute currentCommandA : ElectricCurrentValue = 0 [A];
      attribute fieldAngleB : AngularMeasureValue = 0 [rad];
      attribute currentCommandB : ElectricCurrentValue = 0 [A];
      attribute positionX : LengthValue = 0 [m];
      attribute positionY : LengthValue = 0 [m];
      attribute referenceX : LengthValue = 0 [m];
      attribute referenceY : LengthValue = 0 [m];
      attribute motionEnd : DurationValue = 0 [s];
      attribute elapsed : DurationValue = 0 [s];
      entry;
      then running;
      state running;
    }
  }

  verification trackToolpath {
    doc /* The toolhead follows the selected toolpath, checked in X and Y together at every observation of a 0.3 s run.
         * The bench gives the toolpath; after its motion, that is the end of the path. */
    @VerificationMethod { kind = VerificationMethodKind::test; }
    subject controller : XYController;
    objective {
      verify FdmPrinter::Requirements::'SYS-006';
      verify FdmPrinter::Requirements::'SYS-007';
      verify FdmPrinter::Requirements::'SYS-008';
    }
    action stimulus { accept after 0.3 [s]; }
    // SYS-008: within 0.1 mm of the toolpath, throughout.
    assert constraint tracks {
      (controller.logic.positionX - controller.logic.referenceX) * (controller.logic.positionX - controller.logic.referenceX)
        + (controller.logic.positionY - controller.logic.referenceY) * (controller.logic.positionY - controller.logic.referenceY)
        <= 0.0001 [m] * 0.0001 [m]
    }
    // SYS-006: after the motion, within 0.05 mm of the end of the path.
    assert constraint ringsLittle {
      controller.logic.elapsed < controller.logic.motionEnd or
        (controller.logic.positionX - controller.logic.referenceX) * (controller.logic.positionX - controller.logic.referenceX)
          + (controller.logic.positionY - controller.logic.referenceY) * (controller.logic.positionY - controller.logic.referenceY)
          <= 0.00005 [m] * 0.00005 [m]
    }
    // SYS-007: within 20 um of the end of the path from 50 ms after the end of the motion.
    assert constraint settlesInTime {
      controller.logic.elapsed < controller.logic.motionEnd + 0.05 [s] or
        (controller.logic.positionX - controller.logic.referenceX) * (controller.logic.positionX - controller.logic.referenceX)
          + (controller.logic.positionY - controller.logic.referenceY) * (controller.logic.positionY - controller.logic.referenceY)
          <= 0.00002 [m] * 0.00002 [m]
    }
  }

  /* The run every toolpath shares, and what the bench and the controller exchange. */
  abstract analysis def ToolpathMove :> SimulationScenario {
    subject bench :>> simulatedSystem;
    attribute :>> stopTime = 0.3 [s];
    attribute :>> outputInterval = 50 [micro * s];
    // The same settings as the axis; see AxisVerification.
    attribute :>> solver {
      :>> name = "auto";
      :>> relativeTolerance = 0.000001;
      :>> absoluteTolerance = 0.00000001;
    }
    out encoderA : LengthValue;     // each belt at its motor's pulley, which that motor's encoder measures
    out encoderB : LengthValue;
    @ExternalVariable about encoderA { variableName = "beltA.flange_a.s"; }
    @ExternalVariable about encoderB { variableName = "beltB.flange_a.s"; }
  }

  analysis def diagonal :> ToolpathMove { subject :>> bench : DiagonalBench; }
  analysis def alongX :> ToolpathMove { subject :>> bench : AlongXBench; }
  analysis def alongY :> ToolpathMove { subject :>> bench : AlongYBench; }
  analysis def oppositeDiagonal :> ToolpathMove { subject :>> bench : OppositeBench; }
  analysis def cornerShaped :> ToolpathMove { subject :>> bench : ShapedCornerBench; }
  analysis def cornerUnshaped :> ToolpathMove { subject :>> bench : CornerBench; }

  @SampledController about diagonal, XYController::logic, trackToolpath { samplePeriod = 50 [micro * s]; }
  @SampledController about alongX, XYController::logic, trackToolpath { samplePeriod = 50 [micro * s]; }
  @SampledController about alongY, XYController::logic, trackToolpath { samplePeriod = 50 [micro * s]; }
  @SampledController about oppositeDiagonal, XYController::logic, trackToolpath { samplePeriod = 50 [micro * s]; }
  @SampledController about cornerShaped, XYController::logic, trackToolpath { samplePeriod = 50 [micro * s]; }
  @SampledController about cornerUnshaped, XYController::logic, trackToolpath { samplePeriod = 50 [micro * s]; }
  @LabWiredFirmware about diagonal, XYController::logic {
    imagePath = "../../verification/firmware/corexy-diagonal.elf";
    boardPath = "../../verification/board/stm32f407.yaml";
    peripheralCycles = 16;
  }
  @LabWiredFirmware about alongX, XYController::logic {
    imagePath = "../../verification/firmware/corexy-x.elf";
    boardPath = "../../verification/board/stm32f407.yaml";
    peripheralCycles = 16;
  }
  @LabWiredFirmware about alongY, XYController::logic {
    imagePath = "../../verification/firmware/corexy-y.elf";
    boardPath = "../../verification/board/stm32f407.yaml";
    peripheralCycles = 16;
  }
  @LabWiredFirmware about oppositeDiagonal, XYController::logic {
    imagePath = "../../verification/firmware/corexy-opposite.elf";
    boardPath = "../../verification/board/stm32f407.yaml";
    peripheralCycles = 16;
  }
  @LabWiredFirmware about cornerShaped, XYController::logic {
    imagePath = "../../verification/firmware/corexy-corner-shaped.elf";
    boardPath = "../../verification/board/stm32f407.yaml";
    peripheralCycles = 16;
  }
  @LabWiredFirmware about cornerUnshaped, XYController::logic {
    imagePath = "../../verification/firmware/corexy-corner-unshaped.elf";
    boardPath = "../../verification/board/stm32f407.yaml";
    peripheralCycles = 16;
  }

  // What the controller drives: each motor's field angle and phase current.
  @ControllerOutput about ToolpathMove, XYController::logic::fieldAngleA { unit = rad; }
  @FloatSymbolOutput about ToolpathMove, XYController::logic::fieldAngleA { symbolName = "FIELD_ANGLE_A"; }
  @ExternalVariable about XYController::logic::fieldAngleA { variableName = "motorA_fieldAngle"; }
  @ControllerOutput about ToolpathMove, XYController::logic::currentCommandA { unit = A; }
  @FloatSymbolOutput about ToolpathMove, XYController::logic::currentCommandA { symbolName = "CURRENT_A"; }
  @ExternalVariable about XYController::logic::currentCommandA { variableName = "motorA_currentCommand"; }
  @ControllerOutput about ToolpathMove, XYController::logic::fieldAngleB { unit = rad; }
  @FloatSymbolOutput about ToolpathMove, XYController::logic::fieldAngleB { symbolName = "FIELD_ANGLE_B"; }
  @ExternalVariable about XYController::logic::fieldAngleB { variableName = "motorB_fieldAngle"; }
  @ControllerOutput about ToolpathMove, XYController::logic::currentCommandB { unit = A; }
  @FloatSymbolOutput about ToolpathMove, XYController::logic::currentCommandB { symbolName = "CURRENT_B"; }
  @ExternalVariable about XYController::logic::currentCommandB { variableName = "motorB_currentCommand"; }

  // What the controller reads: the two motors' encoders, as for the axis.
  @ControllerInput about ToolpathMove, ToolpathMove::encoderA { unit = m; }
  @AnalogPadInput about ToolpathMove, ToolpathMove::encoderA { padName = "PA0"; millivoltsPerUnit = 1300000.0; wrap = 0.0025; }
  @ControllerInput about ToolpathMove, ToolpathMove::encoderB { unit = m; }
  @AnalogPadInput about ToolpathMove, ToolpathMove::encoderB { padName = "PA1"; millivoltsPerUnit = 1300000.0; wrap = 0.0025; }

  // What the bench observes in the plant.
  @PlantObservation about ToolpathMove, XYController::logic::positionX { variableName = "monitorX.position"; unit = m; }
  @PlantObservation about ToolpathMove, XYController::logic::positionY { variableName = "monitorY.position"; unit = m; }
  @PlantObservation about ToolpathMove, XYController::logic::referenceX { variableName = "monitorX.reference"; unit = m; }
  @PlantObservation about ToolpathMove, XYController::logic::referenceY { variableName = "monitorY.reference"; unit = m; }
  @PlantObservation about ToolpathMove, XYController::logic::motionEnd { variableName = "monitorX.motionEnd"; unit = s; }
  @PlantObservation about ToolpathMove, XYController::logic::elapsed { variableName = "monitorX.elapsed"; unit = s; }
}
