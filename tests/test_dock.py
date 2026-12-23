"""Exercise the pure dock model. No GUI or changes to the active session."""
import os
from pathlib import Path
import shutil
import subprocess
import unittest

HOME = Path(os.environ.get("TAHOE_TEST_HOME", Path(__file__).resolve().parents[1] / "home"))
MODEL = HOME / ".config/omarchy/plugins/madn.tahoedock/DockModel.js"


@unittest.skipUnless(shutil.which("node"), "Uses node to run Quickshell's JavaScript model")
class Dock(unittest.TestCase):
    def test_maximize_respects_dock_visibility(self):
        subprocess.run(["node", "-e", """
const m = require(process.argv[1])
const assert = require("node:assert/strict")
for (const occupied of [false, true]) {
  assert.equal(m.autoHide("always", occupied), false)
  assert.equal(m.autoHide("first-app", occupied), occupied)
  assert.equal(m.autoHide("hidden", occupied), true)
  assert.equal(m.autoHide("off", occupied), false)
}
""", str(MODEL)], check=True, timeout=4)

    def test_fit_and_pin_preferences(self):
        subprocess.run(["node", "-e", """
const m = require(process.argv[1])
const assert = require("node:assert/strict")
const defaults = { pinned: ["text-edit.desktop", "browser"] }
assert.deepEqual(m.pinnedIds({}, defaults), ["text-edit", "browser"])
assert.deepEqual(m.pinnedIds({pinned: []}, defaults), [])
assert.deepEqual(m.pinnedIds({pinned: ["my-editor.desktop", "my-editor", "my-tool"]}, defaults),
                 ["my-editor", "my-tool"])
for (const vertical of [true, false]) {
  for (const extent of [480, 720, 1024, 1280, 1600, 3440]) {
    for (const count of [0, 3, 8, 18, 30]) {
      for (const base of [48, 59, 84]) {
        const divider = 17
        const slot = m.fittedSlot(extent, count, divider, base, vertical)
        assert.ok(slot > 0 && slot <= base)
        assert.ok(slot * (count + 3 + (vertical ? 1 : 2.4)) + divider + 24 <= extent)
      }
    }
  }
}
assert.equal(m.fittedSlot(1600, 8, 17, 59, false), 59)
""", str(MODEL)], check=True, timeout=4)


if __name__ == "__main__":
    unittest.main()
