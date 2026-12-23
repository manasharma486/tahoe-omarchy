"""Offscreen checks of the notification centre's stored state.

Everything lives in a temporary directory and the shell gets a minimal
environment: no session bus, no compositor, no real runtime directory, and
stub executables first on PATH for the commands its singletons spawn.
"""
import json
import os
from pathlib import Path
import re
import shlex
import shutil
import subprocess
import tempfile
import time
import unittest


def source_dir():
    if os.environ.get("TAHOE_SHELL_DIR"):
        return Path(os.environ["TAHOE_SHELL_DIR"])
    root = Path(__file__).resolve().parents[1]
    installed = root / "home/.local/share/tahoe/shell"
    return installed if installed.is_dir() else root / "shell"


STUBS = ("omarchy-shell", "hyprctl", "powerprofilesctl")
WARN_READ = "NotifCenterState: cannot read"
WARN_SAVE = "NotifCenterState: unable to save"

# Headless driver. It waits for the first read attempt, logs the state as
# "NC start {json}", then runs each step, waits 600 ms (write + reload
# debounce) and logs "NC s<index> {json}". A step returning false is polled.
DRIVER = """
import Quickshell
import QtQuick
import qs.services
import qs.modules.notifcenter
ShellRoot {
    id: root
    property int tick: 0
    property int step: -1
    property int wait: 0
    property var steps: [STEPS]
    RAWFILE
    function show(tag) {
        var d = [], v = [], list = NotifCenterState.dismissed, vis = NotifCenterState.visibleList
        for (var i = 0; i < list.length; i++) d.push(String(list[i]))
        for (var j = 0; j < vis.length; j++) v.push(vis[j].key)
        console.log("NC " + tag + " " + JSON.stringify({
            ready: NotifCenterState.ready, count: NotifCenterState.count,
            hidden: NotifCenterState.hiddenCount, keys: v, dismissed: d,
            cut: Number(NotifCenterState.clearedBefore) }))
    }
    Timer {
        interval: 50
        repeat: true
        running: true
        onTriggered: {
            root.tick++
            if (root.tick > 300) {
                console.log("NC timeout {}")
                Qt.quit()
                return
            }
            if (root.step < 0) {
                var read = NotifCenterState.ready || NotifCenterState._watch === true
                if (!(NotifService.loaded && read) && root.tick < 80) return
                root.show("start")
                root.step = 0
                return
            }
            if (root.wait > 0) {
                root.wait = root.wait - 1
                if (root.wait === 0) root.show("s" + (root.step - 1))
                return
            }
            if (root.step < root.steps.length) {
                if (root.steps[root.step]() === false) return
                root.step = root.step + 1
                root.wait = 12
                return
            }
            Qt.quit()
        }
    }
}
"""

DISMISS = 'NotifCenterState.dismiss({ key: "%s" })'
CLEAR = "NotifCenterState.clearAll()"
RESTORE = "NotifCenterState.restoreHidden()"
# Replaces the stored file from inside the shell, synchronously, so that a step
# can change the state before the debounced file watch has run.
RAW = 'FileView { id: raw; path: NotifCenterState.filePath; printErrors: false }'
REPLACE = "raw.setText(%s); raw.waitForJob()"
MALFORMED = '{"clearedBefore": 12'


@unittest.skipUnless(shutil.which("qs"), "Quickshell is required")
class NotifCenterStored(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        base = Path(temp.name)
        self.shell = base / "shell"
        shutil.copytree(source_dir(), self.shell)
        self.core = base / "config/core"
        self.state = self.core / "notifcenter.json"
        self.notifications = base / "omarchy/notifications"
        self.notifications.mkdir(parents=True)
        self.stub_log = base / "stubs.log"
        stubs = base / "bin"
        stubs.mkdir()
        for name in STUBS:
            stub = stubs / name
            stub.write_text('#!/bin/sh\necho "%s $*" >> %s\n' % (name, shlex.quote(str(self.stub_log))))
            stub.chmod(0o755)
        runtime = base / "runtime"
        runtime.mkdir()
        runtime.chmod(0o700)
        self.env = {
            "PATH": str(stubs) + os.pathsep + os.environ.get("PATH", os.defpath),
            "LANG": "C.UTF-8", "LC_ALL": "C.UTF-8",
            "HOME": str(base / "home"), "XDG_CONFIG_HOME": str(base / "xdg-config"),
            "XDG_STATE_HOME": str(base / "xdg-state"), "XDG_CACHE_HOME": str(base / "xdg-cache"),
            "XDG_DATA_HOME": str(base / "xdg-data"), "XDG_RUNTIME_DIR": str(runtime),
            "TAHOE_CONFIG_DIR": str(base / "config"), "TAHOE_OMARCHY_STATE": str(base / "omarchy"),
            "QT_QPA_PLATFORM": "offscreen", "QS_NO_RELOAD_POPUP": "1",
        }
        (base / "home").mkdir()
        self.now = int(time.time())

    def history(self, *keys, untimed=()):
        entries = [dict(key=k, app="Demo", appIcon="", summary="note " + k, body="", urgency=1,
                        closed_reason="expired", glyph="", ts=self.now - 60 - i)
                   for i, k in enumerate(keys)]
        entries += [dict(key=k, app="Demo", summary="note " + k, body="") for k in untimed]
        (self.notifications / "history.json").write_text(json.dumps(entries))

    def seed(self, cleared=0, dismissed=()):
        self.core.mkdir(parents=True, exist_ok=True)
        self.state.write_text(json.dumps({"clearedBefore": cleared, "dismissed": list(dismissed)}))

    def command(self, steps, raw=False):
        driver = self.shell / "nc_driver.qml"
        text = DRIVER.replace("STEPS", ", ".join("function() { %s }" % s for s in steps))
        text = text.replace("RAWFILE", RAW if raw else "")
        if raw:
            text = text.replace("import QtQuick\n", "import QtQuick\nimport Quickshell.Io\n", 1)
        driver.write_text(text)
        return ["qs", "-n", "-p", str(driver)]

    def parse(self, out):
        self.assertNotIn("NC timeout", out)
        states = {tag: json.loads(data) for tag, data in re.findall(r"NC (\w+) (\{.*\})", out)}
        self.assertIn("start", states, out)
        return states

    def run_shell(self, *steps, raw=False):
        result = subprocess.run(self.command(steps, raw), env=self.env, timeout=40, text=True,
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        self.assertEqual(result.returncode, 0, result.stdout)
        states = self.parse(result.stdout)
        for i in range(len(steps)):
            self.assertIn("s%d" % i, states, result.stdout)
        return result.stdout, states

    def stub_calls(self):
        return self.stub_log.read_text().splitlines() if self.stub_log.exists() else []

    def saved(self):
        data = json.loads(self.state.read_text())
        self.assertIsInstance(data, dict)
        return data

    def test_first_run_creates_the_file(self):
        self.assertFalse(self.state.exists())
        out, states = self.run_shell()
        self.assertTrue(states["start"]["ready"], out)
        self.assertEqual(states["start"]["count"], 0)
        saved = self.saved()
        self.assertEqual(saved["clearedBefore"], 0)
        self.assertEqual(saved["dismissed"], [])
        self.assertNotIn(WARN_READ, out)
        self.assertNotIn(WARN_SAVE, out)

    def test_dismiss_persists_and_restore_brings_back(self):
        self.history("a", "b", "c")
        out, states = self.run_shell(DISMISS % "b")
        self.assertTrue(states["start"]["ready"], out)
        self.assertEqual(states["start"]["count"], 3, out)
        self.assertEqual(states["s0"]["count"], 2, out)
        self.assertEqual(sorted(states["s0"]["keys"]), ["a", "c"])
        self.assertEqual(self.saved()["dismissed"], ["b"])
        # Hiding a closed notification asks nothing of Omarchy.
        self.assertFalse([c for c in self.stub_calls() if " -q " in c], self.stub_calls())

        out, states = self.run_shell(RESTORE)
        self.assertEqual(sorted(states["start"]["keys"]), ["a", "c"], out)
        self.assertEqual(states["start"]["hidden"], 1)
        self.assertEqual(states["s0"]["count"], 3, out)
        saved = self.saved()
        self.assertEqual(saved["dismissed"], [])
        self.assertEqual(saved["clearedBefore"], 0)

    def test_unreadable_state_is_never_overwritten(self):
        self.history("a", "b", "c")
        self.core.mkdir(parents=True)
        for content in (None, b'{"clearedBefore": 12', b"[1, 2]"):
            with self.subTest(content=content):
                if self.state.is_dir():
                    self.state.rmdir()
                if content is None:
                    self.state.mkdir()
                else:
                    self.state.write_bytes(content)
                out, states = self.run_shell(DISMISS % "a", CLEAR, RESTORE)
                self.assertIn(WARN_READ, out)
                self.assertNotIn(WARN_SAVE, out)
                self.assertEqual([states[t]["ready"] for t in ("start", "s0", "s1", "s2")], [False] * 4, out)
                # The changes still apply, in memory.
                self.assertEqual([states[t]["count"] for t in ("start", "s0", "s1", "s2")], [3, 2, 0, 3], out)
                if content is None:
                    self.assertTrue(self.state.is_dir())
                    self.assertEqual(list(self.state.iterdir()), [])
                else:
                    self.assertTrue(self.state.is_file())
                    self.assertEqual(self.state.read_bytes(), content)

    def test_file_replaced_by_malformed_json_is_not_overwritten(self):
        # Regression: the file turns malformed and clearAll() follows in the
        # same turn, before the debounced watch could notice.
        self.history("a", "b", "c")
        self.seed(dismissed=["a"])
        out, states = self.run_shell(REPLACE % json.dumps(MALFORMED) + "; " + CLEAR, raw=True)
        self.assertTrue(states["start"]["ready"], out)
        self.assertEqual(states["start"]["count"], 2, out)
        self.assertEqual(self.state.read_text().strip(), MALFORMED, out)
        self.assertIn(WARN_READ, out)
        self.assertNotIn(WARN_SAVE, out)
        self.assertFalse(states["s0"]["ready"], out)

    def test_saving_resumes_when_the_file_is_valid_again(self):
        self.history("a", "b", "c")
        self.seed()
        good = json.dumps({"clearedBefore": 0, "dismissed": ["a"]})
        out, states = self.run_shell(REPLACE % json.dumps(MALFORMED) + "; " + CLEAR,
                                     REPLACE % json.dumps(good),
                                     "return NotifCenterState.ready",  # polled: the watch re-reads
                                     DISMISS % "b", raw=True)
        self.assertFalse(states["s0"]["ready"], out)
        self.assertTrue(states["s2"]["ready"], out)
        self.assertEqual(sorted(states["s2"]["keys"]), ["b", "c"], out)
        self.assertEqual(sorted(self.saved()["dismissed"]), ["a", "b"], out)

    def test_save_failure_is_reported(self):
        self.history("a", "b", "c")
        self.seed()
        before = self.state.read_bytes()
        self.core.chmod(0o500)
        self.addCleanup(self.core.chmod, 0o700)
        if os.access(self.core, os.W_OK):
            self.skipTest("the directory cannot be made read-only for this user")
        out, states = self.run_shell(DISMISS % "a")
        self.assertTrue(states["start"]["ready"], out)
        self.assertIn(WARN_SAVE, out)
        self.assertEqual(states["s0"]["count"], 2, out)
        self.assertEqual(states["s0"]["dismissed"], ["a"])
        self.assertEqual(self.state.read_bytes(), before)

    def test_entries_without_a_time(self):
        self.history("t", untimed=["u"])
        self.seed(cleared=self.now)
        out, states = self.run_shell(CLEAR, RESTORE)
        self.assertTrue(states["start"]["ready"], out)
        self.assertEqual(states["start"]["keys"], ["u"], out)
        self.assertEqual(states["start"]["hidden"], 1)
        self.assertEqual(states["s0"]["count"], 0, out)
        self.assertEqual(states["s0"]["dismissed"], ["u"])
        self.assertGreaterEqual(states["s0"]["cut"], self.now)
        self.assertEqual(sorted(states["s1"]["keys"]), ["t", "u"], out)
        calls = self.stub_calls()
        self.assertIn("omarchy-shell -q notifications dismissAll", calls)
        self.assertTrue(all(c.split(" ")[0] in STUBS for c in calls), calls)
        saved = self.saved()
        self.assertEqual(saved["dismissed"], [])
        self.assertEqual(saved["clearedBefore"], 0)

    def test_clear_all_is_saved(self):
        self.history("t", untimed=["u"])
        self.seed()
        out, states = self.run_shell(CLEAR)
        self.assertEqual(states["start"]["count"], 2, out)
        self.assertEqual(states["s0"]["count"], 0, out)
        saved = self.saved()
        self.assertEqual(saved["dismissed"], ["u"])
        self.assertGreaterEqual(saved["clearedBefore"], self.now)

    def test_external_edit_is_picked_up(self):
        self.history("a", "b", "c")
        command = self.command(["return NotifCenterState.clearedBefore > 0"])
        with subprocess.Popen(command, env=self.env, text=True,
                              stdout=subprocess.PIPE, stderr=subprocess.STDOUT) as shell:
            try:
                deadline = time.monotonic() + 10
                while not self.state.exists() and time.monotonic() < deadline:
                    time.sleep(0.05)
                self.assertTrue(self.state.exists())
                time.sleep(0.5)  # the watch is registered right after the first write
                self.state.write_text(json.dumps({"clearedBefore": self.now, "dismissed": []}))
                out, _ = shell.communicate(timeout=40)
            finally:
                if shell.poll() is None:
                    shell.kill()
        states = self.parse(out)
        self.assertIn("s0", states, out)
        self.assertTrue(states["s0"]["ready"], out)
        self.assertEqual(states["s0"]["count"], 0, out)
        self.assertEqual(states["s0"]["hidden"], 3)
        saved = self.saved()
        self.assertEqual(saved["clearedBefore"], self.now)
        self.assertEqual(saved["dismissed"], [])


class NotifCenterPanelSource(unittest.TestCase):
    """Source check only: the panel needs a compositor to run."""

    def test_screen_is_chosen_when_opening(self):
        text = (source_dir() / "modules/notifcenter/NotifCenter.qml").read_text()
        code = re.sub(r"//[^\n]*", "", text)
        # The window's screen is not bound to the focused monitor ...
        self.assertIsNone(re.search(r"\bscreen\s*:[^\n]*focusedMonitor", code))
        self.assertRegex(code, r"\bscreen\s*:\s*root\.targetScreen\b")
        # ... it is assigned once, in open().
        self.assertIsNotNone(re.search(r"function\s+open\s*\(\s*\)\s*\{.{0,600}?\btargetScreen\s*=[^=]", code, re.S))


if __name__ == "__main__":
    unittest.main()
