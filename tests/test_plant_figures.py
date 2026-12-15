# SPDX-FileCopyrightText: 2026 Elan8
# SPDX-License-Identifier: MIT
"""The verification plants state some figures of the design as literals, because Run42 reads a plant parameter only as
a literal. These checks keep them equal to the figures the design and the trade study use, read from the model."""
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "scripts"))
import trade_study as ts  # noqa: E402


class PlantFigures(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.model = ts.Model(ts.export())

    def test_the_hotend_plant_is_the_lead_hotend(self):
        plant = self.model.attributes("HotendThermalPlant::HotendPlant")
        hotend = self.model.attributes("HotendSystem::HighFlowHotendArchitecture")
        reference = self.model.attributes("FdmPrinter::Reference")
        self.assertAlmostEqual(plant["heatCapacity"], hotend["thermalMass"])
        self.assertAlmostEqual(plant["lossConductance"],
                               2 * reference["hotendLoss"] / reference["hotendTargetRise"])

    def test_the_axis_plant_is_the_lead_structure(self):
        structure = self.model.attributes("MotionStructureSystem::CoreXYExtrusionArchitecture")
        hotend = self.model.attributes("HotendSystem::HighFlowHotendArchitecture")
        for plant in ("AxisPlant::BeltAxis", "AxisPlant::ServoAxis"):
            belt = self.model.attributes(f"{plant}::belt")
            carriage = self.model.attributes(f"{plant}::carriage")
            self.assertAlmostEqual(belt["stiffness"], structure["stiffness"], msg=plant)
            self.assertAlmostEqual(carriage["mass"], structure["movingMass"] + hotend["mass"], msg=plant)
