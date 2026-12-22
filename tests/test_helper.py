"""Run: python3 -m unittest discover tests"""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import types
import unittest
from unittest import mock

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "quick-switch"))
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


class Nudge(unittest.TestCase):
    def move(self, layout, step):
        """Where the widget is told to go, or None when it stays."""
        with tempfile.TemporaryDirectory() as folder:
            Path(folder, "omarchy").mkdir()
            Path(folder, "omarchy/shell.json").write_text(json.dumps({"bar": {"layout": layout}}))
            done = subprocess.CompletedProcess([], 0, "", "")
            with mock.patch.dict(os.environ, XDG_CONFIG_HOME=folder), \
                    mock.patch.object(helper, "run", return_value=done) as run:
                helper.nudge("me", step)
                return (run.call_args.args[0][4], run.call_args.args[0][6]) if run.called else None

    def test_moves_inside_a_section(self):
        self.assertEqual(self.move({"right": [{"id": "a"}, {"id": "me"}, "b"]}, 1), ("right", "2"))

    def test_continues_in_the_next_section(self):
        layout = {"centerEnd": [{"id": "a"}], "right": [{"id": "me"}]}
        self.assertEqual(self.move(layout, -1), ("centerEnd", "1"))

    def test_stops_at_the_end_of_the_bar(self):
        self.assertIsNone(self.move({"left": [{"id": "me"}]}, -1))

    def test_widget_not_on_the_bar(self):
        with self.assertRaises(helper.Failure):
            self.move({"left": []}, 1)


if __name__ == "__main__":
    unittest.main()
