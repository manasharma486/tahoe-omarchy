"""Exercise the real overview on an isolated compositor with synthetic windows.

Set TAHOE_TEST_SHELL to a staged shell directory. Optional TAHOE_OVERVIEW_SIZE
chooses a different test output. Neither keyboard nor pointer uses a live seat.
"""
from contextlib import ExitStack
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import time
import unittest

if __package__:
    from .overview.pointer import Pointer
else:
    from overview.pointer import Pointer

HERE = Path(__file__).resolve().parent
SOURCE = Path(os.environ.get("TAHOE_TEST_SHELL", HERE.parent / "home/.local/share/tahoe/shell"))
FIXTURES = HERE / "overview"
TOOLS = ("qs", "sway", "wtype", "grim")


def prepare(shell):
    shutil.copytree(SOURCE, shell)
    module = shell / "modules/overview"
    for path in module.glob("*.qml"):
        code = path.read_text().replace("import Quickshell.Hyprland", "")
        code = re.sub(r"\bHyprland\b", "MockHyprland", code)
        # The fixture uses plain records. Its model signals still rebuild the UI,
        # but individual records have no compositor signals to connect to.
        code = re.sub(r"model: MockHyprland\.(toplevels|monitors|workspaces)\b", "model: []", code)
        if path.name == "OverviewWindow.qml":
            code = code.replace("id: win\n", '''id: win
    Binding { target: MockHyprland; property: "scene"; value: win.contentItem }
''', 1)
        path.write_text(code)
    shutil.copyfile(FIXTURES / "shell.qml", shell / "shell.qml")
    shutil.copyfile(FIXTURES / "MockHyprland.qml", module / "MockHyprland.qml")


@unittest.skipUnless(os.geteuid() and all(map(shutil.which, TOOLS)),
                     "Needs Quickshell, headless sway, wtype and grim as an unprivileged user")
class Overview(unittest.TestCase):
    def test_keyboard_drag_and_undo(self):
        width, height = map(int, os.environ.get("TAHOE_OVERVIEW_SIZE", "1280x720").split("x"))
        with tempfile.TemporaryDirectory(dir="/tmp") as tmp, ExitStack() as stack:
            home = Path(tmp)
            shell = home / "shell"
            prepare(shell)
            (home / "shell-config.json").write_text('{"appearance":{"reduceMotion":true}}')
            (home / "sway.conf").write_text(f"output * mode {width}x{height}\nseat seat0 fallback true\n")
            env = dict(HOME=tmp, XDG_RUNTIME_DIR=tmp, TAHOE_CONFIG_DIR=tmp, PATH="/usr/bin",
                       WLR_BACKENDS="headless", WLR_HEADLESS_OUTPUTS="1", WLR_RENDERER="pixman",
                       DBUS_SESSION_BUS_ADDRESS=f"unix:path={tmp}/absent",
                       DBUS_SYSTEM_BUS_ADDRESS=f"unix:path={tmp}/absent",
                       LANG="C.UTF-8", QT_QPA_PLATFORM="wayland")
            log = home / "session.log"
            stream = stack.enter_context(log.open("wb"))

            def start(*cmd):
                p = stack.enter_context(subprocess.Popen(cmd, cwd=tmp, env=env,
                                                        stdout=stream, stderr=subprocess.STDOUT))
                stack.callback(p.terminate)
                return p

            def run(*cmd):
                return subprocess.run(cmd, cwd=tmp, env=env, timeout=4, check=True,
                                      text=True, stdout=subprocess.PIPE, stderr=stream).stdout

            def ipc(method, target="overview"):
                return run("qs", "-p", str(shell), "ipc", "call", target, method)

            def await_state(predicate, method="state", target="overview"):
                deadline = time.monotonic() + 5
                result = None
                while time.monotonic() < deadline and qs.poll() is None:
                    try:
                        result = json.loads(ipc(method, target))
                        if predicate(result):
                            return result
                    except (subprocess.CalledProcessError, json.JSONDecodeError):
                        pass
                    time.sleep(.08)
                self.fail(f"{target}.{method}: {result!r}\n{log.read_text(errors='replace')[-2000:]}")

            start("sway", "--unsupported-gpu", "-c", str(home / "sway.conf"))
            for _ in range(60):
                socket = next((f for f in home.glob("wayland-*") if f.is_socket()), None)
                if socket:
                    break
                time.sleep(.05)
            self.assertIsNotNone(socket, log.read_text(errors="replace"))
            env["WAYLAND_DISPLAY"] = socket.name
            pointer = Pointer(socket, width, height)
            stack.callback(pointer.close)
            qs = start("qs", "-n", "-p", str(shell), "--no-color")
            await_state(lambda s: not s["opened"])
            ipc("open")
            await_state(lambda s: s["opened"] and not s["counts"]["windows"])
            ipc("close")
            await_state(lambda s: not s["visible"])
            ipc("populate", "fixture")
            ipc("windows")
            await_state(lambda s: s["counts"]["shownWindows"] == 4)
            run("wtype", "-s", "150", "atlas")
            await_state(lambda s: s["mode"] == "filter" and s["counts"]["shownWindows"] == 1)
            run("wtype", "-s", "100", "-k", "Escape", "-s", "80", "-M", "ctrl", "-k", "g", "-m", "ctrl")
            await_state(lambda s: s["view"] == "groups" and s["counts"]["shownGroups"] == 3)
            targets = await_state(lambda t: "pile" in t and "desktop" in t, "targets", "fixture")
            x, y = targets["pile"]
            u, v = targets["desktop"]
            before = json.loads(ipc("state", "fixture"))
            pointer.move(x, y)
            pointer.button(True)
            for i in range(1, 7):
                pointer.move(x + (u - x) * i / 6, y + (v - y) * i / 6)
            await_state(lambda s: s["mode"] == "drag")
            self.assertFalse(json.loads(ipc("state", "fixture"))["dispatches"])
            run("grim", str(home / "drag.png"))
            pointer.button(False)
            await_state(lambda s: s["undo"] == 2 and s["toast"])
            after = json.loads(ipc("state", "fixture"))
            self.assertEqual(after["positions"], dict(before["positions"], **{"0x1000": 2, "0x1002": 2}))
            self.assertEqual(len(after["dispatches"]), 2)
            run("wtype", "-s", "100", "-M", "ctrl", "-k", "z", "-m", "ctrl")
            await_state(lambda s: not s["undo"])
            restored = json.loads(ipc("state", "fixture"))
            self.assertEqual(restored["positions"], before["positions"])
            self.assertEqual(len(restored["dispatches"]), 4)
            errors = re.findall(r"^.*(?:TypeError|ReferenceError|Binding loop|Unable to assign).*$",
                                log.read_text(errors="replace"), re.M)
            self.assertFalse(errors, errors[:5])


if __name__ == "__main__":
    unittest.main()
