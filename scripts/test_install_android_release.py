#!/usr/bin/env python3
"""install_android_release 选设备。"""
from __future__ import annotations

import importlib.util
import unittest
from pathlib import Path

spec = importlib.util.spec_from_file_location(
    "install_android_release",
    Path(__file__).resolve().parent / "install_android_release.py",
)
m = importlib.util.module_from_spec(spec)
assert spec.loader is not None
spec.loader.exec_module(m)


class ParseDevicesTest(unittest.TestCase):
    def test_skips_header(self) -> None:
        text = "List of devices attached\nemulator-5554\tdevice\n"
        self.assertEqual(m.parse_adb_devices(text), [("emulator-5554", "device")])

    def test_bad_line_dies(self) -> None:
        with self.assertRaises(SystemExit):
            m.parse_adb_devices("List of devices attached\nonlyone\n")


class ResolveTargetTest(unittest.TestCase):
    def test_one_device(self) -> None:
        self.assertEqual(m.resolve_target([("R58", "device")], None), "R58")

    def test_several_need_a_choice(self) -> None:
        rows = [("A", "device"), ("B", "device")]
        self.assertIsNone(m.resolve_target(rows, None))

    def test_choice_is_honored(self) -> None:
        rows = [("A", "device"), ("emulator-5554", "device")]
        self.assertEqual(m.resolve_target(rows, "emulator-5554"), "emulator-5554")

    def test_choice_offline_dies(self) -> None:
        with self.assertRaises(SystemExit) as raised:
            m.resolve_target([("A", "device")], "没连上")
        self.assertIn("不在线", str(raised.exception.code))

    def test_unauthorized(self) -> None:
        with self.assertRaises(SystemExit) as raised:
            m.resolve_target([("R58", "unauthorized")], None)
        self.assertIn("没授权", str(raised.exception.code))

    def test_offline(self) -> None:
        with self.assertRaises(SystemExit) as raised:
            m.resolve_target([("R58", "offline")], None)
        self.assertIn("离线", str(raised.exception.code))

    def test_nothing(self) -> None:
        with self.assertRaises(SystemExit) as raised:
            m.resolve_target([], None)
        self.assertIn("没有可装的设备", str(raised.exception.code))

    def test_offline_is_not_a_choice(self) -> None:
        rows = [("A", "device"), ("B", "offline")]
        self.assertEqual(m.resolve_target(rows, None), "A")


class ChoicePromptTest(unittest.TestCase):
    def test_parse_choice(self) -> None:
        self.assertEqual(m.parse_choice("2", 2), 1)
        self.assertEqual(m.parse_choice(" 1 ", 2), 0)
        self.assertIsNone(m.parse_choice("3", 2))
        self.assertIsNone(m.parse_choice("x", 2))
        self.assertIsNone(m.parse_choice("", 2))

    def test_format_choices_names_phones(self) -> None:
        text = m.format_choices([("R5C1", "vivo X200 Ultra"), ("R5C2", "vivo X200 Pro")])
        self.assertIn("1. vivo X200 Ultra  R5C1", text)
        self.assertIn("2. vivo X200 Pro  R5C2", text)

    def test_format_choices_serial_only_once(self) -> None:
        text = m.format_choices([("emulator-5554", "emulator-5554")])
        self.assertIn("1. emulator-5554", text)
        self.assertNotIn("emulator-5554  emulator-5554", text)

    def test_requested_serial_argv_wins(self) -> None:
        self.assertEqual(m.requested_serial(["prog", "Ultra"], "Pro"), "Ultra")
        self.assertEqual(m.requested_serial(["prog"], "Pro"), "Pro")
        self.assertIsNone(m.requested_serial(["prog"], None))
        self.assertIsNone(m.requested_serial(["prog"], "  "))

    def test_requested_serial_one_only(self) -> None:
        with self.assertRaises(SystemExit):
            m.requested_serial(["prog", "A", "B"], None)


class LabelTest(unittest.TestCase):
    def test_vivo_market_name_wins(self) -> None:
        self.assertEqual(
            m.label_from_props("R58", ["vivo X200 Ultra", "V2309A"], ""),
            "vivo X200 Ultra",
        )

    def test_falls_back_to_model(self) -> None:
        self.assertEqual(m.label_from_props("R58", ["", "", "V2309A"], ""), "V2309A")

    def test_emulator_uses_avd_name(self) -> None:
        self.assertEqual(m.label_from_props("emulator-5554", ["sdk"], "Medium_Phone"), "Medium_Phone")

    def test_unnamed_emulator_uses_serial(self) -> None:
        self.assertEqual(m.label_from_props("emulator-5554", [], ""), "emulator-5554")


if __name__ == "__main__":
    unittest.main()
