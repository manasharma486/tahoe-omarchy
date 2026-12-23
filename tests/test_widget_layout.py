"""Test the real widget state service in a private, windowless Quickshell process.

Run python3 tests/test_widget_layout.py, optionally setting TAHOE_TEST_SHELL to
a development shell directory. No desktop or module windows are created.
"""
import itertools
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import time
import unittest
from urllib.parse import quote

SOURCE = Path(os.environ.get("TAHOE_TEST_SHELL", Path(__file__).resolve().parents[1]
                             / "home/.local/share/tahoe/shell"))
HARNESS = """
import QtQuick
import Quickshell
import Quickshell.Io
import qs.services

ShellRoot {
    id: fixture
    property var preview: null
    property var guide: null
    FileView {
        id: external
        path: WidgetState.filePath
        atomicWrites: true
    }
    IpcHandler {
        target: "fixture"
        function step(input: string): string {
            var a = JSON.parse(decodeURIComponent(input)), state = WidgetState, accepted = null
            try {
                switch (a[0]) {
                case "area": state.areaWidth = a[1]; state.areaHeight = a[2]; break
                case "preview": fixture.preview = state.previewMove(a[1], a[2], a[3], a[4]); break
                case "commit": accepted = state.commitMove(fixture.preview); break
                case "move": state.moveWidget(a[1], a[2], a[3], a[4]); break
                case "size": state.resizeWidget("desktop", a[1], a[2]); break
                case "add": state.addWidget("desktop", "calendar", "s", "", "glass"); break
                case "drop": state.addWidgetAt("desktop", "calendar", "s", "", a[1], a[2], "glass"); break
                case "guide":
                    state.openGallery("desktop")
                    fixture.guide = state.snap("m", 640, 256)
                    if (fixture.guide) fixture.guide.revision = state.revision
                    break
                case "close": state.closeGallery(); break
                case "tile":
                    accepted = state.addWidgetAt("desktop", a[1], a[2], a[3], fixture.guide.x,
                        fixture.guide.y, a[4], a[5] ? fixture.guide.revision : undefined)
                    break
                case "externalEdit":
                    // Write before the event loop can fire the layout's deferred save.
                    accepted = state.setLocked("a", true)
                    external.setText(a[1])
                    external.waitForJob()
                    break
                case "remove": state.removeWidget("desktop", a[1]); break
                case "lock": state.setLocked(a[1], a[2]); break
                case "lockAll": ShellConfig.setWidgetLock(a[1]); break
                case "group": state.groupWidgets(a[1]); break
                case "ungroup": state.ungroup(a[1]); break
                case "theme": state.setTheme("desktop", a[1], a[2]); break
                }
                return JSON.stringify({
                    ready: ShellConfig.ready, saved: state.desktop.slice(), locked: state.layoutLocked,
                    layoutReady: state.ready, accepted: accepted, guide: fixture.guide,
                    overflow: state.overflow, preview: fixture.preview,
                    view: state.desktopView.map(function(w) {
                        return Object.assign({}, w, state.sizeOf(w.size))
                    }), width: state.areaWidth, height: state.areaHeight
                })
            } catch (err) { return JSON.stringify({error: String(err)}) }
        }
    }
}
"""


def positions(state):
    return {item["id"]: (item["x"], item["y"]) for item in state["view"]}


def delta(state, a="a", b="b"):
    pos = positions(state)
    return tuple(right - left for left, right in zip(pos[a], pos[b]))


@unittest.skipUnless(shutil.which("qs") and os.environ.get("WAYLAND_DISPLAY"), "Needs Quickshell on Wayland")
class WidgetLayout(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        home = Path(temp.name)
        self.shell = home / "test"
        shutil.copytree(SOURCE / "services", self.shell / "services")
        (self.shell / "shell.qml").write_text(HARNESS)
        config = home / "config"
        core = config / "core"
        core.mkdir(parents=True)
        (config / "shell-config.json").write_text('{"desktop":{"lockWidgets":false}}')
        self.saved = [dict(id=name, type="calendar", size="s", x=x, y=y, theme="glass")
                      for name, x, y in [("a", 0, 0), ("b", 167, 0), ("c", 334, 0), ("d", 835, 501)]]
        self.file = core / "widgets.json"
        self.file.write_text(json.dumps({"desktop": self.saved}))
        # A rejected layout must not notify the actual user.
        (home / "notify-send").symlink_to("/usr/bin/true")
        self.env = dict(os.environ, HOME=str(home), XDG_CONFIG_HOME=str(config),
                        PATH=str(home) + ":/usr/bin", TAHOE_CONFIG_DIR=str(config),
                        QS_DISABLE_FILE_WATCHER="1", QS_NO_RELOAD_POPUP="1", QS_DISABLE_CRASH_HANDLER="1")
        self.log = home / "fixture.log"
        self.config = config / "shell-config.json"
        self.start(len(self.saved))

    def start(self, count):
        with self.log.open("a") as log:
            self.process = subprocess.Popen(["qs", "-p", self.shell, "--no-color"],
                                            stdout=log, stderr=subprocess.STDOUT, env=self.env)
        self.addCleanup(self.stop)
        for _ in range(80):
            if self.process.poll() is not None:
                break
            state = self.call("read")
            if state and state.get("ready") and state.get("layoutReady") and len(state.get("saved", [])) == count:
                return
            time.sleep(.05)
        self.fail(self.log.read_text()[-1800:])

    def stop(self):
        if self.process.poll() is None:
            self.process.terminate()
            self.process.wait(timeout=5)

    def restart(self, expected):
        # Wait for the real adapter's delayed save. Do not replace its state in
        # the test, or the test would also pass if persistence were broken.
        deadline = time.monotonic() + 4
        while time.monotonic() < deadline:
            saved = json.loads(self.file.read_text())["desktop"]
            locked = json.loads(self.config.read_text())["desktop"]["lockWidgets"]
            if saved == expected["saved"] and locked == expected["locked"]:
                break
            time.sleep(.04)
        else:
            self.fail(f"Expected persistence of {expected!r}, got {(saved, locked)!r}")
        self.stop()
        self.start(len(saved))
        after = self.step("read")
        self.assertEqual(after["saved"], saved)
        self.assertEqual(after["locked"], locked)
        return after

    def call(self, *args):
        result = subprocess.run(["qs", "-p", self.shell, "ipc", "call", "fixture", "step", quote(json.dumps(args))],
                                capture_output=True, text=True, timeout=4)
        if result.stdout.startswith("{"):
            data = json.loads(result.stdout)
            self.assertNotIn("error", data)
            return data

    def step(self, *args, permit_overflow=False):
        state = self.call(*args)
        self.assertTrue(state, self.log.read_text()[-1200:])
        self.assertEqual(len(state["saved"]), len(state["view"]) + state["overflow"], args)
        if not permit_overflow:
            self.assertEqual(state["overflow"], 0, args)
        self.assertTrue(set(positions(state)) <= {w["id"] for w in state["saved"]})
        self.assertEqual(len(positions(state)), len(state["view"]), args)
        for widget in state["view"]:
            self.assertGreaterEqual(min(widget["x"], widget["y"]), 0)
            self.assertLessEqual(widget["x"] + widget["w"], state["width"])
            self.assertLessEqual(widget["y"] + widget["h"], state["height"])
        for a, b in itertools.combinations(state["view"], 2):
            self.assertTrue(a["x"] + a["w"] <= b["x"] or b["x"] + b["w"] <= a["x"]
                            or a["y"] + a["h"] <= b["y"] or b["y"] + b["h"] <= a["y"],
                            (args, a, b))
        return state

    def test_startup_resize_and_shrink(self):
        start = self.step("read")
        self.assertEqual(positions(start), {w["id"]: (w["x"], w["y"]) for w in self.saved})
        shrink = self.step("area", 660, 490)
        self.assertNotEqual(positions(shrink)["d"], positions(start)["d"])
        self.assertEqual(shrink["saved"], start["saved"])
        self.assertEqual(positions(self.step("area", 1280, 720)), positions(start))
        moved = self.step("move", "d", 334, 0)
        self.assertNotEqual(positions(moved)["d"], positions(start)["d"])
        sized = self.step("size", "a", "l")
        self.assertEqual(next(w["size"] for w in sized["view"] if w["id"] == "a"), "l")
        self.assertEqual(len(self.step("add")["view"]), 5)
        self.assertEqual(len(self.step("remove", "d")["view"]), 4)

    def test_group_move_shrink_ungroup(self):
        linked = self.step("group", ["a", "b"])
        groups = {w["id"]: w.get("group") for w in linked["saved"]}
        self.assertTrue(groups["a"])
        self.assertEqual(groups["a"], groups["b"])
        moved = self.step("move", "b", 1002, 334)
        self.assertNotEqual(positions(moved)["a"], positions(linked)["a"])
        self.assertEqual(delta(moved), delta(linked))
        small = self.step("area", 660, 490)
        self.assertEqual(delta(small), delta(linked))
        self.assertEqual(small["saved"], moved["saved"])
        self.step("area", 1280, 720)
        unlinked = self.step("ungroup", "a")
        self.assertFalse(any(w.get("group") for w in unlinked["saved"]))
        single = self.step("move", "b", 0, 334)
        self.assertEqual(positions(single)["a"], positions(unlinked)["a"])
        self.assertNotEqual(positions(single)["b"], positions(unlinked)["b"])

    def test_temporary_selection_moves_together(self):
        start = self.step("read")
        moved = self.step("move", "a", 334, 334, ["a", "b"])
        self.assertEqual(delta(start), delta(moved))
        self.assertNotEqual(positions(start)["a"], positions(moved)["a"])
        self.assertFalse(any(w.get("group") for w in moved["saved"]))

    def shrunk_row(self, xs):
        # The rightmost item must wrap below the others on the smaller output.
        self.stop()
        row = [dict(w, x=x, y=0) for w, x in zip(self.saved, xs)]
        self.file.write_text(json.dumps({"desktop": row}))
        self.start(len(row))
        self.assertEqual([w["x"] for w in self.step("read")["view"]], xs)
        small = self.step("area", 1024, 560)
        self.assertEqual(small["saved"], row)
        self.assertGreater(positions(small)[row[-1]["id"]][1], 0)
        return positions(small)

    def test_lock_and_unlock_after_shrink_keep_positions(self):
        expected = self.shrunk_row([864, 1031])
        for flag in (True, False):
            state = self.step("lock", "b", flag)
            self.assertIs(state["saved"][1]["locked"], flag)
            self.assertEqual(positions(state), expected)

    def test_group_and_ungroup_after_shrink_keep_positions(self):
        expected = self.shrunk_row([704, 871, 1038])
        grouped = self.step("group", ["b", "c"])
        self.assertTrue(grouped["saved"][1]["group"])
        self.assertEqual(grouped["saved"][1]["group"], grouped["saved"][2]["group"])
        self.assertEqual(positions(grouped), expected)
        ungrouped = self.step("ungroup", "c")
        self.assertFalse(any(w.get("group") for w in ungrouped["saved"]))
        self.assertEqual(positions(ungrouped), expected)

    def test_gallery_drop_validates_tile_and_guide(self):
        original = self.step("guide")
        self.assertIsNotNone(original["guide"])
        valid = ("clock", "m", "digital", "light")
        for tile in [("unknown", "s", "", "glass"), ("calendar", "xl", "", "glass"),
                     ("clock", "m", "analog", "light"), ("clock", "m", "unknown", "light"),
                     ("clock", "m", "digital", "unknown")]:
            # Omit the guide check here so only tile validation rejects the drop.
            result = self.step("tile", *tile, False)
            self.assertIs(result["accepted"], False, tile)
            self.assertEqual(result["saved"], original["saved"], tile)
        # The old guide still fits. Only its revision has expired.
        self.step("area", 1200, 720)
        stale = self.step("tile", *valid, True)
        self.assertIs(stale["accepted"], False)
        self.assertEqual(stale["saved"], original["saved"])
        guide = self.step("guide")["guide"]
        for key in ("x", "y"):
            self.assertEqual(guide[key], original["guide"][key])
        self.assertNotEqual(guide["revision"], original["guide"]["revision"])
        self.step("close")
        closed = self.step("tile", *valid, True)
        self.assertIs(closed["accepted"], False)
        self.assertEqual(closed["saved"], original["saved"])
        guide = self.step("guide")["guide"]
        added = self.step("tile", *valid, True)
        self.assertIs(added["accepted"], True)
        self.assertEqual(added["saved"][:-1], original["saved"])
        self.assertEqual(positions(added)[added["saved"][-1]["id"]], (guide["x"], guide["y"]))

    def test_malformed_layout_before_deferred_save_is_preserved(self):
        malformed = '{"desktop": ['
        pending = self.step("externalEdit", malformed)
        self.assertTrue(pending["accepted"])
        self.assertTrue(pending["saved"][0]["locked"])
        deadline = time.monotonic() + 3
        while time.monotonic() < deadline:
            if not self.step("read")["layoutReady"]:
                break
            time.sleep(.03)
        else:
            self.fail("A malformed layout must block further writes")
        self.assertTrue(self.step("read")["locked"])
        self.assertEqual(self.file.read_bytes(), malformed.encode())
        self.file.write_text(json.dumps({"desktop": self.saved}))
        deadline = time.monotonic() + 3
        while time.monotonic() < deadline:
            recovered = self.step("read")
            if recovered["layoutReady"] and recovered["saved"] == self.saved:
                break
            time.sleep(.03)
        else:
            self.fail("Repairing widgets.json did not restore the original layout")
        self.assertFalse(recovered["locked"])

    def test_first_run_creates_layout_and_accepts_edits(self):
        self.stop()
        self.file.unlink()
        self.start(0)
        self.assertEqual(json.loads(self.file.read_text())["desktop"], [])
        added = self.restart(self.step("add"))
        self.assertEqual(len(added["saved"]), 1)
        self.assertEqual(added["saved"][0]["type"], "calendar")

    def test_rapid_edits_persist_the_final_state(self):
        for _ in range(6):
            linked = self.step("group", ["a", "b"])
            self.assertTrue(linked["saved"][0]["group"])
            unlinked = self.step("ungroup", "a")
            self.assertFalse(any(w.get("group") for w in unlinked["saved"]))
        self.restart(unlinked)

    def test_locks(self):
        single = self.step("lock", "a", True)
        self.assertTrue(next(w for w in single["saved"] if w["id"] == "a").get("locked"))
        for action in [("move", "a", 0, 334), ("size", "a", "m"), ("remove", "a")]:
            self.assertEqual(self.step(*action)["saved"], single["saved"], action)
        self.step("lock", "a", False)
        locked = self.step("lockAll", True)
        self.assertTrue(locked["locked"])
        for action in [("move", "d", 0, 334), ("size", "a", "m"), ("remove", "b"), ("add",)]:
            self.assertEqual(self.step(*action)["saved"], locked["saved"], action)
        themed = self.step("theme", "a", "dark")
        self.assertEqual(next(w["theme"] for w in themed["saved"] if w["id"] == "a"), "dark")
        self.assertFalse(self.step("lockAll", False)["locked"])
        self.assertNotEqual(positions(self.step("move", "a", 501, 334)), positions(single))


    def test_individual_lock_reload_unlock(self):
        initial = self.step("read")
        frozen = self.restart(self.step("lock", "a", True))
        blocked = self.step("preview", "a", 501, 334)
        self.assertIsNone(blocked["preview"])
        self.assertEqual(self.step("group", ["a", "b"])["saved"], frozen["saved"])
        other = self.step("move", "b", 668, 167)
        self.assertNotEqual(positions(other)["b"], positions(initial)["b"])
        self.assertEqual(positions(other)["a"], positions(initial)["a"])
        self.restart(self.step("lock", "a", False))
        moved = self.step("move", "a", 501, 334)
        self.assertNotEqual(positions(moved)["a"], positions(initial)["a"])
        self.assertEqual(positions(self.restart(moved)), positions(moved))

    def test_group_lock_and_persistence(self):
        self.step("group", ["a", "b"])
        linked = self.restart(self.step("move", "b", 668, 167))
        self.assertEqual(delta(linked), (167, 0))
        locked = self.restart(self.step("lock", "b", True))
        for item in locked["saved"]:
            self.assertEqual(bool(item.get("locked")), item["id"] in ("a", "b"))
        for action in [("move", "a", 334, 334), ("size", "b", "l"), ("remove", "a"),
                       ("ungroup", "b"), ("group", ["a", "d"])]:
            self.assertEqual(self.step(*action)["saved"], locked["saved"], action)
        self.step("lock", "a", False)
        moved = self.step("move", "a", 0, 334)
        self.assertNotEqual(positions(moved)["a"], positions(locked)["a"])
        self.assertEqual(delta(moved), delta(linked))
        unlinked = self.restart(self.step("ungroup", "b"))
        self.assertFalse(any(w.get("group") for w in unlinked["saved"]))
        self.step("group", ["a", "b"])
        removed = self.restart(self.step("remove", "a"))
        self.assertNotIn("a", positions(removed))
        self.assertFalse(any(w.get("group") for w in removed["saved"]))

    def test_global_lock_survives_restart(self):
        self.step("group", ["a", "b"])
        self.step("lock", "d", True)
        frozen = self.restart(self.step("lockAll", True))
        self.assertTrue(frozen["locked"])
        for action in [("lock", "d", False), ("lock", "c", True), ("ungroup", "a"),
                       ("group", ["b", "c"]), ("drop", 668, 334), ("add",), ("remove", "c")]:
            self.assertEqual(self.step(*action)["saved"], frozen["saved"], action)
        self.restart(self.step("lockAll", False))
        moved = self.step("move", "a", 334, 334)
        self.assertNotEqual(positions(moved)["a"], positions(frozen)["a"])
        self.assertEqual(self.step("move", "d", 0, 0)["saved"], moved["saved"])

    def test_preview_commit_and_intervening_lock(self):
        initial = self.step("read")
        preview = self.step("preview", "a", 501, 334, ["a", "b"])
        self.assertEqual(preview["saved"], initial["saved"])
        self.assertEqual({w["id"] for w in preview["preview"]}, {"a", "b"})
        frozen = self.step("lock", "b", True)
        self.assertEqual(self.step("commit")["saved"], frozen["saved"])
        self.step("lock", "b", False)
        preview = self.step("preview", "a", 501, 334, ["a", "b"])
        committed = self.step("commit")
        for item in preview["preview"]:
            self.assertEqual(positions(committed)[item["id"]], (item["x"], item["y"]))

    def test_stale_preview_cannot_overwrite_an_edit_or_change_of_screen(self):
        for action in [("group", ["a", "b"]), ("ungroup", "b"), ("area", 1240, 720), ("size", "d", "m")]:
            preview = self.step("preview", "a", 501, 334)
            self.assertTrue(preview["preview"])
            altered = self.step(*action)
            self.assertEqual(self.step("commit")["saved"], altered["saved"], action)

    def test_drag_frees_room_for_a_partially_hidden_group(self):
        self.stop()
        original = [
            dict(self.saved[0], id="L1", x=0, y=0, locked=True),
            dict(self.saved[1], id="g1", x=700, y=0, group="P"),
            dict(self.saved[2], id="g2", x=867, y=0, group="P"),
            dict(self.saved[3], id="M", x=243, y=0),
        ]
        self.file.write_text(json.dumps({"desktop": original}))
        self.start(len(original))
        small = self.step("area", 640, 153, permit_overflow=True)
        self.assertEqual(positions(small), {"L1": (0, 0), "g1": (487, 0), "M": (243, 0)})
        self.assertIsNone(self.step("preview", "g1", 320, 0, permit_overflow=True)["preview"])
        drag = self.step("preview", "M", 167, 0, ["M"], permit_overflow=True)
        self.assertEqual([(w["id"], w["x"], w["y"]) for w in drag["preview"]], [("M", 167, 0)])
        self.assertEqual(drag["saved"], original)
        result = self.step("commit", permit_overflow=True)
        self.assertIs(result["accepted"], True)
        self.assertEqual(positions(result), {"L1": (0, 0), "M": (167, 0), "g1": (320, 0), "g2": (487, 0)})
        self.assertEqual(result["saved"], original[:3] + [dict(original[3], x=167)])
        restored = self.restart(result)
        self.assertEqual(positions(restored), {"L1": (0, 0), "M": (167, 0), "g1": (700, 0), "g2": (867, 0)})

    def test_inaccessible_overflow_reappears(self):
        start = self.step("read")
        tiny = self.step("area", 88, 104, permit_overflow=True)
        self.assertEqual(tiny["view"], [])
        self.assertEqual(tiny["overflow"], len(start["saved"]))
        for op in [("add",), ("drop", 0, 0), ("size", "a", "l")]:
            self.assertEqual(self.step(*op, permit_overflow=True)["saved"], start["saved"])
        one = self.step("area", 180, 175, permit_overflow=True)
        self.assertEqual(len(one["view"]), 1)
        self.assertEqual(one["overflow"], len(start["saved"]) - 1)
        partial = self.step("area", 350, 180, permit_overflow=True)
        self.assertEqual(len(partial["view"]), 2)
        restored = self.step("area", start["width"], start["height"])
        self.assertEqual(restored["saved"], start["saved"])
        self.assertEqual(positions(restored), positions(start))

    def test_locked_projection_is_reversible(self):
        self.step("lock", "d", True)
        frozen = self.step("lockAll", True)
        projected = self.step("area", 700, 490)
        self.assertNotEqual(positions(projected)["d"], positions(frozen)["d"])
        self.assertEqual(projected["saved"], frozen["saved"])
        self.assertEqual(positions(self.step("area", 1280, 720)), positions(frozen))
        self.assertEqual(positions(self.step("area", 700, 490)), positions(projected))
        self.assertEqual(positions(self.restart(projected)), positions(frozen))


if __name__ == "__main__":
    unittest.main()
