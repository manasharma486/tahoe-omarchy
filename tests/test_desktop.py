"""Exercise the desktop on Wayland with a transparent, input-free fixture.

Run with python3 tests/test_desktop.py. TAHOE_TEST_SHELL can identify an
uncaptured development copy. No user settings or desktop files are changed.
"""
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import time
import unittest

SOURCE = Path(os.environ.get("TAHOE_TEST_SHELL", Path(__file__).resolve().parents[1]
                             / "home/.local/share/tahoe/shell"))


@unittest.skipUnless(shutil.which("qs") and os.environ.get("WAYLAND_DISPLAY"), "Needs Quickshell on Wayland")
class Desktop(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        home = Path(tmp.name)
        self.shell = home / "shell"
        shutil.copytree(SOURCE, self.shell)
        self.desktop = home / "Desktop"
        self.desktop.mkdir()
        (self.desktop / "Folder").mkdir()
        for name in ["One.txt", "Two.pdf", "#test.zip", "__proto__"]:
            (self.desktop / name).write_text("sample")
        config = home / "config"
        core = config / "core"
        core.mkdir(parents=True)
        (core / "desktop-seeded").touch()
        (config / "shell-config.json").write_text(json.dumps({
            "desktop": {"showWidgets": True, "showIcons": True, "stacks": True, "stackBy": "kind"},
            "appearance": {"reduceMotion": True}
        }))
        self.state = core / "widgets.json"
        self.saved = {
            "desktop": [dict(id=i, type="clock", size="s", x=9999, y=9999) for i in ("a", "b")],
            "iconPositions": [dict(name="One.txt", col=1, row=2)]
        }
        self.state.write_text(json.dumps(self.saved))
        # Instrument the private copy only. The visible desktop never receives input.
        qml = self.shell / "modules/desktop/Desktop.qml"
        source = qml.read_text()
        for old, new in [
            ("mask: root.preview ? emptyRegion : null", "mask: emptyRegion"),
            ('WlrLayershell.namespace: "tahoe-widgets"', 'WlrLayershell.namespace: "tahoe-fixture"\n        contentItem.opacity: 0'),
            ("WlrLayershell.keyboardFocus:", "WlrLayershell.keyboardFocus: WlrKeyboardFocus.None //"),
            ("id: stage\n", "id: stage\n            onHeadersChanged: root.groups = headers.map(h => h.group)\n"),
            ("id: root\n", "id: root\n    property var groups: []\n"),
            ("function selected(): string", """
        function groups(): string { return JSON.stringify(root.groups) }
        function expand(): void { DesktopFiles.toggleGroup("Documents") }
        function pick(): void { DesktopFiles.selectOnly(DesktopFiles.dir + "/One.txt") }
        function byDate(): void { DesktopFiles.handle("stack:date", {}) }
        function unstack(): void { DesktopFiles.handle("stacks", {}) }
        function layout(): string { return JSON.stringify(DesktopFiles.layout) }
        function selected(): string""")
        ]:
            self.assertIn(old, source)
            source = source.replace(old, new, 1)
        qml.write_text(source)
        env = dict(os.environ, HOME=str(home), XDG_CONFIG_HOME=str(config),
                   TAHOE_CONFIG_DIR=str(config), TAHOE_ONLY="desktop", QS_DISABLE_FILE_WATCHER="1",
                   QS_DISABLE_CRASH_HANDLER="1", QS_NO_RELOAD_POPUP="1")
        self.log = home / "shell.log"
        with self.log.open("w") as output:
            self.process = subprocess.Popen(["qs", "-p", self.shell, "--no-color"],
                                            stdout=output, stderr=subprocess.STDOUT, env=env)
        self.addCleanup(self.stop)

    def stop(self):
        self.process.terminate()
        self.process.wait(timeout=5)

    def ipc(self, method):
        return subprocess.run(["qs", "-p", self.shell, "ipc", "call", "desktop", method],
                              capture_output=True, text=True, timeout=3).stdout.strip()

    def wait_for(self, method, expected):
        deadline = time.monotonic() + 5
        while self.process.poll() is None and time.monotonic() < deadline:
            value = self.ipc(method)
            if value.startswith("[") and expected(json.loads(value)):
                return json.loads(value)
            time.sleep(.08)
        self.fail(f"Timed out waiting for {method}\n{self.log.read_text()[-2000:]}")

    def test_stacks_selection_and_collision(self):
        self.wait_for("groups", lambda g: set(g) == {"Documents", "Folders", "Archives", "Other"})
        self.assertEqual(self.ipc("selected"), "")
        self.ipc("expand")
        self.wait_for("layout", lambda rows: {r["name"] for r in rows} == {"One.txt", "Two.pdf"})
        self.ipc("pick")
        self.assertEqual(self.ipc("selected"), str(self.desktop / "One.txt"))
        self.ipc("byDate")
        self.wait_for("groups", lambda g: g == ["Today"])
        self.assertEqual(self.ipc("selected"), "")
        self.ipc("unstack")
        rows = self.wait_for("layout", lambda items: len(items) == 5)
        self.assertEqual(len({(r["x"], r["y"]) for r in rows}), 5)
        clocks = [tuple(map(int, line.split()[-1].split(","))) for line in self.ipc("list").splitlines()]
        self.assertEqual(len(clocks), 2)
        self.assertGreaterEqual(max(abs(a-b) for a, b in zip(*clocks)), 153)
        self.assertEqual(json.loads(self.state.read_text()), self.saved)
        self.assertEqual(len(list(self.desktop.iterdir())), 5)
        self.assertNotRegex(self.log.read_text(), r"(TypeError|ReferenceError|Binding loop|Cannot assign)")


if __name__ == "__main__":
    unittest.main()
