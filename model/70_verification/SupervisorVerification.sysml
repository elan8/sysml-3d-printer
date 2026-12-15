/*
 * SPDX-FileCopyrightText: 2026 Elan8
 * SPDX-License-Identifier: MIT
 */
package SupervisorVerification {
  private import SI::*;
  private import VerificationCases::PassIf;
  private import VerificationCases::VerdictKind;
  private import PrinterInterfaces::*;
  private import PrinterSoftware::JobSupervisor;
  private import PrinterSupervisionRequirements::*;

  enum def VerificationMethodKind { test; }
  metadata def VerificationMethod { attribute kind : VerificationMethodKind; }

  verification completesPrint {
    @VerificationMethod { kind = VerificationMethodKind::test; }
    subject supervisor : JobSupervisor;
    objective { verify PrintInterlocks; }
    action stimulus {
      send new StartPrint() to supervisor;
      then send new AtPrintTemperature() to supervisor;
      then send new HomingComplete() to supervisor;
      then send new ToolpathComplete() to supervisor;
      then send new CooldownComplete() to supervisor;
    }
    // completedWithOutputsOff: checked when the stimulus is over, as the case's returned verdict.
    then action evaluate {
      out verdict : VerdictKind = PassIf(
        supervisor.job.phase == JobPhase::complete
          and supervisor.job.motionRequest == MotionMode::stop
          and supervisor.job.heatPermitted == false
      );
    }
    return verdict : VerdictKind = evaluate.verdict;
  }

  verification heaterFaultDuringPrint {
    @VerificationMethod { kind = VerificationMethodKind::test; }
    subject supervisor : JobSupervisor;
    objective { verify ReportedFaultResponse; }
    action stimulus {
      send new StartPrint() to supervisor;
      then send new HomingComplete() to supervisor;
      then send new AtPrintTemperature() to supervisor;
      then accept after 2 [s];
      then send new HeaterFault() to supervisor;
    }
    // faultsWithOutputsInhibited: checked when the stimulus is over, as the case's returned verdict.
    then action evaluate {
      out verdict : VerdictKind = PassIf(
        supervisor.job.phase == JobPhase::fault
          and supervisor.job.motionRequest == MotionMode::stop
          and supervisor.job.heatPermitted == false
      );
    }
    return verdict : VerdictKind = evaluate.verdict;
  }

  verification waitsForTemperature {
    @VerificationMethod { kind = VerificationMethodKind::test; }
    subject supervisor : JobSupervisor;
    objective { verify PrintInterlocks; }
    action stimulus {
      send new StartPrint() to supervisor;
      then send new HomingComplete() to supervisor;
    }
    // preheatsWithoutRunningToolpath: checked when the stimulus is over, as the case's returned verdict.
    then action evaluate {
      out verdict : VerdictKind = PassIf(
        supervisor.job.phase == JobPhase::preparing
          and supervisor.job.motionRequest == MotionMode::stop
          and supervisor.job.heatPermitted
      );
    }
    return verdict : VerdictKind = evaluate.verdict;
  }

  verification waitsForHoming {
    @VerificationMethod { kind = VerificationMethodKind::test; }
    subject supervisor : JobSupervisor;
    objective { verify PrintInterlocks; }
    action stimulus {
      send new StartPrint() to supervisor;
      then send new AtPrintTemperature() to supervisor;
    }
    // staysInHoming: checked when the stimulus is over, as the case's returned verdict.
    then action evaluate {
      out verdict : VerdictKind = PassIf(
        supervisor.job.phase == JobPhase::preparing
          and supervisor.job.motionRequest == MotionMode::home
      );
    }
    return verdict : VerdictKind = evaluate.verdict;
  }

  verification waitsForMotionHold {
    @VerificationMethod { kind = VerificationMethodKind::test; }
    subject supervisor : JobSupervisor;
    objective { verify PrintInterlocks; }
    action stimulus {
      send new StartPrint() to supervisor;
      then send new HomingComplete() to supervisor;
      then send new AtPrintTemperature() to supervisor;
      then send new PausePrint() to supervisor;
      then send new ResumePrint() to supervisor;
    }
    // holdsUntilMotionAcknowledges: checked when the stimulus is over, as the case's returned verdict.
    then action evaluate {
      out verdict : VerdictKind = PassIf(
        supervisor.job.phase == JobPhase::pausing and supervisor.job.motionRequest == MotionMode::hold
      );
    }
    return verdict : VerdictKind = evaluate.verdict;
  }

  verification temperatureLossBlocksResume {
    @VerificationMethod { kind = VerificationMethodKind::test; }
    subject supervisor : JobSupervisor;
    objective { verify PrintInterlocks; }
    action stimulus {
      send new StartPrint() to supervisor;
      then send new HomingComplete() to supervisor;
      then send new AtPrintTemperature() to supervisor;
      then send new TemperatureNotReady() to supervisor;
      then send new MotionHeld() to supervisor;
      then send new ResumePrint() to supervisor;
    }
    // remainsPaused: checked when the stimulus is over, as the case's returned verdict.
    then action evaluate {
      out verdict : VerdictKind = PassIf(
        supervisor.job.phase == JobPhase::paused and supervisor.job.motionRequest == MotionMode::hold
      );
    }
    return verdict : VerdictKind = evaluate.verdict;
  }

  verification resumesAfterTemperatureReturns {
    @VerificationMethod { kind = VerificationMethodKind::test; }
    subject supervisor : JobSupervisor;
    objective { verify PrintInterlocks; }
    action stimulus {
      send new StartPrint() to supervisor;
      then send new HomingComplete() to supervisor;
      then send new AtPrintTemperature() to supervisor;
      then send new TemperatureNotReady() to supervisor;
      then send new AtPrintTemperature() to supervisor;
      then send new MotionHeld() to supervisor;
      then send new ResumePrint() to supervisor;
    }
    // resumesToolpath: checked when the stimulus is over, as the case's returned verdict.
    then action evaluate {
      out verdict : VerdictKind = PassIf(
        supervisor.job.phase == JobPhase::printing and supervisor.job.motionRequest == MotionMode::runToolpath
      );
    }
    return verdict : VerdictKind = evaluate.verdict;
  }

  verification cancelWaitsForMotionStop {
    @VerificationMethod { kind = VerificationMethodKind::test; }
    subject supervisor : JobSupervisor;
    objective { verify PrintInterlocks; }
    action stimulus {
      send new StartPrint() to supervisor;
      then send new CancelPrint() to supervisor;
      then send new CooldownComplete() to supervisor;
    }
    // stillCoolingUntilStopConfirmation: checked when the stimulus is over, as the case's returned verdict.
    then action evaluate {
      out verdict : VerdictKind = PassIf(
        supervisor.job.phase == JobPhase::cooling
          and supervisor.job.motionRequest == MotionMode::stop
          and supervisor.job.heatPermitted == false
      );
    }
    return verdict : VerdictKind = evaluate.verdict;
  }

  verification completedToolpathWaitsForCooldown {
    @VerificationMethod { kind = VerificationMethodKind::test; }
    subject supervisor : JobSupervisor;
    objective { verify PrintInterlocks; }
    action stimulus {
      send new StartPrint() to supervisor;
      then send new HomingComplete() to supervisor;
      then send new AtPrintTemperature() to supervisor;
      then send new ToolpathComplete() to supervisor;
    }
    // coolsBeforeReportingCompletion: checked when the stimulus is over, as the case's returned verdict.
    then action evaluate {
      out verdict : VerdictKind = PassIf(
        supervisor.job.phase == JobPhase::cooling
          and supervisor.job.motionRequest == MotionMode::stop
          and supervisor.job.heatPermitted == false
      );
    }
    return verdict : VerdictKind = evaluate.verdict;
  }

  verification reportsCancellationAfterStopAndCooldown {
    @VerificationMethod { kind = VerificationMethodKind::test; }
    subject supervisor : JobSupervisor;
    objective { verify PrintInterlocks; }
    action stimulus {
      send new StartPrint() to supervisor;
      then send new HomingComplete() to supervisor;
      then send new AtPrintTemperature() to supervisor;
      then send new CancelPrint() to supervisor;
      then send new MotionStopped() to supervisor;
      then send new CooldownComplete() to supervisor;
    }
    // cancelledWithOutputsOff: checked when the stimulus is over, as the case's returned verdict.
    then action evaluate {
      out verdict : VerdictKind = PassIf(
        supervisor.job.phase == JobPhase::cancelled
          and supervisor.job.motionRequest == MotionMode::stop
          and supervisor.job.heatPermitted == false
      );
    }
    return verdict : VerdictKind = evaluate.verdict;
  }

  verification newFaultInvalidatesRecovery {
    @VerificationMethod { kind = VerificationMethodKind::test; }
    subject supervisor : JobSupervisor;
    objective { verify ReportedFaultResponse; }
    action stimulus {
      send new StartPrint() to supervisor;
      then send new HeaterFault() to supervisor;
      then send new RecoveryConfirmed() to supervisor;
      then send new HeaterFault() to supervisor;
      then send new ResetFault() to supervisor;
      then send new StartPrint() to supervisor;
    }
    // faultStaysLatched: checked when the stimulus is over, as the case's returned verdict.
    then action evaluate {
      out verdict : VerdictKind = PassIf(
        supervisor.job.phase == JobPhase::fault
          and supervisor.job.motionRequest == MotionMode::stop
          and supervisor.job.heatPermitted == false
      );
    }
    return verdict : VerdictKind = evaluate.verdict;
  }

  verification resetRequiresOperatorAction {
    @VerificationMethod { kind = VerificationMethodKind::test; }
    subject supervisor : JobSupervisor;
    objective { verify ReportedFaultResponse; }
    action stimulus {
      send new StartPrint() to supervisor;
      then send new HeaterFault() to supervisor;
      then send new RecoveryConfirmed() to supervisor;
      then send new StartPrint() to supervisor;
    }
    // staysStoppedAfterRecoveryConfirmation: checked when the stimulus is over, as the case's returned verdict.
    then action evaluate {
      out verdict : VerdictKind = PassIf(
        supervisor.job.phase == JobPhase::fault
          and supervisor.job.motionRequest == MotionMode::stop
          and supervisor.job.heatPermitted == false
      );
    }
    return verdict : VerdictKind = evaluate.verdict;
  }

  verification acceptsNewPrintAfterConfirmedReset {
    @VerificationMethod { kind = VerificationMethodKind::test; }
    subject supervisor : JobSupervisor;
    objective { verify ReportedFaultResponse; }
    action stimulus {
      send new StartPrint() to supervisor;
      then send new HeaterFault() to supervisor;
      then send new RecoveryConfirmed() to supervisor;
      then send new ResetFault() to supervisor;
      then send new StartPrint() to supervisor;
    }
    // acceptsANewJob: checked when the stimulus is over, as the case's returned verdict.
    then action evaluate {
      out verdict : VerdictKind = PassIf(
        supervisor.job.phase == JobPhase::preparing
          and supervisor.job.motionRequest == MotionMode::home
          and supervisor.job.heatPermitted
      );
    }
    return verdict : VerdictKind = evaluate.verdict;
  }
}
