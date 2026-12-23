"""Check Finder launch arguments, palette, and menu lookup in a fixture home."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

HOME = Path(os.environ.get("TAHOE_TEST_HOME", Path(__file__).resolve().parents[1] / "home"))


class Finder(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name) / "sample user's home"
        self.profile = self.home / ".config/pcmanfm-qt/tahoe"
        shutil.copytree(HOME / ".config/pcmanfm-qt/tahoe", self.profile)
        self.source = self.profile_state()
        self.styles = self.home / ".local/share/tahoe"
        self.styles.mkdir(parents=True)
        shutil.copy2(HOME / ".local/share/tahoe/finder.qss", self.styles)
        self.menu = self.home / "system/menus"
        self.menu.mkdir(parents=True)
        (self.menu / "lxqt-applications.menu").touch()
        self.theme = self.home / ".local/state/omarchy/current/theme/colors.toml"
        self.theme.parent.mkdir(parents=True)
        self.env = dict(HOME=str(self.home), PATH=f"{self.home}:/usr/bin",
                        XDG_CONFIG_DIRS=str(self.menu.parent), XDG_MENU_PREFIX="hyprland-",
                        XDG_RUNTIME_DIR=str(self.home / "run"))
        app = self.home / "pcmanfm-qt"
        app.write_text("""#!/usr/bin/python3 -I
import json, os, sys
print(json.dumps([os.environ['XDG_MENU_PREFIX'], os.environ['QTENGINE_CONFIG'], sys.argv[1:]]))
""")
        app.chmod(0o755)

    def profile_state(self):
        return {p: p.read_bytes() for p in self.profile.rglob("*") if p.is_file()}

    def test_launch(self):
        name = str(self.home / "Report O'Brien & 50% € #1.txt")
        for mode, title, text in [("light", "#eef1f7", "#1b2535"), ("dark", "#292b32", "#e8e8ed")]:
            self.theme.write_text(f'mode = "{mode}"\n')
            prefix, config, args = json.loads(subprocess.check_output(
                [HOME / ".local/bin/tahoe-files", name], env=self.env, text=True, timeout=3))
            self.assertEqual(prefix, "lxqt-")
            self.assertEqual(args[:3], ["-p", "tahoe", "-stylesheet"])
            self.assertEqual(args[4:], ["-n", "--", name])
            qss = Path(args[3]).read_text()
            self.assertIn(f"QToolBar {{ background: {title}", qss)
            self.assertIn(f"QWidget {{ color: {text}", qss)
            self.assertNotIn("@icons@", qss)
            self.assertNotIn("@TAHOE_HOME@", qss)
            palette = Path(json.loads(Path(config).read_text())["theme"]["colorScheme"])
            self.assertIn("BackgroundNormal=0,100,204", palette.read_text())
            self.assertEqual(self.profile_state(), self.source)

    def test_xdg_places_and_custom_profile(self):
        config = self.home / 'my config'
        data = self.home / 'my data'
        state = self.home / 'my state'
        shutil.move(self.home / '.config', config)
        shutil.move(self.home / '.local/share', data)
        shutil.move(self.home / '.local/state', state)
        self.env.update(XDG_CONFIG_HOME=str(config), XDG_DATA_HOME=str(data), XDG_STATE_HOME=str(state))
        (self.menu / "hyprland-applications.menu").touch()
        folder = self.home / "Mes téléchargements"
        folder.mkdir()
        mock = self.home / "xdg-user-dir"
        mock.write_text('#!/bin/sh\n[ "$1" = DOWNLOAD ] && echo "$HOME/Mes téléchargements"\n')
        mock.chmod(0o755)
        (state / "omarchy/current/theme/colors.toml").write_text('mode="light"')
        prefix, _, args = json.loads(subprocess.check_output(
            [HOME / ".local/bin/tahoe-files", "--place", "DOWNLOAD"], env=self.env, text=True, timeout=3))
        self.assertEqual(prefix, "hyprland-")
        self.assertEqual(args[-1], str(folder))
        self.assertIn("QToolBar { background: #eef1f7", Path(args[3]).read_text())
        self.assertFalse((self.home / ".config").exists())

    def test_context_action(self):
        entry = (HOME / ".local/share/file-manager/actions/tahoe-quicklook.desktop").read_text().splitlines()
        for field in ("Schemes=file;", "SelectionCount==1", "Exec=tahoe-quicklook -- %f"):
            self.assertIn(field, entry)


if __name__ == "__main__":
    unittest.main()
