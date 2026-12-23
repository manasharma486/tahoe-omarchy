"""Run launchers against temporary XDG trees and a recording Quickshell stub."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

SOURCE = Path(os.environ.get("TAHOE_TEST_HOME", Path(__file__).resolve().parents[1] / "home"))


class Launchers(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.home = Path(temp.name) / "Sam's [test]+ $demo"
        self.bin = self.home / ".local/bin"
        self.bin.mkdir(parents=True)
        for name in ("desktop-search", "tahoe-menu", "tahoe-shell"):
            shutil.copy2(SOURCE / ".local/bin" / name, self.bin)
        self.log = self.home / "calls"
        qs = self.bin / "qs"
        qs.write_text("""#!/usr/bin/python3 -I
import json, os, sys
with open(os.environ['CALLS'], 'a') as log:
    print(json.dumps([sys.argv[1:], os.getenv('TAHOE_CONFIG_DIR'), os.getenv('TAHOE_VIEW')]), file=log)
if sys.argv[-2:] == ['search', 'close'] and not os.getenv('OPEN'):
    sys.exit(1)
""")
        qs.chmod(0o755)
        self.installed = self.home / ".local/share/tahoe"
        self.custom = self.home / "data elsewhere/tahoe"
        self.config = self.home / "custom config/tahoe"
        self.fallback = self.home / ".config/tahoe"
        self.state = self.home / "state directory"
        self.env = dict(HOME=str(self.home), PATH=f"{self.bin}:/usr/bin",
                        XDG_RUNTIME_DIR=str(self.home), XDG_CONFIG_HOME=str(self.config.parent),
                        XDG_STATE_HOME=str(self.state), XDG_DATA_HOME=str(self.custom.parent),
                        CALLS=str(self.log))

    @staticmethod
    def put(file):
        file.parent.mkdir(parents=True, exist_ok=True)
        file.touch()

    def launch(self, name, *args):
        self.log.write_text("")
        subprocess.run([self.bin / name, *args], env=self.env, check=True, timeout=6)
        return [json.loads(line) for line in self.log.read_text().splitlines()]

    def test_search_toggle_and_menu_handoff(self):
        for base in (self.installed, self.custom):
            self.put(base / "Search.qml")
            self.put(base / "CommandMenu.qml")
            search = str(base / "Search.qml")
            menu = str(base / "CommandMenu.qml")
            calls = self.launch("desktop-search")
            self.assertEqual(calls[0][0], ["-p", menu, "ipc", "call", "commandMenu", "close"])
            self.assertEqual(calls[-1], [["-n", "-p", search], None, "apps"])
            self.env["OPEN"] = "1"
            calls = self.launch("desktop-search")
            self.assertEqual(calls[-1][0], ["-p", search, "ipc", "call", "search", "close"])
            self.assertEqual(len(calls), 2)
            calls = self.launch("tahoe-menu", "open")
            self.assertEqual(calls[0][0][1], search)
            self.assertEqual(calls[-1][0], ["-p", menu, "ipc", "call", "commandMenu", "open"])
            del self.env["OPEN"]

    def check_shell(self, code, prefs):
        args, config, _ = self.launch("tahoe-shell", "ipc", "shell", "ping")[-1]
        self.assertEqual(args, ["-p", str(code), "ipc", "--any-display", "call", "shell", "ping"])
        self.assertEqual(config, str(prefs))
        self.assertTrue((self.state / "tahoe").is_dir())

    def test_shell_roots_and_overrides(self):
        self.put(self.installed / "shell/shell.qml")
        self.check_shell(self.installed / "shell", self.config)
        self.put(self.fallback / "shell-config.json")
        self.config.mkdir(parents=True)
        self.check_shell(self.installed / "shell", self.fallback)
        self.put(self.custom / "shell/shell.qml")
        self.put(self.config / "shell-config.json")
        self.check_shell(self.custom / "shell", self.config)
        self.env.update(TAHOE_SHELL_DIR=str(self.home / "private shell"),
                        TAHOE_CONFIG_DIR=str(self.home / "private config"))
        self.check_shell(self.home / "private shell", self.home / "private config")


if __name__ == "__main__":
    unittest.main()
