"""Exercise live edge changes with a headless compositor and a private Omarchy shell.

Set TAHOE_BAR_SIZE=960x540 and TAHOE_BAR_WORKSPACES=10 for the tight layout.
TAHOE_BAR_CAPTURES can name an existing directory for screenshots.
"""
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

HOME = Path(os.environ.get("TAHOE_TEST_HOME", Path(__file__).resolve().parents[1] / "home"))
OMARCHY = Path(os.environ.get("OMARCHY_PATH", "/usr/share/omarchy"))
TOOLS = ("sway", "qs", "dbus-run-session", "grim")
SIZE = os.environ.get("TAHOE_BAR_SIZE", "1366x768")
WORKSPACES = int(os.environ.get("TAHOE_BAR_WORKSPACES", "4"))

# Attached only to a temporary copy. Exercise the real QML drag decisions without
# moving any pointer. Replace the detached dock CLI call with a local config edit.
IPC = """
    function checkDock(): string {
      const dock = shell._services["madn.tahoedock"]
      const w = dock.dockOn(Quickshell.screens[0])
      const saved = dock.dockConfig
      const rows = []
      for (const mode of ["always", "first-app", "hidden"]) {
        dock.dockConfig = Object.assign({}, saved, {visibility:mode})
        for (const full of [0,1,2,3]) {
          for (const busy of [true,false]) {
            w.testFull = full
            w.testBusy = busy
            rows.push({mode:mode,full:full,busy:busy,shown:w.shown,content:w.contentShown})
          }
        }
      }
      dock.dockConfig = saved
      w.testFull = 0
      w.testBusy = false
      return JSON.stringify(rows)
    }
    function edgePoint(edge, screen) {
      return {x:edge==="left"?1:edge==="right"?screen.width-1:screen.width/2,
              y:edge==="top"?1:edge==="bottom"?screen.height-1:screen.height/2}
    }
    function dragBar(edge: string): string {
      const bar = shell.bar
      const w = bar.targetWindow(bar.moduleSlots[0])
      bar.beginBarMove(w)
      bar.updateBarMove(edgePoint(edge, w.screen))
      const dest = bar.barMoveCandidate
      bar.finishBarMove()
      return dest
    }
    function dragDock(edge: string): string {
      const dock = shell._services["madn.tahoedock"]
      const w = dock.dockOn(Quickshell.screens[0])
      w.movingDock = true
      w.trackMove(edgePoint(edge, w.screen))
      const dest = dock.moveEdge
      w.endMove()
      shell.mutateShellConfig(function(c){c.dock.position=dest})
      return dest
    }
    function dockGeo(): string {
      const dock = shell._services["madn.tahoedock"]
      const w = dock && dock.dockOn(Quickshell.screens[0])
      return w ? w.debugGeometry() : "{}"
    }
"""

SESSION = r"""
set -eu
sway --unsupported-gpu -c "$PWD/sway.conf" >sway.log 2>&1 &
s=$!
trap 'kill "${q:-}" "$s" 2>/dev/null || true; wait || true' EXIT
for i in {1..60}; do
  for socket in "$XDG_RUNTIME_DIR"/wayland-*; do
    if [[ -S "$socket" ]]; then export WAYLAND_DISPLAY="${socket##*/}"; break 2; fi
  done
  sleep .1
done
test -n "${WAYLAND_DISPLAY:-}"
qs -n -p "$PWD/shell" >qs.log 2>&1 &
q=$!
ipc() { timeout 3 qs -p "$PWD/shell" ipc --any-display call shell "$@"; }
for i in {1..60}; do
  if ipc dockGeo | grep -q '"visible":true'; then break; fi
  sleep .1
done
capture() {
  sleep .75
  ipc dockGeo >"dock-$1.json"
  ipc debugBarGeometry >"bar-$1.json"
  cp "$XDG_CONFIG_HOME/omarchy/shell.json" "config-$1.json"
  grim "$1.png"
}
capture start
ipc checkDock >visibility.json
for edges in 'left right' 'bottom top' 'right left' 'top bottom'; do
  read -r bar dock <<<"$edges"
  test "$(ipc dragDock "$dock")" = "$dock"
  sleep .3
  test "$(ipc dragBar "$bar")" = "$bar"
  capture "$bar"
done
"""


def replace(file, a, b):
    original = file.read_text()
    if a not in original:
        raise AssertionError(f"Update headless fixture for {file.name} ({a})")
    file.write_text(original.replace(a, b, 1))


def prepare(folder):
    source = HOME / ".config/omarchy"
    conf = folder / ".config/omarchy"
    plugins = conf / "plugins"
    shutil.copytree(OMARCHY / "shell", folder / "shell")
    replace(folder / "shell/shell.qml", "function debugBarGeometry(): string",
            IPC + "    function debugBarGeometry(): string")
    for name in ("apple", "layout", "spaces", "menubar", "controls", "battery", "clock", "tahoedock"):
        path = "madn." + name
        shutil.copytree(source / "plugins" / path, plugins / path)
    dock = plugins / "madn.tahoedock/DockWindow.qml"
    replace(dock, "monitor ? monitor.activeWorkspace : null", "({id:1})")
    replace(dock, "id: window\n", """id: window
  function debugGeometry() {
    return JSON.stringify({visible:window.visible, position:window.position,
      width:window.width,height:window.height,x:body.x,y:body.y,w:body.width,h:body.height})
  }
""")
    replace(dock, "readonly property int fullscreenMode: currentFullscreenMode()",
            "property int testFull: 0\n  readonly property int fullscreenMode: testFull")
    replace(dock, "readonly property bool occupied: {",
            "property bool testBusy: false\n  readonly property bool occupied: testBusy\n  function unusedOccupied() {")
    spaces = plugins / "madn.spaces/Spaces.qml"
    replace(spaces, "Hyprland.focusedWorkspace.id : -1", "Hyprland.focusedWorkspace.id : 1")
    replace(spaces, "root.workspaceMap[workspaceId] || ({ id: workspaceId, windows: [] })",
            """({id: workspaceId, windows: ["firefox","chromium","obsidian","com.mitchellh.ghostty"]
              .map((app,i)=>({address:"0x"+workspaceId+i,appId:app,title:"Test",focused:i===0}))})""")
    pins = ["firefox", "chromium", "obsidian", "com.mitchellh.ghostty"]
    left = [{"id": "madn.apple"}, {"id": "madn.layout"},
            {"id": "madn.spaces", "persistentWorkspaces": WORKSPACES}, {"id": "madn.menubar"}]
    right = [{"id": s} for s in ("omarchy.audio", "madn.battery", "omarchy.network", "madn.controls", "madn.clock")]
    layout = dict(left=left, right=right, center=[], centerBegin=[], centerEnd=[], tray=[])
    config = dict(version=1, disabledPlugins=["omarchy.dock", "omarchy.local-models", "omarchy.lock",
                                             "omarchy.idle", "omarchy.agents", "omarchy.clipboard"],
                  plugins=[{"id": "madn.tahoedock"}], bar=dict(position="top", layout=layout),
                  dock=dict(position="bottom", visibility="always", pinned=pins))
    (conf / "shell.json").write_text(json.dumps(config))
    shutil.copyfile(source / "shell.toml", conf / "shell.toml")
    width, height = map(int, SIZE.split("x"))
    (folder / "sway.conf").write_text(f"output * mode {width}x{height}\n")
    (folder / "rt").mkdir(mode=0o700)
    (folder / "bin").mkdir()
    for command in ("secret-tool", "hyprctl", "systemctl", "notify-send"):
        (folder / "bin" / command).symlink_to("/usr/bin/false")


@unittest.skipUnless((OMARCHY / "shell/shell.qml").exists() and all(map(shutil.which, TOOLS))
                     and os.geteuid() != 0, "Needs Omarchy, headless sway, grim, dbus and Quickshell")
class EdgeChanges(unittest.TestCase):
    def test_live_rotation(self):
        with tempfile.TemporaryDirectory(prefix="tahoe-bar-", dir="/tmp") as tmp:
            folder = Path(tmp)
            prepare(folder)
            env = dict(HOME=tmp, XDG_CONFIG_HOME=f"{tmp}/.config", XDG_RUNTIME_DIR=f"{tmp}/rt",
                       DBUS_SYSTEM_BUS_ADDRESS=f"unix:path={tmp}/absent", USER="test",
                       PATH=f"{tmp}/bin:/usr/bin:{OMARCHY}/bin",
                       XDG_STATE_HOME=f"{tmp}/.local/state", XDG_DATA_HOME=f"{tmp}/.local/share",
                       LANG="C.UTF-8", OMARCHY_PATH=str(OMARCHY), QS_DISABLE_CRASH_HANDLER="1",
                       WLR_BACKENDS="headless", WLR_RENDERER="pixman", QT_QPA_PLATFORM="wayland")
            result = subprocess.run(["dbus-run-session", "--", "bash", "-c", SESSION],
                                    cwd=tmp, env=env, capture_output=True, text=True, timeout=30)
            if result.returncode:
                logs = "".join(f.read_text(errors="replace")[-2000:] for f in folder.glob("*.log"))
                self.fail(result.stdout[-800:] + result.stderr[-800:] + logs)
            if "TAHOE_BAR_CAPTURES" in os.environ:
                for path in folder.glob("*.png"):
                    shutil.copy(path, os.environ["TAHOE_BAR_CAPTURES"])
            checks = json.loads((folder / "visibility.json").read_text())
            self.assertEqual(len(checks), 24)
            for check in checks:
                with self.subTest(visibility=check):
                    visible = check["full"] < 2
                    self.assertEqual(check["shown"], visible)
                    hidden = check["mode"] == "hidden" or (check["mode"] == "first-app" and check["busy"])
                    self.assertEqual(check["content"], visible and not hidden)
            for bar, dock in (("start", "bottom"), ("left", "right"), ("right", "left"),
                              ("bottom", "top"), ("top", "bottom")):
                with self.subTest(bar=bar, dock=dock):
                    config = json.loads((folder / f"config-{bar}.json").read_text())
                    self.assertEqual(config["bar"]["position"], "top" if bar == "start" else bar)
                    self.assertEqual(config["dock"]["position"], dock)
                    panel = json.loads((folder / f"dock-{bar}.json").read_text())
                    self.assertTrue(panel["visible"])
                    self.assertEqual(panel["position"], dock)
                    self.assertEqual(panel["h"] > panel["w"], dock in ("left", "right"))
                    for start, size, extent in (("x", "w", "width"), ("y", "h", "height")):
                        self.assertGreaterEqual(panel[start], 0)
                        self.assertLessEqual(panel[start] + panel[size], panel[extent] + 1)
                    rows = json.loads((folder / f"bar-{bar}.json").read_text())
                    visible = [r for r in rows if r["visible"]]
                    self.assertTrue({"madn.apple", "madn.layout", "madn.spaces", "madn.controls",
                                     "madn.menubar", "madn.clock"}.issubset({r["id"] for r in visible}))
                    axis, length = ("y", "height") if bar in ("left", "right") else ("x", "width")
                    previous = "start"
                    end = 0
                    for r in sorted(visible, key=lambda v: v[axis]):
                        self.assertGreaterEqual(r[axis], end - 1, f"{previous} overlaps {r['id']}")
                        previous, end = r["id"], r[axis] + r[length]
                    width, height = map(int, SIZE.split("x"))
                    self.assertLessEqual(end, height if axis == "y" else width)


if __name__ == "__main__":
    unittest.main()
