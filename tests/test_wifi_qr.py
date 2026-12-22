"""Run: python3 -m unittest discover tests"""
import contextlib
import importlib.machinery
import importlib.util
import io
import os
from pathlib import Path
import sys
import tempfile
import unittest

sys.dont_write_bytecode = True
SCRIPT = Path(__file__).resolve().parent.parent / "plugins/wifi-qr/wifi-qr"
loader = importlib.machinery.SourceFileLoader("wifi_qr", str(SCRIPT))
wifi_qr = importlib.util.module_from_spec(importlib.util.spec_from_loader("wifi_qr", loader))
loader.exec_module(wifi_qr)

SECRET = "hunter2;x"


class Parse(unittest.TestCase):
    def test_escapes(self):
        fields = wifi_qr.parse_wifi_qr(r"WIFI:T:WPA;S:My\;Net;P:a\:b\\c\,d;H:true;;")
        self.assertEqual(fields, {"T": "WPA", "S": "My;Net", "P": r"a:b\c,d", "H": "true"})

    def test_other_codes(self):
        self.assertIsNone(wifi_qr.parse_wifi_qr("https://example.com"))

    def test_picks_the_wifi_code(self):
        self.assertEqual(wifi_qr.pick_wifi("https://example.com\nWIFI:T:WPA;;\nWIFI:S:cafe;;\n"), {"S": "cafe"})
        self.assertIsNone(wifi_qr.pick_wifi("hello\n"))


class Join(unittest.TestCase):
    """Stand-in commands record each call, so no test changes the network."""

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder = Path(folder.name)
        self.stub("omarchy-network-wifi", '''
if [[ $1 == status ]]; then echo '{"uuid": "abc"}'; exit; fi
printf '%s\\n' "$@" >"$LOG/args"; cat >"$LOG/stdin"
echo "bad key hunter2;x" >&2; exit "$CODE"''')
        self.stub("notify-send", 'printf "%s\\n" "$@" >>"$LOG/notes"')
        self.stub("nmcli", 'printf "%s\\n" "$*" >>"$LOG/nmcli"')
        before = dict(os.environ)
        self.addCleanup(lambda: (os.environ.clear(), os.environ.update(before)))
        os.environ.update(PATH=f"{self.folder}:{os.environ['PATH']}", LOG=str(self.folder), CODE="0")

    def stub(self, name, body):
        path = self.folder / name
        path.write_text(f"#!/bin/bash\n{body}\n")
        path.chmod(0o755)

    def log(self, name):
        return (self.folder / name).read_text()

    def join(self, **fields):
        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            try:
                wifi_qr.join(fields)
                code = 0
            except SystemExit as stop:
                code = stop.code
        self.assertNotIn(SECRET, out.getvalue() + err.getvalue() + self.log("notes"))
        return code

    def test_password_only_reaches_stdin(self):
        self.assertEqual(self.join(S="-<b>x", P=SECRET, T="WPA", H="true"), 0)
        self.assertEqual(self.log("args").splitlines(), ["connect", "--hidden", "--password-stdin", "--", "-<b>x"])
        self.assertEqual(self.log("stdin"), SECRET + "\n")
        self.assertNotIn("<", self.log("notes"))

    def test_autoconnect_is_turned_on(self):
        self.join(S="cafe", P=SECRET, T="WPA")
        self.assertIn("connection modify uuid abc connection.autoconnect yes", self.log("nmcli"))

    def test_open_network(self):
        self.assertEqual(self.join(S="open", T="nopass"), 0)
        self.assertEqual(self.log("args").splitlines(), ["connect", "--", "open"])
        self.assertEqual(self.log("stdin"), "")

    def test_failure_hides_the_password(self):
        os.environ["CODE"] = "1"
        self.assertEqual(self.join(S="cafe", P=SECRET, T="WPA"), 1)

    def test_enterprise_network_is_refused(self):
        self.assertEqual(self.join(S="eduroam", T="WPA2-EAP", E="PEAP"), 1)
        self.assertFalse((self.folder / "args").exists())


if __name__ == "__main__":
    unittest.main()
