"""Exercise the installed doctor against a disposable desktop and stub IPC."""
import json
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

DOCTOR = Path(__file__).resolve().parents[1] / "home/.local/bin/tahoe-doctor"


class Doctor(unittest.TestCase):
    def put(self, rel, body="", executable=False):
        path = self.home / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(body)
        if executable:
            path.chmod(0o755)
        return path

    def setUp(self):
        fixture = tempfile.TemporaryDirectory()
        self.addCleanup(fixture.cleanup)
        self.home = Path(fixture.name)
        fake_process = self.home / "qs"
        shutil.copy2("/usr/bin/sleep", fake_process)
        self.process = subprocess.Popen([fake_process, "30"])
        self.addCleanup(self.process.wait)
        self.addCleanup(self.process.terminate)
        self.put("runtime/tahoe-switcher.pid", str(self.process.pid))
        self.put("running", json.dumps([{"pid": self.process.pid}]))
        self.put("monitors", '[{"name":"DP","x":-1600,"y":0,"width":1920,"height":1080,"scale":1.2}]')
        self.put("layers", '{"DP":{"levels":{"2":[{"namespace":"omarchy-bar","x":-1600,"y":0,"w":1600,"h":24}]}}}')
        self.put("shortcuts", json.dumps([{"name": "tahoe:switcher-" + key}
                                         for key in ("commit", "cancel", "next", "prev")]))
        self.put("binds", '[{"key":"TAB","modmask":8},{"key":"TAB","modmask":9}]')
        self.put(".local/bin/hyprctl", """#!/bin/bash
case "$1" in
  monitors|layers|binds) cat "$HOME/$1" ;;
  globalshortcuts) cat "$HOME/shortcuts" ;;
  configerrors) if [[ -f $HOME/errors ]]; then cat "$HOME/errors"; fi ;;
  version) echo "fixture" ;;
  *) exit 1 ;;
esac
""", True)
        self.put(".local/bin/qs", """#!/bin/bash
case "$*" in
  --version) echo "0.3.2" ;;
  list*) cat "$HOME/running" ;;
  *"shell ping") echo ok ;;
  *"shell modules") cat "$HOME/modules" ;;
  *"ipc show") cat "$HOME/methods" ;;
  *) exit 1 ;;
esac
""", True)
        self.put(".local/bin/omarchy", """#!/bin/bash
[[ "$*" == 'plugin list' ]] || exit 1
printf '%s enabled\\n' madn.{apple,battery,clock,controls,layout,menubar,spaces,tahoedock}
""", True)
        for launcher in ("tahoe-shell", "tahoe-files", "desktop-search", "tahoe-menu",
                         "tahoe-quicklook", "pcmanfm-qt", "file", "omarchy-hyprland-monitor-persist"):
            self.put(".local/bin/" + launcher, "#!/bin/sh\nexit 1\n", True)
        for name in ("post-boot.d/tahoe-doctor", "post-update.d/tahoe-doctor", "theme-set.d/tahoe-gtk"):
            self.put(".config/omarchy/hooks/" + name, "", True)
        for name in ("gtk-apply", "search/find-files", "search/focus-window", "search/spotlight-sources"):
            self.put(".local/share/tahoe/" + name, "", True)
        for name in ("CommandMenu.qml", "Search.qml", "shell/settings.qml", "shell/shell.qml",
                     "shell/quicklook.qml", "shell/tools/preview.py", "finder-selected.py", "shell/services/WidgetLayout.js"):
            self.put(".local/share/tahoe/" + name)
        self.put(".local/share/applications/madn-finder.desktop", "Exec=tahoe-files")
        self.put(".local/share/applications/tahoe-settings.desktop", "Exec=tahoe-shell settings")
        self.put(".local/share/file-manager/actions/tahoe-quicklook.desktop", "Exec=tahoe-quicklook -- %f")
        self.put(".config/hypr/hyprland.lua", 'pcall(require, "hypr.tahoe")\ntahoe.before\ntahoe.after()')
        self.put(".config/hypr/tahoe.lua", "^tahoe-(")
        self.put(".config/hypr/autostart.lua", 'o.launch_on_start("tahoe-shell start")')
        self.put(".config/hypr/monitors.lua", "omarchy_monitor_panel_settings = true")
        self.put(".config/omarchy/shell.json", "{}")
        for plugin in "apple battery clock controls layout menubar spaces tahoedock".split():
            self.put(".config/omarchy/plugins/madn." + plugin + "/manifest.json", "{}")
        self.put(".local/state/omarchy/current/theme/colors.toml", 'mode = "dark"\naccent = "#123456"')
        self.put(".local/state/omarchy/current/theme.generation")
        self.put("omarchy/default/hypr/monitor-settings.lua")
        modules = {"notch": ("Notch", "toggle"), "switcher": ("Switcher", "state"),
                   "overview": ("Overview", "toggle"), "notifcenter": ("NotifCenter", "toggle"),
                   "desktop": ("Desktop", "selected")}
        self.put("modules", "\n".join(name + " loaded" for name in modules))
        self.put("methods", "target shell\n  function modules(): string\n" + "\n".join(
            f"target {name}\n  function {method}(): void" + ("\n  function state(): string" if name == "overview" else "") for name, (_, method) in modules.items()))
        for name, (entry, _) in modules.items():
            self.put(f".local/share/tahoe/shell/modules/{name}/{entry}.qml")

    def check(self, fail=False):
        result = subprocess.run([DOCTOR, "--no-repair"], timeout=10, env={
            "PATH": "/usr/bin:/bin", "HOME": str(self.home),
            "HYPRLAND_INSTANCE_SIGNATURE": getattr(self, "signature", ""),
            "XDG_RUNTIME_DIR": str(self.home / "runtime"), "OMARCHY_PATH": str(self.home / "omarchy"),
        }, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        self.assertEqual(result.returncode, int(fail), result.stdout)
        return result.stdout

    def test_bar(self):
        self.assertIn("no history created yet", self.check())
        layers = self.home / "layers"
        self.put("layers", layers.read_text().replace("-1600", "50"))
        self.assertIn("FAIL  bar surface", self.check(True))
        flag = self.put(".local/state/omarchy/toggles/bar-off")
        self.assertIn("hidden by preference", self.check())
        self.assertTrue(flag.exists())

    def test_expected_modules_and_ipc(self):
        modules = self.home / "modules"
        self.put("modules", modules.read_text().replace("switcher loaded", "switcher off"))
        self.assertIn("FAIL  switcher module", self.check(True))
        self.put(".config/tahoe/shell-config.json", '{"modules":{"switcher":false}}')
        self.assertIn("disabled in settings", self.check())
        methods = self.home / "methods"
        self.put("methods", methods.read_text().replace("target overview", "target old"))
        self.assertIn("FAIL  overview IPC", self.check(True))
        self.put("modules", modules.read_text().replace("overview loaded", ""))
        self.assertIn("FAIL  overview module", self.check(True))

    def test_registration_and_stale_session(self):
        shutil.rmtree(self.home / ".config/omarchy/plugins")
        result = self.check(True)
        self.assertEqual(result.count("missing plugin manifest"), 8)
        self.put(".local/bin/hyprctl", "#!/bin/bash\nexit 1\n", True)
        self.signature = "obsolete"
        self.assertIn("compositor is unreachable", self.check(True))

    def test_unresponsive_session(self):
        script = self.home / ".local/bin/qs"
        self.put(".local/bin/qs", script.read_text().replace("echo ok", "sleep 30"), True)
        self.assertIn("not answering IPC", self.check(True))

    def test_pid_registration_and_privacy(self):
        self.put("runtime/tahoe-switcher.pid", "999999999")
        self.put("shortcuts", "[]")
        self.put("errors", "sensitive window name")
        self.put(".config/hypr/monitors.lua", "omarchy_monitor_panel_settings = false")
        (self.home / ".local/share/tahoe/shell/tools/preview.py").unlink()
        result = self.check(True)
        for item in ("FAIL  switcher PID", "FAIL  Alt+Tab registration", "temporary", "preview.py"):
            self.assertIn(item, result)
        self.assertNotIn("sensitive window name", result)


if __name__ == "__main__":
    unittest.main()
