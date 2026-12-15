/*
 * SPDX-FileCopyrightText: 2026 Elan8
 * SPDX-License-Identifier: MIT
 */
package HotendThermalPlant {
  private import ISQ::*;
  private import SI::*;
  private import ScalarValues::*;

  port def TemperatureLink {
    out attribute value : ThermodynamicTemperatureValue;
  }
  port def PowerLink {
    out attribute value : PowerValue;
  }

  part def HotendPlant {
    doc /* The linear heat loss matches the prior 4 W mean at half of the 190 K temperature rise. */
    @Elan8::PhysicalModeling::ModelicaModel {
      className = "HotendBench.Hotend";
      resourceUri = "HotendBench.mo";
    }
    attribute ambientTemperature : ThermodynamicTemperatureValue = 298.15 [K];
    // The lead hotend's thermal mass (HotendSystem::HighFlowHotendArchitecture::thermalMass) and a conductance of
    // 2 FdmPrinter::Reference::hotendLoss / hotendTargetRise. Run42 0.3 reads a plant parameter only as a literal, so
    // the figures are written out here; tests/test_plant_figures.py checks that they are still the model's.
    attribute heatCapacity : HeatCapacityValue = 18 [J / K];
    attribute lossConductance : ThermalConductanceValue = 0.042105263157894736 [W / K];
    attribute failureTime : DurationValue = 14 [s];
    attribute remainingAuthority : Real;
    port sensor : TemperatureLink;
    port heatCommand : ~PowerLink;
  }

  part def HotendControl {
    @Elan8::PhysicalModeling::ModelicaModel {
      className = "HotendBench.Control";
      resourceUri = "HotendBench.mo";
    }
    attribute ambientTemperature : ThermodynamicTemperatureValue = 298.15 [K];
    attribute targetTemperature : ThermodynamicTemperatureValue = 488.15 [K];
    attribute heaterRating : PowerValue = HotendSystem::HighFlowHotendArchitecture::heaterPower;
    port sensor : ~TemperatureLink;
    port heatCommand : PowerLink;
  }

  part def WarmupRig {
    part hotend : HotendPlant;
    part controller : HotendControl;
    connect controller.heatCommand to hotend.heatCommand;
    connect hotend.sensor to controller.sensor;
  }

  part def NominalWarmup :> WarmupRig {
    part :>> hotend { attribute :>> remainingAuthority = 1; }
  }
  part def WeakHeaterWarmup :> WarmupRig {
    part :>> hotend { attribute :>> remainingAuthority = 0.05; }
  }
}
