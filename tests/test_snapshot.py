"""Use a fake source, destination and Omarchy executable. Never touch a desktop."""
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import snapshot as s


def put(path, value="test\n"):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(value)


class Snapshot(unittest.TestCase):
    def setUp(self):
        self.enterContext(patch.dict(s.os.environ, {key: "" for key in s.XDG}))
        self.extra_env = {}
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        base = Path(temp.name)
        self.source, self.target, self.repo = base / "source", base / "target home", base / "repo"
        self.repo.mkdir()
        self.target.mkdir()
        for filename in ("snapshot.py",):
            shutil.copy2(s.REPO / filename, self.repo)
        self.bin = base / "bin"
        put(self.bin / "omarchy", '#!/bin/sh\n[ "$*" = version ] || exit 9\necho fixture\n')
        (self.bin / "omarchy").chmod(0o755)
        for name in s.PATHS:
            if name.startswith(s.PLUGINS):
                put(self.source / name / "manifest.json", json.dumps(
                    {"id": Path(name).name, "entryPoints": {"barWidget": "Test.qml"}}))
                put(self.source / name / "Test.qml")
                continue
            elif name == ".themes/WhiteSur-Dark":
                for link in s.GTK:
                    put(self.source / s.ADW / Path(link).name)
                continue
            elif name == ".local/share/tahoe":
                for entry in s.RUNTIME_FILES:
                    put(self.source / name / entry)
                for entry in ("gtk-apply", *s.SEARCH_HELPERS):
                    (self.source / name / entry).chmod(0o755)
                continue
            path = self.source / name
            put(path, "{}\n" if name.endswith(".json") else "fixture\n")
            if name.startswith((".local/bin/", ".config/omarchy/hooks/")):
                path.chmod(0o755)
        put(self.source / ".config/hypr/hyprland.lua", "require('hypr.tahoe')\n")
        put(self.source / ".local/share/applications/madn-finder.desktop",
            f"Exec={self.source}/.local/bin/tahoe-files %U\n")
        put(self.source / s.FINDER / "settings.conf", "TabPaths=/home/personal\n")
        put(self.source / ".config/tahoe/core/notes.json", "private")
        put(self.source / ".local/share/tahoe/test.bak.123", "private")
        put(self.source / ".local/share/tahoe/.env", "private")
        put(self.source / ".local/share/tahoe/notes.json", "private")
        put(self.source / s.BAR, '{"private":true}')
        put(self.source / ".local/state/omarchy/current/background", "placeholder")
        bg = self.source / ".local/state/omarchy/current/background"
        bg.unlink()
        put(self.source / "private name.jpg", "image")
        bg.symlink_to(self.source / "private name.jpg")

    def invoke(self, script, *args, fail=False):
        home = self.source if script == "capture" else self.target
        env = {"HOME": str(home), "USER": "someone-else", "PATH": f"{self.bin}:/usr/bin:/bin",
               "OMARCHY_PATH": str(self.bin.parent / "custom omarchy"), "XDG_DATA_DIRS": str(self.bin.parent / "share")}
        env.update(self.extra_env)
        result = subprocess.run([sys.executable, "-B", self.repo / "snapshot.py", script, *args], env=env,
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        self.assertEqual(result.returncode != 0, fail, result.stdout)
        return result.stdout

    def test_database_icons_are_assets_but_databases_are_private(self):
        source = self.source / ".local/share/tahoe"
        names = ("cache.sqlite", "data.sqlite3", "state.sqlite3-wal", "notes.db", "notes.db-shm")
        for name in names:
            put(source / name, "private")
        icon = "application-vnd.sqlite3.svg"
        put(source / icon, "<svg/>")
        self.invoke("capture")
        copied = self.repo / "home/.local/share/tahoe"
        self.assertTrue((copied / icon).is_file())
        for name in names:
            self.assertFalse((copied / name).exists())

    def test_incomplete_assets_stop_before_copy(self):
        self.invoke("capture")
        root = self.repo / "home"
        grid = root / s.TAHOE / "shell/modules/overview/WindowGrid.qml"
        grid.unlink()
        report = json.loads(self.invoke("install", "--files-only", "--check", "--json", fail=True))
        self.assertIn("WindowGrid.qml", str(report["errors"]))
        put(grid)
        (root / s.PLUGINS / s.MADN[0] / "Test.qml").unlink()
        self.assertIn("entry point", self.invoke("install", "--files-only", fail=True))
        self.assertFalse((self.target / ".macos-backup").exists())

    def test_privacy_and_capture_failure(self):
        root = self.repo / "home"
        self.invoke("capture", "--dry-run")
        self.assertFalse(root.exists())
        self.invoke("capture")
        self.assertFalse((root / ".config/tahoe/core").exists())
        self.assertFalse((root / ".local/share/tahoe/.env").exists())
        self.assertFalse((root / ".local/share/tahoe/notes.json").exists())
        self.assertFalse((root / ".local/share/tahoe/test.bak.123").exists())
        self.assertNotIn("personal", (root / s.FINDER / "settings.conf").read_text())
        self.assertNotIn("private", (root / s.BAR).read_text())
        self.assertIn(s.DEFAULT_BG, (self.repo / "state.env").read_text())
        self.invoke("capture", "--include-wallpaper")
        self.assertEqual((root / s.WALL / "4-current.jpg").read_text(), "image")
        put(self.source / ".config/hypr/tahoe.lua", "api_" + "key='privateexample'\n")
        self.invoke("capture", fail=True)
        self.assertEqual((root / s.WALL / "4-current.jpg").read_text(), "image")
        self.assertNotIn("private", (root / ".config/hypr/input.lua").read_text())

    def test_portable_install(self):
        for name in s.HARDWARE:
            put(self.source / name, "HDMI-A-1 1920x1080 private macro")
        put(self.source / ".local/share/tahoe/MenuData.qml",
            'import "file:///usr/share/omarchy/shell/plugins/menu/MenuModel.js" as Model')
        self.invoke("capture")
        for name in s.HARDWARE:
            self.assertNotIn("HDMI", (self.repo / "home" / name).read_text())
        old = {"dock": {"pinned": ["missing-browser", "terminal.desktop", "hidden"]},
               "bar": {"layout": {"left": [{"id": "local.clock", "custom": 3}]}},
               "idle": {"lock": 450}}
        put(self.target / s.BAR, json.dumps(old))
        put(self.target / s.PLUGINS / "local.clock/manifest.json", "{}")
        put(self.target / s.ENTRY, s.BASE + "-- local window rules\n")
        put(self.target / s.HARDWARE[2], "local monitor override")
        put(self.target / s.HARDWARE[1], "local shortcut")
        desktop = "[Desktop Entry]\nType=Application\nName=Terminal\nExec=true\n"
        put(self.target / ".local/share/applications/Terminal.desktop", desktop)
        put(self.target / ".local/share/applications/hidden.desktop", desktop + "Hidden=true\n")
        self.invoke("install", "--files-only", "--theme", "tahoe-light", "--scale", "1.6", "--keyboard", "fr,de")
        self.assertEqual((self.target / s.HARDWARE[2]).read_text(), "local monitor override")
        self.assertEqual((self.target / s.HARDWARE[1]).read_text(), "local shortcut")
        self.assertIn('kb_layout = "fr,de"', (self.target / s.HARDWARE[0]).read_text())
        self.assertIn("local window rules", (self.target / s.ENTRY).read_text())
        self.assertIn("custom%20omarchy", (self.target / ".local/share/tahoe/MenuData.qml").read_text())
        bar = json.loads((self.target / s.BAR).read_text())
        self.assertEqual(bar["dock"]["pinned"], ["madn-finder", "Terminal"])
        self.assertIn({"id": "local.clock", "custom": 3}, bar["bar"]["layout"]["left"])
        self.assertEqual(bar["idle"], old["idle"])
        self.assertIn("Files already match", self.invoke("install", "--files-only", "--theme", "tahoe-light", "--dry-run"))

    def test_reinstall_keeps_a_side_bar_and_widget_options(self):
        self.invoke("capture")
        old = {"plugins": [{"id": "madn.tahoedock"}],
               "dock": {"position": "bottom", "visibility": "always"},
               "bar": {"position": "left", "background": "glassy",
                       "layout": {"left": [{"id": "madn.spaces", "persistentWorkspaces": 7}]}}}
        put(self.target / s.BAR, json.dumps(old))
        self.invoke("install", "--files-only")
        result = json.loads((self.target / s.BAR).read_text())
        self.assertEqual(result["bar"]["position"], "left")
        self.assertEqual(result["bar"]["background"], "glassy")
        self.assertIn(old["bar"]["layout"]["left"][0], result["bar"]["layout"]["left"])
        self.assertIn("Files already match", self.invoke("install", "--files-only", "--dry-run"))

    def test_relocated_app_roots_and_preserved_preferences(self):
        self.invoke("capture")
        config, data = self.target / "my config", self.target / "app data"
        self.extra_env.update(XDG_CONFIG_HOME=str(config), XDG_DATA_HOME=str(data),
                              XDG_STATE_HOME=str(self.target / "session state"))
        profile = config / "pcmanfm-qt/tahoe/settings.conf"
        put(profile, "Terminal=local-terminal")
        put(config / "tahoe/shell-config.json", '{"modules":{"desktop":false}}')
        put(self.target / s.BAR, '{"plugins":[{"id":"madn.tahoedock"}],"dock":{"visibility":"first-app"}}')
        self.invoke("install", "--files-only")
        self.assertEqual(profile.read_text(), "Terminal=local-terminal")
        engine = json.loads((profile.parent / "qtengine.json").read_text())
        self.assertEqual(engine["theme"]["colorScheme"], str(profile.parent / "qtengine.colors"))
        self.assertTrue((config / "gtk-4.0/gtk.css").is_symlink())
        self.assertFalse((self.target / s.CONFIG).exists())
        self.assertTrue((data / "applications/madn-finder.desktop").exists())
        self.assertTrue((data / "file-manager/actions/tahoe-quicklook.desktop").exists())
        self.assertFalse((self.target / ".local/share/applications").exists())
        self.assertEqual(json.loads((self.target / s.BAR).read_text())["dock"]["visibility"], "first-app")
        self.assertIn("Files already match", self.invoke("install", "--files-only", "--dry-run"))
        backup = next((self.target / ".macos-backup").iterdir())
        self.extra_env.clear()
        self.invoke("install", "--restore", str(backup))

    def test_unsafe_root_is_diagnosed_without_writes(self):
        self.invoke("capture")
        self.extra_env["XDG_DATA_HOME"] = str(self.target.parent / "external")
        result = json.loads(self.invoke("install", "--check", "--json", "--files-only", fail=True))
        self.assertIn("XDG_DATA_HOME", str(result["errors"]))
        self.assertFalse(list(self.target.iterdir()))

    def test_preflight(self):
        self.invoke("capture")
        omarchy = self.bin.parent / "custom omarchy"
        for resource in ("default/hypr/bootstrap.lua", "default/hypr/toggles.lua", "shell/plugins/menu/MenuModel.js"):
            put(omarchy / resource)
        put(self.bin / "hyprctl", """#!/bin/bash
case $1 in
 version) echo fixture ;;
 monitors) echo '[{"name":"DP-4","width":3840,"height":2160,"scale":2}]' ;;
 devices) echo '{"keyboards":[{"main":true,"layout":"fr"}]}' ;;
esac
""")
        (self.bin / "hyprctl").chmod(0o755)
        put(self.bin / "pacman", '#!/bin/bash\n[[ "$2" != fd ]] && echo "$2"\n')
        (self.bin / "pacman").chmod(0o755)
        for tool in ("xdg-mime", "gsettings", "fc-cache", "update-desktop-database"):
            (self.bin / tool).symlink_to("/usr/bin/false")
        report = json.loads(self.invoke("install", "--check", "--json", "--theme", "tahoe-light"))
        self.assertTrue(report["ready"])
        self.assertEqual(report["monitors"][0]["scale"], 2)
        self.assertEqual(report["keyboard"], "fr")
        self.assertEqual(report["missing_packages"], ["fd"])
        self.assertIn("tahoe-light/backgrounds/1-tahoe-beach-dusk.jpg", report["background"])
        for flags in (("--scale", "nan"), ("--keyboard", 'en"}'), ("--no-packages",),
                      ("--wallpaper", "../bad.jpg"), ("--theme", "bad-theme")):
            result = json.loads(self.invoke("install", "--check", "--json", *flags, fail=True))
            self.assertTrue(result["errors"])
        for flags in (("--files-only", "--no-packages"), ("--no-theme",)):
            result = json.loads(self.invoke("install", "--check", "--json", *flags))
            self.assertTrue(result["ready"])
        self.assertFalse(list(self.target.iterdir()))

    def test_install_and_restore(self):
        self.invoke("capture")
        put(self.target / s.HARDWARE[0], "local")
        put(self.target / s.AUTO, "-- custom\n")
        put(self.target / s.CONFIG, '{"local":true}')
        put(self.target / s.BAR, '{"plugins":[{"id":"io.voxtype.settings"}]}')
        put(self.target / s.PLUGINS / "io.voxtype.settings/manifest.json", "{}")
        link = self.target / s.GTK[0]
        link.parent.mkdir(parents=True)
        link.symlink_to("old.css")
        self.invoke("install", "--files-only", "--dry-run")
        self.assertFalse((self.target / ".macos-backup").exists())
        self.invoke("install", "--files-only")
        backup = next((self.target / ".macos-backup").iterdir())
        self.assertEqual((backup / "files" / s.GTK[0]).readlink(), Path("old.css"))
        self.assertTrue(link.exists())
        self.assertEqual((self.target / s.HARDWARE[0]).read_text(), "local")
        self.assertIn("custom", (self.target / s.AUTO).read_text())
        self.assertIn("local", (self.target / s.CONFIG).read_text())
        bar = json.loads((self.target / s.BAR).read_text())
        self.assertEqual(bar["bar"]["position"], "top")
        self.assertNotIn("37signals.hey", str(bar))
        self.assertIn("io.voxtype.settings", str(bar))
        self.assertIn(str(self.target), (self.target / ".local/share/applications/madn-finder.desktop").read_text())
        self.assertIn("Files already match", self.invoke("install", "--files-only", "--dry-run"))
        self.invoke("install", "--restore", str(backup))
        self.assertEqual(link.readlink(), Path("old.css"))
        self.assertEqual((self.target / s.AUTO).read_text(), "-- custom\n")
        self.invoke("install", "--files-only", "--full", fail=True)
        self.assertEqual((self.target / s.HARDWARE[0]).read_text(), "local")

    def test_reject_invalid_backups_and_tampering(self):
        unmanaged = self.target / ".macos-backup/tahoe-20000101-120000"
        put(unmanaged / "unrelated", "not part of installation")
        self.invoke("install", "--restore", str(unmanaged), fail=True)
        self.assertFalse((self.target / "unrelated").exists())
        self.invoke("capture")
        put(self.target / s.AUTO, "-- original")
        self.invoke("install", "--files-only")
        backup = next(p for p in unmanaged.parent.iterdir() if p != unmanaged)
        manifest = json.loads((backup / "manifest.json").read_text())
        self.assertIn(s.BAR, manifest["added"])
        self.invoke("install", "--restore-session", str(backup), fail=True)
        self.invoke("install", "--restore", str(backup), "--dry-run")
        put(backup / "files/unrelated")
        self.invoke("install", "--restore", str(backup), fail=True)
        self.assertFalse((self.target / "unrelated").exists())
        (backup / "files/unrelated").unlink()
        put(backup / "files" / s.AUTO, "tampered")
        self.invoke("install", "--restore", str(backup), fail=True)
        self.assertIn(s.START, (self.target / s.AUTO).read_text())

    def test_absolute_link_and_indirect_destination(self):
        self.invoke("capture")
        outside = self.target.parent / "external.css"
        put(outside, "do not modify")
        link = self.target / s.GTK[0]
        link.parent.mkdir(parents=True)
        link.symlink_to(outside)
        self.invoke("install", "--files-only")
        backup = next((self.target / ".macos-backup").iterdir())
        self.assertEqual((backup / "files" / s.GTK[0]).readlink(), outside)
        self.invoke("install", "--restore", str(backup))
        self.assertEqual(link.readlink(), outside)
        self.assertEqual(outside.read_text(), "do not modify")
        (self.target / ".config/gtk-4.0").rename(self.target / "elsewhere")
        (self.target / ".config/gtk-4.0").symlink_to(self.target / "elsewhere")
        state = s.inventory(self.target)
        check = json.loads(self.invoke("install", "--restore", str(backup), "--check", "--json", fail=True))
        self.assertIn("Expected a directory", str(check["errors"]))
        self.assertEqual(state, s.inventory(self.target))
        self.invoke("install", "--restore", str(backup), fail=True)

    def test_lua_merge_validation(self):
        self.invoke("capture")
        for name, body in [(s.ENTRY, s.BASE), (s.AUTO, "-- user startup\n")]:
            with self.subTest(name=name):
                path = self.target / name
                put(path, body + "return {}\n")
                before = s.inventory(self.target)
                result = json.loads(self.invoke("install", "--files-only", "--check", "--json", fail=True))
                self.assertIn(name, str(result["errors"]))
                for flags in (("--dry-run",), ()):
                    self.assertIn(name, self.invoke("install", "--files-only", *flags, fail=True))
                self.assertEqual(before, s.inventory(self.target))
                path.unlink()
        put(self.target / s.AUTO, 'error("never execute this when checking syntax")\n')
        self.invoke("install", "--files-only", "--check")
        (self.bin / "rsync").symlink_to("/usr/bin/rsync")
        self.extra_env["PATH"] = str(self.bin)
        self.assertIn("luac", self.invoke("install", "--files-only", fail=True))
        self.assertFalse((self.target / ".macos-backup").exists())

    def test_null_and_invalid_shell_sections(self):
        self.invoke("capture")
        bar = self.target / s.BAR
        for raw, field in (({"dock": 1}, "dock"), ({"bar": {"layout": {"left": {}}}}, "bar.layout.left"),
                           ({"plugins": [False]}, "plugins"), ({"dock": {"pinned": "abc"}}, "dock.pinned")):
            put(bar, json.dumps(raw))
            result = json.loads(self.invoke("install", "--files-only", "--check", "--json", fail=True))
            self.assertIn(field, str(result["errors"]))
            self.assertIn(field, self.invoke("install", "--files-only", fail=True))
            self.assertEqual(json.loads(bar.read_text()), raw)
        put(bar, '{"dock":null,"bar":{"layout":{"left":null}},"plugins":null,"disabledPlugins":null}')
        self.invoke("install", "--files-only", "--check")
        self.invoke("install", "--files-only")
        self.assertEqual(json.loads(bar.read_text())["dock"]["pinned"], ["madn-finder"])

    def test_session_alias_backup_and_recovery(self):
        self.invoke("capture")
        target = self.target / "dotfiles/kitty/kitty.conf"
        outside = self.target.parent / "other/foot.ini"
        put(target, "prior font")
        put(outside, "outside")
        user = self.target / ".config"
        user.mkdir()
        (user / "kitty").symlink_to(target.parent)
        (user / "foot").symlink_to(outside.parent)
        stage = self.repo / "stage"
        put(stage / s.AUTO, s.START)
        with patch.object(s, "HOME", self.target), patch.object(s, "session_state", return_value={"theme": "fixture"}):
            warnings = []
            s.session_paths(warnings)
            self.assertIn(".config/foot/foot.ini", str(warnings))
            backup = s.install_files(stage, False, True)
        self.assertFalse((backup / "files/.config/foot").exists())
        self.assertEqual((backup / "files/dotfiles/kitty/kitty.conf").read_text(), "prior font")
        put(target, "new font")
        before = s.inventory(self.target)
        self.invoke("install", "--restore", str(backup), "--check", "--json")
        self.invoke("install", "--restore", str(backup), "--dry-run")
        self.assertEqual(before, s.inventory(self.target))
        self.invoke("install", "--restore", str(backup))
        self.assertTrue((user / "kitty").is_symlink())
        self.assertEqual(target.read_text(), "prior font")
        self.assertEqual(outside.read_text(), "outside")

    def test_file_restore_parks_only_unchanged_gtk_links(self):
        self.invoke("capture")
        config = self.target / "custom settings"
        self.extra_env["XDG_CONFIG_HOME"] = str(config)
        self.invoke("install", "--files-only")
        backup, = (self.target / ".macos-backup").iterdir()
        links = [config / "gtk-4.0" / Path(name).name for name in s.GTK]
        links[0].unlink()
        links[0].symlink_to("user.css")
        self.extra_env.clear()
        before = s.inventory(self.target)
        preview = self.invoke("install", "--restore", str(backup), "--dry-run")
        self.assertEqual(preview.count("Park installer link"), len(links) - 1)
        self.assertEqual(before, s.inventory(self.target))
        self.invoke("install", "--restore", str(backup))
        self.assertEqual(links[0].readlink(), Path("user.css"))
        for path in links[1:]:
            self.assertFalse(s.os.path.lexists(path))
            self.assertTrue(any(backup.parent.glob("*/parked/" + path.name)))

    def test_session_recovery(self):
        self.invoke("capture")
        previous = {"finder": "prior.desktop", "layout": "dwindle", "theme": "Nord",
                    "font": "Prior Mono", "hidden": True, "background": None,
                    "settings": {key: "'saved'" for keys in s.PREFERENCES.values() for key in keys}}
        root = self.repo / "home"
        original_run = s.run
        calls = []

        def fake_run(*args, **kwargs):
            if args[0] == "rsync":
                return original_run(*args, **kwargs)
            calls.append(args)
            return ""

        with patch.object(s, "HOME", self.target), patch.object(s, "run", side_effect=fake_run), patch.object(s, "session_state", return_value=previous):
            put(self.target / s.AUTO, "custom")
            stage = self.repo / "stage"
            stage.mkdir()
            (stage / s.AUTO).parent.mkdir(parents=True)
            shutil.copy(root / s.AUTO, stage / s.AUTO)
            link = stage / s.GTK[0]
            link.parent.mkdir(parents=True)
            link.symlink_to(self.target / s.ADW / link.name)
            backup = s.install_files(stage, False, True)
            options = s.argparse.Namespace(restore=None, restore_session=backup, dry_run=False)
            s.restore(options)
            self.assertEqual((self.target / s.AUTO).read_text(), "custom")
            self.assertFalse((self.target / s.GTK[0]).is_symlink())
            self.assertIn(("omarchy", "toggle", "bar", "on"), calls)
            self.assertIn(("omarchy", "font", "set", "Prior Mono"), calls)
            self.assertIn(("xdg-mime", "default", "prior.desktop", "inode/directory"), calls)
            self.assertIn(("gsettings", "set", "org.gnome.desktop.interface", "gtk-theme", "'saved'"), calls)
            self.assertIn((*s.LAYOUT, "dwindle"), calls)

    def test_recover_transient_wallpaper_and_default_desktop(self):
        self.invoke("capture")
        current = self.target / ".local/state/omarchy/current"
        original = current / "theme/backgrounds/stock image.jpg"
        put(original, "stock")
        link = current / "background"
        link.symlink_to(original)
        previous = {"finder": "prior.desktop", "layout": "dwindle", "theme": "Catppuccin Latte",
                    "font": "Prior Mono", "hidden": False, "background": str(original),
                    "settings": {key: "'saved'" for keys in s.PREFERENCES.values() for key in keys}}
        launcher = ".local/bin/tahoe-shell"
        stage = self.repo / "stage"
        for name in (launcher, s.BAR):
            (stage / name).parent.mkdir(parents=True, exist_ok=True)
            shutil.copy(self.repo / "home" / name, stage / name)
        real_run = s.run
        calls = []

        def fake_run(*args, **kwargs):
            if args[0] == "rsync":
                return real_run(*args, **kwargs)
            calls.append(args)
            if args[:4] == ("omarchy", "theme", "bg", "set"):
                link.unlink()
                link.symlink_to(args[4])
            return ""

        def fake_state():
            return {**previous, "background": str(link.resolve()) if link.is_file() else None}

        with patch.object(s, "HOME", self.target), patch.object(s, "run", side_effect=fake_run), \
                patch.object(s, "session_state", side_effect=fake_state):
            backup = s.install_files(stage, False, True)
            selected = s.preserve_selection(backup, str(original))
            # Stock omarchy-theme-set removes the active theme directory.
            shutil.rmtree(current / "theme")
            put(original, "new theme with the same image name")
            self.assertEqual(Path(selected).read_text(), "stock")
            original.unlink()
            options = s.argparse.Namespace(restore=None, restore_session=backup, dry_run=False, check=True)
            before = s.inventory(self.target)
            s.restore(options)
            self.assertEqual(s.inventory(self.target), before)
            self.assertEqual(calls, [])
            Path(selected).write_text("corrupt")
            with self.assertRaisesRegex(ValueError, "wallpaper"):
                s.restore(options)
            Path(selected).write_text("stock")
            options.check = False
            s.restore(options)
            self.assertEqual(link.read_text(), "stock")
            self.assertIn((self.target / launcher, "stop"), calls)
            self.assertIn(("omarchy", "toggle", "bar", "off"), calls)
            self.assertFalse((self.target / s.BAR).exists())

    def test_shell_activation_checks_every_module(self):
        # Replace every session command including the desktop restarts.
        self.invoke("capture")
        self.invoke("install", "--files-only")
        state = {"WORKSPACE_LAYOUT": "floating", "CURSOR_SIZE": "24",
                 "GTK_THEME": "WhiteSur-Dark", "ICON_THEME": "WhiteSur"}
        replies = {
            "omarchy hyprland workspace layout default": "floating",
            "xdg-mime query default inode/directory": "madn-finder.desktop",
            "omarchy plugin list --json": json.dumps([{"id": p, "enabled": True} for p in s.MADN]),
            "omarchy bar position": "top",
            "hyprctl plugin list": "hyprbars",
            "hyprctl getoption plugin:hyprbars:bar_height": "int: 30",
            "hyprctl getoption decoration:rounding": "int: 12",
            "gsettings get org.gnome.desktop.interface gtk-theme": "'WhiteSur-Dark'",
            "gsettings get org.gnome.desktop.interface icon-theme": "'WhiteSur'",
        }
        ipc = f"{self.target}/.local/bin/tahoe-shell ipc shell modules"
        replies[ipc] = "\n".join(name + " loaded" for name in s.MODULES)

        calls = []

        def fake_run(*args, **kwargs):
            calls.append(args)
            return replies.get(" ".join(map(str, args)), "")

        options = s.argparse.Namespace(no_theme=True)
        with patch.object(s, "HOME", self.target), patch.object(s, "run", side_effect=fake_run), patch.object(s.time, "sleep"):
            s.activate(state, options)
            self.assertFalse(any("theme" in cmd or cmd[0] == "gsettings" for cmd in calls))
            self.assertNotIn((self.target / ".local/share/tahoe/gtk-apply",), calls)
            link = self.target / s.BG_LINK
            link.parent.mkdir(parents=True)
            link.symlink_to(self.target / s.DEFAULT_BG)
            options.no_theme = False
            for variant, gtk in (("Tahoe", "WhiteSur-Dark"), ("Tahoe Light", "Adwaita")):
                calls.clear()
                state.update(THEME=variant, GTK_THEME=gtk, BACKGROUND=s.DEFAULT_BG)
                replies["omarchy theme current"] = variant
                replies["gsettings get org.gnome.desktop.interface gtk-theme"] = repr(gtk)
                s.activate(state, options)
                self.assertIn(("env", "OMARCHY_THEME_WAIT=1", "omarchy", "theme", "set", variant), calls)
                self.assertIn(("omarchy", "theme", "bg", "set", self.target / s.DEFAULT_BG), calls)
                self.assertIn((self.target / ".local/share/tahoe/gtk-apply",), calls)
            replies[ipc] = replies[ipc].replace("overview loaded", "overview failed")
            with self.assertRaisesRegex(ValueError, "overview"):
                s.activate(state, options)

    def test_recover_after_copy_failed(self):
        self.invoke("capture")
        put(self.target / s.AUTO, "-- before")
        (self.target / s.AUTO).chmod(0o600)
        put(self.bin / "rsync", """#!/bin/bash
/usr/bin/rsync "$@" || exit $?
if [[ ${!#} == "$HOME/" && "$*" != *--dry-run* ]]; then exit 23; fi
""")
        (self.bin / "rsync").chmod(0o755)
        error = self.invoke("install", "--files-only", fail=True)
        backup = next((self.target / ".macos-backup").iterdir())
        self.assertIn("Recovery command: ./install.sh --restore", error)
        self.assertIn(str(backup), error)
        self.assertIn(s.AUTO, (backup / "changes.txt").read_text())
        self.assertIn(s.START, (self.target / s.AUTO).read_text())
        (self.bin / "rsync").unlink()
        (self.target / s.AUTO).chmod(0o644)
        self.invoke("install", "--restore", str(backup))
        self.assertEqual((self.target / s.AUTO).read_text(), "-- before")
        self.assertEqual((self.target / s.AUTO).stat().st_mode & 0o777, 0o600)

    def test_doctor_repair_hooks_parked_on_restore(self):
        self.invoke("capture")
        self.invoke("install", "--files-only")
        backup = next((self.target / ".macos-backup").iterdir())
        hooks = [p for p in s.STARTUP if p.endswith("tahoe-doctor")]
        put(self.target / hooks[0], "custom change")
        self.invoke("install", "--restore", str(backup), "--dry-run")
        self.assertTrue((self.target / hooks[1]).is_file())
        self.invoke("install", "--restore", str(backup))
        self.assertEqual((self.target / hooks[0]).read_text(), "custom change")
        self.assertFalse((self.target / hooks[1]).exists())
        self.assertFalse((self.target / s.AUTO).exists())
        self.assertTrue((self.target / s.BAR).is_file())

    def test_staging_error(self):
        self.invoke("capture")
        put(self.bin / "rsync", "#!/bin/sh\nexit 23\n")
        (self.bin / "rsync").chmod(0o755)
        self.invoke("install", "--files-only", fail=True)
        self.assertFalse((self.target / s.BAR).exists())


if __name__ == "__main__":
    unittest.main()
