"""Rotate the desktop between two private headless outputs, with no live IPC."""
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

SOURCE = Path(os.environ.get("TAHOE_TEST_SHELL", Path(__file__).resolve().parents[1]
                             / "home/.local/share/tahoe/shell"))


@unittest.skipUnless(os.geteuid() and all(shutil.which(x) for x in ("sway", "swaymsg", "qs")),
                     "Requires headless sway and Quickshell as an unprivileged user")
class WidgetOutputs(unittest.TestCase):
    def test_reconnect(self):
        with tempfile.TemporaryDirectory(dir="/tmp") as tmp, ExitStack() as stack:
            home = Path(tmp)
            (home / "Desktop").mkdir()
            core = home / "config/core"
            core.mkdir(parents=True)
            (core / "desktop-seeded").touch()
            shell = home / "shell"
            shutil.copytree(SOURCE, shell)
            env = dict(HOME=tmp, XDG_RUNTIME_DIR=tmp, PATH="/usr/bin", LANG="C.UTF-8",
                       WLR_BACKENDS="headless", WLR_HEADLESS_OUTPUTS="1", WLR_RENDERER="pixman",
                       QT_QUICK_BACKEND="software", QT_QPA_PLATFORM="wayland",
                       TAHOE_ONLY="desktop", TAHOE_CONFIG_DIR=str(core.parent),
                       DBUS_SESSION_BUS_ADDRESS=f"unix:path={tmp}/missing",
                       DBUS_SYSTEM_BUS_ADDRESS=f"unix:path={tmp}/missing")

            def start(*args, output=subprocess.DEVNULL):
                p = stack.enter_context(subprocess.Popen(args, cwd=tmp, env=env,
                                                        stdout=output, stderr=subprocess.STDOUT))
                stack.callback(p.terminate)

            def run(*args):
                return subprocess.run(args, cwd=tmp, env=env, text=True, timeout=3,
                                      stdout=subprocess.PIPE, stderr=subprocess.STDOUT).stdout

            (home / "sway.conf").write_text("output * mode 1440x900\n")
            start("sway", "--unsupported-gpu", "-c", str(home / "sway.conf"))
            for _ in range(60):
                ipc = next(home.glob("sway-ipc*.sock"), None)
                socket = next((f for f in home.glob("wayland-*") if f.is_socket()), None)
                if ipc and socket:
                    break
                time.sleep(.05)
            self.assertTrue(ipc and socket, "Private sway failed to start")
            env["WAYLAND_DISPLAY"] = socket.name

            def sway(*args):
                return run("swaymsg", "-s", str(ipc), "-r", *args)

            def outputs():
                return {o["name"]: o for o in json.loads(sway("-t", "get_outputs"))}

            primary, = outputs()
            sway("create_output")
            target, = outputs().keys() - {primary}
            sway("output", target, "mode", "960x540", "position", "1440", "0", "scale", "1.25")
            config = core.parent / "shell-config.json"
            config.write_text(json.dumps({"desktop": {"screen": target}, "appearance": {"reduceMotion": True}}))
            widgets = core / "widgets.json"
            layout = {"desktop": [dict(id="edge", type="weather", size="m", theme="glass", x=550, y=100)]}
            widgets.write_text(json.dumps(layout))
            # The service can select a new screen while Wayland has already
            # destroyed the gallery surface. Instrument the gallery in this
            # private copy only. Request fresh frames and observe the actual
            # Qt window's output when the renderer swaps a frame.
            gallery = shell / "modules/desktop/widgets/WidgetGallery.qml"
            source = gallery.read_text()
            marker = 'WlrLayershell.namespace: "tahoe-widgets-gallery"'
            self.assertEqual(source.count(marker), 1)
            gallery.write_text(source.replace(marker, marker + """
            Rectangle {
                id: pulse
                width: 1
                height: 1
                z: 1000
                color: tick ? "white" : "black"
                property bool tick: false
                Timer {
                    running: true
                    repeat: true
                    interval: 150
                    onTriggered: pulse.tick = !pulse.tick
                }
                Connections {
                    target: pulse.Window.window
                    function onFrameSwapped() {
                        console.info("gallery-frame", pulse.Screen.name)
                    }
                }
            }
"""))
            log = home / "gallery.log"
            start("qs", "-n", "-p", str(shell), "--no-color",
                  output=stack.enter_context(log.open("wb")))

            def gallery_frame(screen):
                # Ignore all frames produced before the latest placement.
                with log.open("rb") as frames:
                    frames.seek(0, os.SEEK_END)
                    deadline = time.monotonic() + 8
                    while time.monotonic() < deadline:
                        if any(line.rstrip().endswith(b"gallery-frame " + screen.encode()) for line in frames):
                            return
                        time.sleep(.1)
                self.fail(f"No gallery frame on {screen}: {log.read_text()[-1200:]}")

            def desktop(method):
                return run("qs", "-p", str(shell), "ipc", "call", "desktop", method)

            def placement(screen):
                deadline = time.monotonic() + 6
                while time.monotonic() < deadline:
                    status = desktop("status")
                    listing = desktop("list")
                    match = re.search(r"\bedge\b[^\n]*?(\d+)\s*,\s*(\d+)", listing)
                    if screen in status and match:
                        xy = tuple(map(int, match.groups()))
                        if (screen == primary and xy == (550, 100)) or (screen == target and xy[0] < 550):
                            return xy
                    time.sleep(.1)
                self.fail(f"Expected placement on {screen}: {status!r} {listing!r}")

            projected = placement(target)
            self.assertEqual(desktop("gallery").strip(), "open")
            gallery_frame(target)
            self.assertAlmostEqual(outputs()[target]["scale"], 1.25)
            # Disable/enable retains the connector name, unlike sway's unplug/create_output.
            sway("output", target, "disable")
            placement(primary)
            gallery_frame(primary)
            self.assertEqual(json.loads(config.read_text())["desktop"]["screen"], target)
            sway("output", target, "enable")
            self.assertEqual(placement(target), projected)
            gallery_frame(target)
            self.assertEqual(desktop("gallery").strip(), "closed")
            self.assertAlmostEqual(outputs()[target]["scale"], 1.25)
            self.assertEqual(json.loads(widgets.read_text()), layout)


if __name__ == "__main__":
    unittest.main()
