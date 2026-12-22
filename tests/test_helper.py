"""Run: python3 -m unittest discover tests"""
from pathlib import Path
import subprocess
import sys
import types
import unittest
from unittest import mock

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "plugins/keyboard-layouts"))
import helper

KNOWN = {"fr": "French", "us": "English (US)", "us:dvorak": "Dvorak", "de": "German", "es": "Spanish", "it": "Italian"}


class Save(unittest.TestCase):
    """A stand-in replaces Omarchy's layout code, so no test changes the keyboard."""

    def setUp(self):
        self.selected = ["fr"]
        setup = types.ModuleType("typing_setup")
        setup.keyboard_selection = lambda: self.selected
        setup.keyboard_values = lambda keys: (",".join(key.split(":")[0] for key in keys), "")
        setup.save_keyboard = lambda keys: setattr(self, "selected", keys)
        self.run_command = mock.Mock(return_value=subprocess.CompletedProcess([], 0, "", ""))
        for patch in (mock.patch.dict(sys.modules, typing_setup=setup),
                      mock.patch.object(helper, "catalog", lambda: KNOWN),
                      mock.patch.object(helper, "run", self.run_command)):
            patch.start()
            self.addCleanup(patch.stop)

    def test_stays_on_the_active_layout(self):
        helper.save(["us", "fr", "us"], "fr")
        self.assertEqual(self.selected, ["us", "fr"])
        self.run_command.assert_called_with(["hyprctl", "switchxkblayout", "all", "1"])

    def test_removed_active_layout_falls_back_to_the_first(self):
        helper.save(["us"], "fr")
        self.run_command.assert_called_with(["hyprctl", "switchxkblayout", "all", "0"])

    def test_refuses_unknown_and_too_many(self):
        for keys in (["fr", "nope"], ["fr", "us", "de", "es", "it"]):
            with self.assertRaises(helper.Failure):
                helper.save(keys, "fr")
        self.assertEqual(self.selected, ["fr"])


if __name__ == "__main__":
    unittest.main()
