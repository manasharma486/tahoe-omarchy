"""Test ShellConfig with real JsonAdapter reads and writes in a disposable home."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

HOME = Path(os.environ.get("TAHOE_TEST_HOME", Path(__file__).resolve().parents[1] / "home"))
SHELL = Path(os.environ.get("TAHOE_SHELL_DIR", HOME / ".local/share/tahoe/shell"))

PROBE = r"""
import QtQuick
import Quickshell
import Quickshell.Io
import qs.services
ShellRoot {
    FileView {
        id: editor
        path: ShellConfig.filePath
        printErrors: false
        atomicWrites: true
        function replaceWith(value) { setText(value); waitForJob() }
    }
    Timer {
        interval: 350
        running: true
        repeat: true
        property int step: 0
        onTriggered: {
            function save() { return ShellConfig.saveLocation("Test", "1,2", false) }
            function change() {
                ShellConfig.options.desktop.showIcons = !ShellConfig.options.desktop.showIcons
            }
            function read() { editor.reload(); editor.waitForJob(); return editor.text() }
            function repair() {
                editor.replaceWith('{"desktop":{"screen":"TEST-1","showIcons":false}}')
            }
            switch (step++) {
            case 0:
                console.log("boot", ShellConfig.ready, save())
                change()
                break
            case 1:
                console.log("untouched", read() === '{"broken":')
                repair()
                break
            case 2:
                console.log("repaired", ShellConfig.ready, ShellConfig.options.desktop.screen, save())
                break
            case 3:
                console.log("saved", JSON.parse(read()).widgets.weatherCity)
                // Deliberately edit before the watch debounce can run.
                editor.replaceWith('{"partial":')
                change()
                break
            case 4:
                console.log("automatic guarded", read() === '{"partial":', save())
                repair()
                break
            case 5:
                console.log("watch recovered", ShellConfig.validFile)
                editor.replaceWith('[]')
                console.log("explicit guarded", save(), read() === '[]')
                repair()
                break
            case 6:
                editor.replaceWith('{"widgets":null}')
                console.log("bad section", save(), read() === '{"widgets":null}')
                repair()
                break
            case 7:
                ShellConfig.options.desktop.showIcons = true
                break
            case 8:
                console.log("automatic recovered", JSON.parse(read()).desktop.showIcons)
                Qt.quit()
            }
        }
    }
}
"""


@unittest.skipUnless(shutil.which("qs"), "Requires Quickshell")
class ConfigRecovery(unittest.TestCase):
    def test_malformed_file_and_repair(self):
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            (base / "services").mkdir()
            shutil.copy(SHELL / "services/ShellConfig.qml", base / "services")
            (base / "probe.qml").write_text(PROBE)
            config = base / "shell-config.json"
            config.write_text('{"broken":')
            env = dict(HOME=tmp, XDG_RUNTIME_DIR=tmp, PATH="/usr/bin",
                       QT_QPA_PLATFORM="offscreen", TAHOE_CONFIG_DIR=tmp,
                       DBUS_SYSTEM_BUS_ADDRESS=f"unix:path={tmp}/absent")
            result = subprocess.run(["qs", "-n", "-p", base / "probe.qml"], env=env,
                                    timeout=10, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
            self.assertEqual(result.returncode, 0, result.stdout)
            for expected in ("boot false false", "untouched true", "repaired true TEST-1 true",
                             "saved Test", "automatic guarded true false", "watch recovered true",
                             "explicit guarded false true", "bad section false true", "automatic recovered true"):
                self.assertIn(expected, result.stdout, result.stdout)
            self.assertEqual(json.loads(config.read_text())["desktop"]["screen"], "TEST-1")


if __name__ == "__main__":
    unittest.main()
