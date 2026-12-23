"""Tests for tui.py (stdlib unittest only; never spawns a process).

Everything on disk lives in a temporary home.  The backend is a fake that
records the argv it is given and answers in the shape of the real
`snapshot.py install --check --json` / `--dry-run` contract.
"""
import json
import os
import re
import shlex
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

import tui  # noqa: E402

SCRIPT = "/opt/tahoe/snapshot.py"
PREFIX = [sys.executable, "-B", SCRIPT, "install"]
CHECK = PREFIX + ["--check", "--json"]
DRY = PREFIX + ["--dry-run"]
T = tui.TYPED
DARK = ["1-tahoe-dark.jpg", "2-tahoe-beach-dusk.jpg", "3-tahoe-beach-night.jpg"]
LIGHT = ["1-tahoe-beach-dusk.jpg", "2-tahoe-beach-night.jpg"]
MONITORS = [{"name": "DP-4", "width": 3840, "height": 2160, "scale": 2},
            {"name": "HDMI-A-1", "width": 1920, "height": 1080, "scale": 1}]
KEYBOARD = "fr"
MISSING = ["fd"]
PACKAGE_WARNING = "Missing packages: " + ", ".join(MISSING)
OTHER_WARNING = "Display or keyboard details unavailable. The existing configuration will be kept."
BLOCKERS = ["Omarchy unavailable. Use --files-only to stage files without activating.",
            "No Hyprland session. Run inside Hyprland or choose --files-only."]
SESSION = {"theme": "Nord", "font": "Mono", "layout": "dwindle", "hidden": False,
           "background": None, "finder": "files.desktop", "settings": {}}
EFFECTS = [
    "Target home /tmp/tahoe-home",
    "Omarchy 3.1 in /usr/share/omarchy",
    "Theme Tahoe, wallpaper .config/omarchy/themes/tahoe/backgrounds/" + DARK[0],
    "Apply floating layout, top bar and Finder association. Restart both shells.",
    "Keeping existing GTK override .config/gtk-4.0/gtk.css. WhiteSur may be incomplete.",
]
# What the real dry run prints: headers, notices, effects, then rsync "%i %n" lines.
DRY_TEXT = "\n".join(EFFECTS[:2] + ["Notice: " + PACKAGE_WARNING, "Notice: " + OTHER_WARNING]
                     + EFFECTS[2:] + [
    "cd+++++++++ .config/tahoe/",
    ">f+++++++++ .config/tahoe/shell-config.json",
    ">fc........ .config/hypr/looknfeel.lua",
    "cL+++++++++ .config/gtk-4.0/gtk.css",
    ".d..t...... .config/hypr/",
    ">f.st...... .local/bin/tahoe-menu",
]) + "\n"
COUNTS = "6 file and directory changes: 3 new, 2 existing replaced."
# Default session install and default files-only install, ending with an explicit apply.
INSTALL = [("main", "install"), ("scope", "session"), ("theme", "tahoe"),
           ("wallpaper", "default"), ("confirm", "apply")]
FILES = [("main", "install"), ("scope", "files"), ("theme", "tahoe"), ("confirm", "apply")]
SGR = re.compile(r"\x1b\[[0-9;]*m")
CSI = re.compile(r"\x1b\[[0-9;?]*[A-Za-z]")


def report(home, **changes):
    """A `--check --json` document as the real backend writes it."""
    data = {"ready": True, "home": home, "omarchy_path": "/usr/share/omarchy",
            "omarchy_version": "3.1", "current_theme": "Nord", "errors": [],
            "warnings": [PACKAGE_WARNING], "session": True, "monitors": MONITORS,
            "keyboard": KEYBOARD, "missing_packages": MISSING,
            "wallpaper_names": {"tahoe": DARK, "tahoe-light": LIGHT},
            "theme": "tahoe", "wallpaper": "default"}
    data.update(changes)
    return data


def is_exc(answer):
    return isinstance(answer, BaseException) or (
        isinstance(answer, type) and issubclass(answer, BaseException))


def has_alert(body):
    return any(isinstance(line, tui.Alert) for line in body)


class FakeBackend(tui.Backend):
    """Real argv building; only the two process-spawning methods are replaced.

    preflights is a sequence of reports (the last one repeats) or a callable
    that picks the report from the argv of the check.
    """

    def __init__(self, preflights, dry_run=(0, DRY_TEXT), apply_rc=0):
        super().__init__(script=SCRIPT)
        self.preflights = preflights if callable(preflights) else list(preflights)
        self.dry_run = dry_run      # (rc, text) or an exception instance to raise
        self.apply_rc = apply_rc
        self.calls = []             # (kind, argv); kind in check / dry-run / apply

    def capture(self, argv, merge=False):
        argv = list(argv)
        if "--check" in argv:
            self.calls.append(("check", argv))
            if callable(self.preflights):
                item = self.preflights(argv)
            else:
                item = self.preflights.pop(0) if len(self.preflights) > 1 else self.preflights[0]
            if is_exc(item):
                raise item
            return (0 if item.get("ready") else 1, json.dumps(item), "")
        if "--dry-run" in argv:
            self.calls.append(("dry-run", argv))
            if is_exc(self.dry_run):
                raise self.dry_run
            return (self.dry_run[0], self.dry_run[1], "")
        raise AssertionError("capture() used for something other than check/dry-run: %r" % argv)

    def run(self, argv):
        self.calls.append(("apply", list(argv)))
        return self.apply_rc

    def kinds(self):
        return [kind for kind, _ in self.calls]

    def argvs(self, kind):
        return [argv for k, argv in self.calls if k == kind]


class FakeUI:
    """Answers each screen from a script of (expected screen, answer or exception)."""

    def __init__(self, script):
        self.script = list(script)
        self.seen = []       # (screen, title, items, body); items is None for ask()
        self.defaults = []   # (screen, default) for menus
        self.initials = []   # the text each ask() started from
        self.pagers, self.statuses, self.said = [], [], []
        self.suspended = self.closed = 0

    def _answer(self, screen, title, items, body):
        if not self.script:
            raise AssertionError("FakeUI script exhausted; unexpected screen %r" % screen)
        expected, answer = self.script.pop(0)
        if expected != screen:
            raise AssertionError("expected screen %r but got %r; remaining script: %r"
                                 % (expected, screen, self.script))
        self.seen.append((screen, title, items, [body] if isinstance(body, str) else list(body)))
        if is_exc(answer):
            raise answer
        return answer

    def menu(self, screen, title, items, body=(), default=0):
        items = list(items)
        self.defaults.append((screen, default))
        answer = self._answer(screen, title, items, body)
        offered = [item[0] for item in items]
        if answer not in offered:
            raise AssertionError("%r is not offered on %r: %r" % (answer, screen, offered))
        return answer

    def ask(self, screen, title, body=(), initial=""):
        self.initials.append(initial)
        return self._answer(screen, title, None, body)

    def pager(self, screen, title, lines):
        self.pagers.append((screen, title, list(lines)))

    def status(self, text):
        self.statuses.append(text)

    def say(self, text=""):
        self.said.append(text)

    def suspend(self):
        self.suspended += 1

    def close(self):
        self.closed += 1

    def screens(self):
        return [entry[0] for entry in self.seen]

    def bodies(self, screen):
        """The body lines of every visit to a screen, in order."""
        found = [entry[3] for entry in self.seen if entry[0] == screen]
        if not found:
            raise AssertionError("screen %r was never shown; saw %r" % (screen, self.screens()))
        return found

    def lines(self, screen):
        return self.bodies(screen)[-1]

    def body(self, screen):
        return "\n".join(str(line) for line in self.lines(screen))

    def items(self, screen):
        return [entry[2] for entry in self.seen if entry[0] == screen][-1]

    def values(self, screen):
        return [item[0] for item in self.items(screen)]

    def default(self, screen):
        return [d for s, d in self.defaults if s == screen][-1]


class FakeTerm:
    def __init__(self, keys=(), lines=(), size=(80, 24), interactive=True, color=True,
                 unicode=True):
        self.keys, self.lines = list(keys), list(lines)
        self._size = size
        self.interactive, self.color, self.unicode = interactive, color, unicode
        self.out = ""
        self.starts = self.stops = self.flushes = self.key_reads = 0

    def size(self):
        return self._size

    def write(self, text):
        self.out += text

    def flush(self):
        self.flushes += 1

    def read_key(self):
        self.key_reads += 1
        if not self.keys:
            raise AssertionError("FakeTerm ran out of keys")
        key = self.keys.pop(0)
        if is_exc(key):
            raise key
        return key

    def read_line(self, prompt=""):
        self.out += prompt
        if not self.lines:
            raise EOFError()
        return self.lines.pop(0)

    def start(self):
        self.starts += 1

    def stop(self):
        self.stops += 1


class Base(unittest.TestCase):
    def setUp(self):
        for name in ("Popen", "run", "call"):
            patcher = mock.patch.object(
                tui.subprocess, name, side_effect=AssertionError("no real processes in tests"))
            patcher.start()
            self.addCleanup(patcher.stop)
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = os.path.realpath(tmp.name)
        self.backup_dir = os.path.join(self.home, ".macos-backup")
        # Existing hardware files, as on a normal Omarchy home: no keyboard or scale step.
        self.input_lua = self.put(tui.INPUT_LUA)
        self.monitors_lua = self.put(tui.MONITORS_LUA)
        self.ready = report(self.home)
        self.not_ready = report(
            self.home, ready=False, errors=list(BLOCKERS), warnings=[], session=False,
            monitors=[], keyboard="", omarchy_version="", current_theme="", missing_packages=[])

    def put(self, relative, data="x"):
        path = os.path.join(self.home, relative)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w") as handle:
            handle.write(data)
        return path

    def picture(self):
        return self.put(os.path.join("Pictures", "a b.png"))

    def backend(self, preflights=None, **kw):
        return FakeBackend(preflights or [self.ready], **kw)

    def offline(self, **kw):
        """No Omarchy and no session: only files-only and file restore pass the check."""
        return FakeBackend(lambda argv: self.ready if "--files-only" in argv or "--restore" in argv
                           else self.not_ready, **kw)

    def flow(self, script, backend=None):
        """Run the whole flow; the script must be consumed exactly."""
        ui = FakeUI(script)
        backend = backend or self.backend()
        rc = tui.run(backend, ui, env={"HOME": self.home})
        self.assertEqual(ui.script, [], "flow ended before the script was consumed")
        self.assertGreaterEqual(ui.closed, 1, "ui.close() must be called before returning")
        return rc, ui, backend

    def make_backup(self, name, session=None, files_dir=True, raw=None, **changes):
        """A folder shaped like a real installer backup; raw=False leaves out the manifest."""
        path = os.path.join(self.backup_dir, name)
        os.makedirs(os.path.join(path, "files") if files_dir else path)
        manifest = {"format": "tahoe-installer-v1", "home": self.home, "xdg": {}, "startup": {},
                    "files": {".config/hypr": "directory",
                              ".config/hypr/autostart.lua": {"sha256": "0" * 64, "mode": 0o644}},
                    "added": [".config/omarchy/shell.json"], "session": session}
        manifest.update(changes)
        if raw is not False:
            with open(os.path.join(path, "manifest.json"), "w") as handle:
                handle.write(json.dumps(manifest) if raw is None else raw)
        return path


class BuildArgvTests(Base):
    def argv(self, choices, **kw):
        return tui.build_argv(choices, script=SCRIPT, **kw)

    def test_constants(self):
        self.assertEqual((tui.EXIT_OK, tui.EXIT_ERROR, tui.EXIT_CANCELLED), (0, 1, 130))
        self.assertEqual(tuple(tui.THEMES), ("tahoe", "tahoe-light"))
        self.assertEqual(tui.BACKUP_FORMAT, "tahoe-installer-v1")
        self.assertTrue(os.path.isabs(tui.SNAPSHOT))
        self.assertEqual(os.path.basename(tui.SNAPSHOT), "snapshot.py")
        self.assertEqual(tui.build_argv(tui.Choices()),
                         [sys.executable, "-B", tui.SNAPSHOT, "install"])

    def test_install_variants_exact(self):
        C = tui.Choices
        pic = os.path.join(self.home, "Pictures", "a b.png")
        cases = [
            (C(), {}, []),
            (C(theme="tahoe-light", wallpaper=LIGHT[1]), {},
             ["--theme", "tahoe-light", "--wallpaper", LIGHT[1]]),
            (C(wallpaper=pic), {}, ["--wallpaper", pic]),
            (C(wallpaper="keep"), {}, ["--wallpaper", "keep"]),
            (C(theme=None, wallpaper="keep"), {}, ["--no-theme"]),      # no theme, no wallpaper
            (C(theme=None, wallpaper=pic), {}, ["--no-theme"]),
            (C(files_only=True, wallpaper=pic), {}, ["--files-only"]),  # nor with files only
            (C(files_only=True, theme="tahoe-light"), {}, ["--theme", "tahoe-light", "--files-only"]),
            (C(keyboard="us,de", scale="1.50"), {}, ["--keyboard", "us,de", "--scale", "1.5"]),
            (C(keyboard=""), {}, []),
            (C(theme=None, files_only=True, keyboard=KEYBOARD), {},
             ["--no-theme", "--keyboard", KEYBOARD, "--files-only"]),
            (C(backup="/ignored/in/install"), {}, []),
            (C(files_only=True), {"check": True}, ["--check", "--json", "--files-only"]),
            (C(theme=None), {"dry_run": True}, ["--dry-run", "--no-theme"]),
        ]
        for choices, kw, tail in cases:
            with self.subTest(choices=choices, kw=kw):
                self.assertEqual(self.argv(choices, **kw), PREFIX + tail)

    def test_restore_variants_exact(self):
        C = tui.Choices
        for mode in ("restore", "restore-session"):
            # Install answers left on the object never reach a restore command.
            choices = C(mode=mode, backup="/b/x", theme=None, keyboard="us", files_only=True)
            for kw, head in (({}, []), ({"dry_run": True}, ["--dry-run"]),
                             ({"check": True}, ["--check", "--json"])):
                with self.subTest(mode=mode, kw=kw):
                    self.assertEqual(self.argv(choices, **kw), PREFIX + head + ["--" + mode, "/b/x"])

    def test_invariants_never_full_json_only_with_check(self):
        C = tui.Choices
        for choices in (C(), C(theme=None, wallpaper="keep"), C(files_only=True, scale="2"),
                        C(mode="restore", backup="/b/x"), C(mode="restore-session", backup="/b/x")):
            for kw in ({}, {"dry_run": True}, {"check": True}):
                with self.subTest(choices=choices, kw=kw):
                    argv = self.argv(choices, **kw)
                    self.assertTrue(all(isinstance(a, str) for a in argv))
                    for never in ("--full", "sudo", "--no-packages"):
                        self.assertNotIn(never, argv)
                    self.assertEqual("--json" in argv, "--check" in argv)
                    self.assertEqual("--check" in argv, bool(kw.get("check")))
                    self.assertEqual("--dry-run" in argv, bool(kw.get("dry_run")))

    def test_value_errors(self):
        C = tui.Choices
        bad = [(C(), {"check": True, "dry_run": True}), (C(mode="nuke"), {}),
               (C(theme="dracula"), {})]
        bad += [(C(wallpaper=w), {}) for w in
                ("", "-rf", "--full", "a\0b", "a\nb", "../x.png", "pics/a.png")]
        bad += [(C(keyboard=k), {}) for k in ('en"}', "us,", "us de", "--full", "-x")]
        bad += [(C(scale=s), {}) for s in ("nan", "0", "9", "big")]
        bad += [(C(mode=m, backup=b), {}) for m in ("restore", "restore-session")
                for b in (None, "", "rel/dir", "/a\0b")]
        for choices, kw in bad:
            with self.subTest(choices=choices, kw=kw):
                with self.assertRaises(ValueError):
                    self.argv(choices, **kw)
        with self.assertRaises(ValueError):
            tui.build_argv(C(), script="snapshot.py")

    def test_typed_value_validators(self):
        for text, expected in (("us", "us"), ("us,de", "us,de"), (" fr ", "fr")):
            self.assertEqual(tui.keyboard_layout(text), expected)
        for text, expected in (("1.5", "1.5"), (2, "2"), (" 0.25 ", "0.25"), ("8", "8"), (1.6, "1.6")):
            self.assertEqual(tui.scale_value(text), expected)
        for check, values in ((tui.keyboard_layout, ("", 'en"}', "us,", "us de", "--full")),
                              (tui.scale_value, ("nan", "inf", "0", "9", "abc", "", None))):
            for value in values:
                with self.subTest(check=check.__name__, value=value):
                    with self.assertRaises(ValueError) as ctx:
                        check(value)
                    self.assertTrue(str(ctx.exception))

    def test_wallpaper_file(self):
        pic = self.picture()
        upper = self.put(os.path.join("Pictures", "B.JPG"))
        notes = self.put("notes.txt")
        for typed, expected in (("  %s  " % pic, pic), ("'%s'" % pic, pic),
                                ("~/Pictures/a b.png", pic), (upper, upper)):
            with self.subTest(typed=typed):
                self.assertEqual(tui.wallpaper_file(typed, self.home), expected)
        for typed in ("", "   ", "~", "relative.png", self.home, notes,
                      os.path.join(self.home, "missing.png")):
            with self.subTest(typed=typed):
                with self.assertRaises(ValueError) as ctx:
                    tui.wallpaper_file(typed, self.home)
                self.assertTrue(str(ctx.exception))


class PreflightTests(Base):
    def test_full_document(self):
        pf = tui.parse_preflight(json.dumps(self.ready))
        self.assertTrue(pf.ready)
        self.assertEqual((pf.errors, pf.warnings, pf.missing_packages),
                         ([], [PACKAGE_WARNING], MISSING))
        self.assertEqual(pf.wallpaper_names, {"tahoe": DARK, "tahoe-light": LIGHT})
        self.assertTrue(pf.session)
        self.assertEqual((pf.monitors, pf.keyboard, pf.home), (MONITORS, KEYBOARD, self.home))
        self.assertEqual((pf.omarchy_version, pf.current_theme),
                         (self.ready["omarchy_version"], self.ready["current_theme"]))

    def test_not_ready_is_a_valid_answer(self):
        pf = tui.parse_preflight(json.dumps(self.not_ready), returncode=1)
        self.assertFalse(pf.ready)
        self.assertEqual(pf.errors, BLOCKERS)
        self.assertFalse(pf.session)
        self.assertEqual(pf.wallpaper_names, {"tahoe": DARK, "tahoe-light": LIGHT})

    def test_garbage_is_not_ready(self):
        for text in ("", "not json", "[1, 2]", "null", "42", '{"ready": tru'):
            with self.subTest(text=text):
                pf = tui.parse_preflight(text)
                self.assertFalse(pf.ready)
                self.assertTrue(pf.errors)
        pf = tui.parse_preflight("", returncode=2, detail="Traceback\nboom")
        self.assertIn("boom", pf.errors)
        self.assertTrue(any("2" in error for error in pf.errors))

    def test_defaults_and_wrong_types(self):
        pf = tui.parse_preflight("{}")
        self.assertFalse(pf.ready)
        self.assertTrue(pf.errors)
        self.assertEqual((pf.wallpaper_names, pf.missing_packages, pf.monitors), ({}, [], []))
        self.assertEqual((pf.session, pf.keyboard), (False, ""))
        # The old single list of names is not part of the contract any more.
        pf = tui.parse_preflight(json.dumps(
            {"ready": True, "wallpaper_names": DARK, "missing_packages": None, "keyboard": True}))
        self.assertTrue(pf.ready)
        self.assertEqual((pf.wallpaper_names, pf.missing_packages, pf.keyboard), ({}, [], ""))
        pf = tui.parse_preflight(json.dumps(
            {"ready": True, "wallpaper_names": {"tahoe": "x", "tahoe-light": LIGHT}}))
        self.assertEqual(pf.wallpaper_names, {"tahoe-light": LIGHT})

    def test_errors_or_returncode_force_not_ready(self):
        pf = tui.parse_preflight('{"ready": true, "errors": ["boom"]}')
        self.assertFalse(pf.ready)
        self.assertEqual(pf.errors, ["boom"])
        pf = tui.parse_preflight('{"ready": true, "errors": []}', returncode=2)
        self.assertFalse(pf.ready)
        self.assertTrue(pf.errors)

    def test_backend_methods_use_exact_argv(self):
        be = self.backend(dry_run=(4, "out"), apply_rc=7)
        restore = tui.Choices(mode="restore", backup="/b/x")
        self.assertTrue(be.check().ready)
        self.assertTrue(be.check(restore).ready)
        self.assertEqual(be.preview(tui.Choices()), (4, "out"))
        self.assertEqual(be.apply(restore), 7)
        self.assertEqual(be.calls, [("check", CHECK), ("check", CHECK + ["--restore", "/b/x"]),
                                    ("dry-run", DRY), ("apply", PREFIX + ["--restore", "/b/x"])])

    def test_backend_survives_oserror(self):
        pf = self.backend(preflights=[OSError("cannot exec")]).check()
        self.assertFalse(pf.ready)
        self.assertTrue(pf.errors)
        code, text = self.backend(dry_run=OSError("cannot exec")).preview(tui.Choices())
        self.assertEqual(code, tui.EXIT_ERROR)
        self.assertIn("cannot exec", text)


class PreviewTests(Base):
    def test_install_dry_run(self):
        plan = tui.read_preview(DRY_TEXT)
        self.assertEqual(plan.warnings, [PACKAGE_WARNING, OTHER_WARNING])
        self.assertEqual(plan.effects, EFFECTS)
        self.assertEqual((plan.total, plan.new, plan.replaced), (6, 3, 2))
        self.assertEqual(plan.counts(), COUNTS)

    def test_restore_dry_run(self):
        effects = ["Target home /tmp/tahoe-home",
                   "Also restore theme, wallpaper, font, GTK, layout, bar and file association.",
                   "Park installer startup file .config/hypr/autostart.lua",
                   "Restore permissions .config/hypr/autostart.lua",
                   "Other new files are retained. See added in manifest.json for the inventory."]
        plan = tui.read_preview("\n".join(effects[:4] + [">fcs....... .config/hypr/autostart.lua"]
                                          + effects[4:]) + "\n")
        self.assertEqual(plan.effects, effects)
        self.assertEqual((plan.warnings, plan.total, plan.new, plan.replaced), ([], 1, 0, 1))

    def test_nothing_to_copy(self):
        plan = tui.read_preview(EFFECTS[0] + "\nFiles already match.\n")
        self.assertEqual((plan.effects, plan.total), ([EFFECTS[0]], 0))
        self.assertIn("already match", plan.counts())
        self.assertEqual(tui.read_preview(""), tui.Plan())


class BackupTests(Base):
    def tree(self):
        return sorted((root, tuple(sorted(dirs)), tuple(sorted(files)))
                      for root, dirs, files in os.walk(self.home))

    def test_find_backups_keeps_only_real_installer_backups(self):
        old = self.make_backup("20260101-000000-aaaa")
        new = self.make_backup("20260301-101500-bbbb", session=SESSION)
        bad = {"no-manifest": {"raw": False}, "bad-json": {"raw": "{nope"},
               "list-json": {"raw": "[1]"}, "wrong-format": {"format": "tahoe-installer-v0"},
               "other-home": {"home": self.home + "-other"}, "no-files-dir": {"files_dir": False},
               "no-added": {"added": None}, "files-list": {"files": []}}
        for name, options in bad.items():
            self.make_backup(name, **options)
        os.makedirs(os.path.join(self.backup_dir, "tahoe-20000101-120000", "work"))  # manual folder
        os.symlink(new, os.path.join(self.backup_dir, "20270101-000000-link"))
        self.put(os.path.join(".macos-backup", "stray.txt"))
        before = self.tree()
        found, skipped = tui.find_backups(self.home)
        self.assertEqual([b.path for b in found], [new, old])
        self.assertEqual([b.name for b in found], [os.path.basename(new), os.path.basename(old)])
        self.assertEqual([b.session for b in found], [True, False])
        self.assertIn("2026-03-01 10:15", found[0].detail)
        self.assertIn("with session settings", found[0].detail)
        self.assertIn("no session settings", found[1].detail)
        self.assertEqual(skipped, len(bad) + 2)   # stray files are not folders
        self.assertEqual(self.tree(), before)

    def test_find_backups_missing_parent(self):
        self.assertEqual(tui.find_backups(self.home), ([], 0))
        self.assertEqual(tui.find_backups(os.path.join(self.home, "nope")), ([], 0))


class InstallFlowTests(Base):
    def test_default_install(self):
        rc, ui, be = self.flow(INSTALL)
        self.assertEqual(rc, tui.EXIT_OK)
        self.assertEqual(be.calls, [("check", CHECK), ("check", CHECK), ("dry-run", DRY),
                                    ("apply", PREFIX)])
        self.assertEqual(ui.screens(), [screen for screen, _ in INSTALL])
        self.assertGreaterEqual(ui.suspended, 1)
        self.assertTrue(any("Finished" in text for text in ui.said))

    def test_packages_are_stated_not_asked(self):
        # --no-packages only ever blocks or changes nothing, so it is not a question.
        _, ui, be = self.flow(INSTALL)
        self.assertTrue(any(line.startswith("Packages") and all(name in line for name in MISSING)
                            for line in ui.lines("confirm")))
        self.assertFalse(any("--no-packages" in argv for _, argv in be.calls))
        ready = report(self.home, missing_packages=[], warnings=[])
        _, ui, _ = self.flow(INSTALL, self.backend([ready]))
        self.assertFalse(any(line.startswith("Packages") for line in ui.lines("confirm")))

    def test_offered_values_and_machine_facts(self):
        _, ui, _ = self.flow(INSTALL)
        self.assertEqual(ui.values("main"), ["install", "restore", "quit"])
        facts = [self.home, self.ready["omarchy_version"], self.ready["current_theme"], KEYBOARD]
        facts += [m["name"] for m in MONITORS] + ["%dx%d" % (m["width"], m["height"]) for m in MONITORS]
        for fact in facts + [PACKAGE_WARNING]:
            self.assertIn(fact, ui.body("main"))
        self.assertEqual((ui.values("scope"), ui.default("scope")), (["session", "files"], 0))
        self.assertEqual(ui.values("theme"), ["tahoe", "tahoe-light", "keep"])
        self.assertEqual(ui.values("wallpaper"), ["default"] + DARK[1:] + [T])  # no "keep": no file
        self.assertEqual(ui.items("wallpaper")[0][2], DARK[0])

    def test_wallpapers_are_those_of_the_selected_theme(self):
        script = INSTALL[:2] + [("theme", "tahoe-light"), ("wallpaper", LIGHT[1])] + INSTALL[4:]
        rc, ui, be = self.flow(script)
        flags = ["--theme", "tahoe-light", "--wallpaper", LIGHT[1]]
        self.assertEqual(rc, 0)
        self.assertEqual(ui.values("wallpaper"), ["default"] + LIGHT[1:] + [T])
        self.assertEqual(ui.items("wallpaper")[0][2], LIGHT[0])
        self.assertEqual(be.calls[1:], [("check", CHECK + flags), ("dry-run", DRY + flags),
                                        ("apply", PREFIX + flags)])

    def test_keeping_the_theme_skips_the_wallpaper(self):
        script = INSTALL[:2] + [("theme", "keep")] + INSTALL[4:]
        rc, ui, be = self.flow(script)
        self.assertEqual(rc, 0)
        self.assertNotIn("wallpaper", ui.screens())
        self.assertEqual(be.argvs("apply"), [PREFIX + ["--no-theme"]])
        self.assertFalse(any(line.startswith("Wallpaper") for line in ui.lines("confirm")))

    def test_changing_theme_resets_a_bundled_wallpaper(self):
        script = INSTALL[:3] + [("wallpaper", DARK[2]), ("confirm", "back"),
                                ("wallpaper", tui.Back), ("theme", "tahoe-light")] + INSTALL[3:]
        rc, ui, be = self.flow(script)
        self.assertEqual(rc, 0)
        self.assertEqual([d for s, d in ui.defaults if s == "wallpaper"], [0, 2, 0])
        self.assertEqual(be.argvs("apply"), [PREFIX + ["--theme", "tahoe-light"]])

    def test_current_wallpaper_is_offered_only_when_it_exists(self):
        link = os.path.join(self.home, tui.BACKGROUND)
        os.makedirs(os.path.dirname(link))
        os.symlink(self.picture(), link)
        script = INSTALL[:3] + [("wallpaper", "keep")] + INSTALL[4:]
        rc, ui, be = self.flow(script)
        self.assertEqual(rc, 0)
        self.assertEqual(ui.values("wallpaper"), ["default"] + DARK[1:] + ["keep", T])
        self.assertEqual(be.argvs("apply"), [PREFIX + ["--wallpaper", "keep"]])

    def test_typed_wallpaper_reasks_until_valid(self):
        pic = self.picture()
        script = INSTALL[:3] + [
            ("wallpaper", T),
            ("wallpaper_typed", "relative.png"),            # not absolute
            ("wallpaper_typed", self.home),                 # a folder, not a file
            ("wallpaper_typed", "  ~/Pictures/a b.png  "),  # stripped, ~ is the env HOME
            ("confirm", "back"), ("wallpaper", pic),        # coming back, the typed file is an item
        ] + INSTALL[4:]
        rc, ui, be = self.flow(script)
        self.assertEqual(rc, 0)
        self.assertEqual([has_alert(body) for body in ui.bodies("wallpaper_typed")],
                         [False, True, True])
        # A rejected answer comes back for editing instead of being retyped.
        self.assertEqual(ui.initials, ["", "relative.png", self.home])
        self.assertEqual(ui.values("wallpaper"), ["default"] + DARK[1:] + [pic, T])
        self.assertEqual(ui.default("wallpaper"), ui.values("wallpaper").index(pic))
        self.assertEqual(be.argvs("apply"), [PREFIX + ["--wallpaper", pic]])

    def test_back_from_typing_returns_to_the_menu(self):
        script = INSTALL[:3] + [("wallpaper", T), ("wallpaper_typed", tui.Back)] + INSTALL[3:]
        rc, ui, be = self.flow(script)
        self.assertEqual(rc, 0)
        self.assertEqual(ui.default("wallpaper"), len(ui.values("wallpaper")) - 1)
        self.assertEqual(be.argvs("apply"), [PREFIX])

    def test_files_only_asks_only_what_it_uses(self):
        rc, ui, be = self.flow(FILES)
        self.assertEqual(rc, 0)
        self.assertEqual(ui.screens(), [screen for screen, _ in FILES])
        self.assertEqual(ui.values("theme"), ["tahoe", "keep"])   # nothing is switched: GTK or not
        self.assertEqual(be.calls[1:], [("check", CHECK + ["--files-only"]),
                                        ("dry-run", DRY + ["--files-only"]),
                                        ("apply", PREFIX + ["--files-only"])])
        self.assertFalse(any(line.startswith(("Wallpaper", "Packages"))
                             for line in ui.lines("confirm")))
        # Nothing installs packages here, so the notice stays, once (check and dry run agree).
        self.assertEqual(ui.lines("confirm").count(PACKAGE_WARNING), 1)
        rc, _, be = self.flow(FILES[:2] + [("theme", "keep"), FILES[3]])
        self.assertEqual(be.argvs("apply"), [PREFIX + ["--no-theme", "--files-only"]])

    def test_back_passes_skipped_steps_and_stale_answers_are_dropped(self):
        script = INSTALL[:3] + [
            ("wallpaper", DARK[1]),
            ("confirm", "back"),                 # keyboard and scale ask nothing: lands on wallpaper
            ("wallpaper", tui.Back), ("theme", tui.Back),
        ] + FILES[1:]
        rc, ui, be = self.flow(script)
        self.assertEqual(rc, 0)
        self.assertEqual(ui.default("wallpaper"), 1)
        self.assertEqual(be.argvs("dry-run"), [DRY + ["--wallpaper", DARK[1]],
                                               DRY + ["--files-only"]])
        self.assertEqual(be.argvs("apply"), [PREFIX + ["--files-only"]])

    def test_back_from_confirm_lands_on_the_last_question_asked(self):
        script = FILES[:3] + [("confirm", "back"), ("theme", tui.Back), ("scope", tui.Back),
                              ("main", "quit")]
        rc, _, be = self.flow(script)
        self.assertEqual(rc, tui.EXIT_CANCELLED)
        self.assertEqual(be.kinds(), ["check", "check", "dry-run"])

    def test_keyboard_and_scale_steps_only_without_existing_files(self):
        os.remove(self.input_lua)
        os.remove(self.monitors_lua)
        scales = [tui.scale_value(m["scale"]) for m in MONITORS]
        script = FILES[:3] + [("keyboard", KEYBOARD), ("scale", scales[0]), FILES[3]]
        rc, ui, be = self.flow(script)
        self.assertEqual(rc, 0)
        self.assertEqual((ui.values("keyboard"), ui.default("keyboard")), ([KEYBOARD, "", T], 0))
        self.assertEqual((ui.values("scale"), ui.default("scale")), (["auto"] + scales + [T], 0))
        self.assertEqual(be.argvs("apply"),
                         [PREFIX + ["--keyboard", KEYBOARD, "--scale", scales[0], "--files-only"]])
        self.assertTrue(any(line.startswith("Keyboard") for line in ui.lines("confirm")))
        self.assertTrue(any(line.startswith("Scale") for line in ui.lines("confirm")))

    def test_typed_keyboard_and_scale_reask_until_valid(self):
        os.remove(self.input_lua)
        os.remove(self.monitors_lua)
        script = FILES[:3] + [
            ("keyboard", T), ("keyboard_typed", 'en"}'), ("keyboard_typed", " us,de "),
            ("scale", T), ("scale_typed", "nan"), ("scale_typed", tui.Back),
            ("scale", T), ("scale_typed", "1.50"), FILES[3]]
        rc, ui, be = self.flow(script)
        self.assertEqual(rc, 0)
        self.assertEqual([has_alert(body) for body in ui.bodies("keyboard_typed")], [False, True])
        self.assertEqual(ui.default("scale"), len(ui.values("scale")) - 1)
        self.assertEqual(be.argvs("apply"),
                         [PREFIX + ["--keyboard", "us,de", "--scale", "1.5", "--files-only"]])

    def test_no_detected_keyboard_offers_default_or_typed(self):
        os.remove(self.input_lua)
        ready = report(self.home, keyboard="")
        script = FILES[:3] + [("keyboard", ""), FILES[3]]
        rc, ui, be = self.flow(script, self.backend([ready]))
        self.assertEqual(rc, 0)
        self.assertEqual(ui.values("keyboard"), ["", T])
        self.assertEqual(be.argvs("apply"), [PREFIX + ["--files-only"]])


class CancellationTests(Base):
    def assert_cancelled(self, script, backend=None):
        rc, ui, be = self.flow(script, backend)
        self.assertEqual(rc, tui.EXIT_CANCELLED)
        self.assertEqual(be.argvs("apply"), [])
        if "confirm" not in ui.screens():
            self.assertEqual(set(be.kinds()), {"check"}, "only checks may run before confirm")
        self.assertIn("Cancelled. Nothing was changed.", ui.said)

    def test_cancel_or_interrupt_at_every_pre_apply_screen(self):
        for i, (screen, _) in enumerate(INSTALL):
            for exc in (tui.Cancelled, KeyboardInterrupt):
                with self.subTest(screen=screen, exc=exc.__name__):
                    self.assert_cancelled(INSTALL[:i] + [(screen, exc)])

    def test_quit_wherever_offered_before_apply(self):
        self.assert_cancelled([("main", "quit")])
        self.assert_cancelled([("main", "quit")], self.offline())
        self.assert_cancelled([("main", tui.Back), ("main", "quit")])   # Back has nowhere to go
        self.assert_cancelled(INSTALL[:4] + [("confirm", "quit")])

    def test_keyboard_interrupt_from_backend(self):
        self.assert_cancelled([], self.backend(preflights=[KeyboardInterrupt()]))
        rc, _, be = self.flow(INSTALL[:4], self.backend(dry_run=KeyboardInterrupt()))
        self.assertEqual(rc, tui.EXIT_CANCELLED)
        self.assertEqual(be.kinds(), ["check", "check", "dry-run"])


class NotReadyTests(Base):
    """The default check may say ready:false; files-only and restore must stay usable."""

    def test_main_menu_stays_open_and_files_only_completes(self):
        rc, ui, be = self.flow(FILES, self.offline())
        self.assertEqual(rc, 0)
        self.assertEqual(ui.values("main"), ["install", "restore", "retry", "quit"])
        for error in BLOCKERS:
            self.assertIn(error, ui.body("main"))
        self.assertEqual(ui.default("scope"), 1)
        self.assertTrue(has_alert(ui.lines("scope")))
        self.assertEqual(be.argvs("apply"), [PREFIX + ["--files-only"]])

    def test_check_again_on_main(self):
        rc, ui, be = self.flow([("main", "retry"), ("main", "quit")],
                               self.backend([self.not_ready, self.ready]))
        self.assertEqual(rc, tui.EXIT_CANCELLED)
        self.assertEqual(be.calls, [("check", CHECK), ("check", CHECK)])
        self.assertNotIn("retry", ui.values("main"))

    def test_blocked_choices_never_preview_or_apply(self):
        script = INSTALL[:4] + [("check_failed", "back"), ("wallpaper", "default"),
                                ("check_failed", "quit")]
        rc, ui, be = self.flow(script, self.offline())
        self.assertEqual(rc, tui.EXIT_CANCELLED)
        self.assertEqual(ui.values("check_failed"), ["retry", "back", "quit"])
        for error in BLOCKERS:
            self.assertIn(error, ui.body("check_failed"))
        self.assertIn("Files only", ui.body("check_failed"))
        self.assertEqual(be.calls, [("check", CHECK)] * 3)
        self.assertNotIn("confirm", ui.screens())
        self.assertIn("Cancelled. Nothing was changed.", ui.said)

    def test_check_again_after_fixing(self):
        be = self.backend([self.ready, self.not_ready, self.ready])
        rc, _, be = self.flow(INSTALL[:4] + [("check_failed", "retry"), INSTALL[4]], be)
        self.assertEqual(rc, 0)
        self.assertEqual(be.kinds(), ["check", "check", "check", "dry-run", "apply"])


class ConfirmationTests(Base):
    def test_confirm_shows_choices_warnings_effects_counts_and_command(self):
        both = report(self.home, warnings=[PACKAGE_WARNING, OTHER_WARNING])
        _, ui, _ = self.flow(INSTALL, self.backend([both]))
        lines = ui.lines("confirm")
        self.assertEqual((ui.values("confirm"), ui.default("confirm")),
                         (["view", "apply", "back", "quit"], 0))   # Apply is never preselected
        self.assertEqual(lines.count(OTHER_WARNING), 1)   # reported by the check and the dry run
        self.assertIsInstance(lines[lines.index(OTHER_WARNING)], tui.Alert)
        # A session setup installs the packages, so they are a summary row, not a warning.
        self.assertNotIn(PACKAGE_WARNING, lines)
        self.assertTrue(any(line.startswith("Packages") and MISSING[0] in line for line in lines))
        for effect in EFFECTS[2:]:   # the session effects, word for word
            self.assertIn("  " + effect, lines)
        self.assertEqual(tui.read_preview(DRY_TEXT).counts(), COUNTS)
        self.assertIn("  " + COUNTS, lines)
        self.assertIn(self.backup_dir, ui.body("confirm"))
        self.assertIn("$ " + shlex.join(PREFIX), lines)

    def test_view_then_quit_does_not_apply(self):
        rc, ui, be = self.flow(INSTALL[:4] + [("confirm", "view"), ("confirm", "quit")])
        self.assertEqual(rc, tui.EXIT_CANCELLED)
        self.assertEqual(be.argvs("apply"), [])
        self.assertEqual(ui.suspended, 0)
        self.assertEqual([p[0] for p in ui.pagers], ["preview"])
        self.assertEqual(ui.pagers[0][2], DRY_TEXT.splitlines())

    def test_preview_failure_offers_no_apply(self):
        be = self.backend(dry_run=(2, "Error: disk full\n"))
        rc, ui, be = self.flow(INSTALL[:4] + [("preview_failed", "view"),
                                              ("preview_failed", "quit")], be)
        self.assertEqual(rc, tui.EXIT_CANCELLED)
        self.assertEqual(ui.values("preview_failed"), ["view", "back", "quit"])
        self.assertIn("Error: disk full", ui.body("preview_failed"))
        self.assertEqual([p[0] for p in ui.pagers], ["preview"])
        self.assertNotIn("confirm", ui.screens())
        self.assertEqual(be.argvs("apply"), [])

    def test_apply_failure_returns_backend_rc_and_offers_restore(self):
        rc, ui, be = self.flow(INSTALL + [("failed", "quit")], self.backend(apply_rc=3))
        self.assertEqual(rc, 3)
        self.assertEqual(ui.values("failed"), ["restore", "install", "quit"])
        self.assertIn(self.backup_dir, ui.body("failed"))
        self.assertEqual(be.kinds().count("apply"), 1)


class RestoreFlowTests(Base):
    def setUp(self):
        super().setUp()
        self.old = self.make_backup("20260101-000000-aaaa")                   # files only
        self.new = self.make_backup("20260301-101500-bbbb", session=SESSION)

    def test_restore_files_lists_only_installer_backups(self):
        os.makedirs(os.path.join(self.backup_dir, "tahoe-20000101-120000", "work"))
        script = [("main", "restore"), ("restore_pick", self.old), ("confirm", "apply")]
        rc, ui, be = self.flow(script)
        self.assertEqual(rc, 0)
        self.assertEqual(ui.values("restore_pick"), [self.new, self.old])
        self.assertIn("Not listed: 1", ui.body("restore_pick"))
        self.assertNotIn("restore_mode", ui.screens())   # no session settings in that backup
        flags = ["--restore", self.old]
        self.assertEqual(be.calls, [("check", CHECK), ("check", CHECK + flags),
                                    ("dry-run", DRY + flags), ("apply", PREFIX + flags)])
        self.assertIn(self.old, ui.body("confirm"))
        self.assertIn("$ " + shlex.join(PREFIX + flags), ui.lines("confirm"))

    def test_restore_session(self):
        script = [("main", "restore"), ("restore_pick", self.new), ("restore_mode", "session"),
                  ("confirm", "apply")]
        rc, ui, be = self.flow(script)
        self.assertEqual(rc, 0)
        self.assertEqual((ui.values("restore_mode"), ui.default("restore_mode")),
                         (["files", "session"], 0))
        flags = ["--restore-session", self.new]
        self.assertEqual(be.calls[1:], [("check", CHECK + flags), ("dry-run", DRY + flags),
                                        ("apply", PREFIX + flags)])

    def test_back_through_restore(self):
        script = [("main", "restore"), ("restore_pick", self.new), ("restore_mode", tui.Back),
                  ("restore_pick", self.old), ("confirm", "back"), ("restore_pick", tui.Back),
                  ("main", "quit")]
        rc, _, be = self.flow(script)
        self.assertEqual(rc, tui.EXIT_CANCELLED)
        self.assertEqual(be.calls[1:], [("check", CHECK + ["--restore", self.old]),
                                        ("dry-run", DRY + ["--restore", self.old])])

    def test_file_restore_works_when_the_machine_is_not_ready(self):
        script = [("main", "restore"), ("restore_pick", self.new), ("restore_mode", "session"),
                  ("check_failed", "back"), ("restore_mode", "files"), ("confirm", "apply")]
        rc, ui, be = self.flow(script, self.offline())
        self.assertEqual(rc, 0)
        self.assertTrue(has_alert(ui.bodies("restore_mode")[0]))   # no session was detected
        for error in BLOCKERS:
            self.assertIn(error, ui.body("check_failed"))
        self.assertIn("Restore files only", ui.body("check_failed"))
        self.assertEqual(ui.default("restore_mode"), 1)
        self.assertEqual(be.calls[1:], [("check", CHECK + ["--restore-session", self.new]),
                                        ("check", CHECK + ["--restore", self.new]),
                                        ("dry-run", DRY + ["--restore", self.new]),
                                        ("apply", PREFIX + ["--restore", self.new])])

    def test_nothing_to_restore(self):
        os.rename(self.backup_dir, self.backup_dir + ".away")
        rc, ui, be = self.flow([("main", "restore"), ("restore_none", "back"), ("main", "quit")])
        self.assertEqual(rc, tui.EXIT_CANCELLED)
        self.assertEqual(ui.values("restore_none"), ["back"])
        self.assertIn(self.backup_dir, ui.body("restore_none"))
        self.assertEqual(be.kinds(), ["check"])


ITEMS = [("one", "Alpha", "first"), ("two", "Beta", "second"), ("three", "Gamma", "")]


class InteractiveTuiTests(Base):
    def menu(self, keys, **kw):
        term = FakeTerm(keys=keys, **{k: kw.pop(k) for k in ("size", "color") if k in kw})
        return tui.TUI(term).menu("s", "Pick one", ITEMS, **kw), term

    def test_navigation(self):
        self.assertEqual(self.menu(["down", "enter"])[0], "two")
        self.assertEqual(self.menu(["enter"])[0], "one")
        self.assertEqual(self.menu(["enter"], default=2)[0], "three")
        self.assertEqual(self.menu(["up", "enter"])[0], "three")
        self.assertEqual(self.menu(["end", "j", "k", "k", "enter"])[0], "two")

    def test_back_and_cancel_keys(self):
        for key, exc in (("esc", tui.Back), ("left", tui.Back), ("b", tui.Back),
                         ("q", tui.Cancelled), ("ctrl-c", tui.Cancelled),
                         (KeyboardInterrupt, tui.Cancelled)):
            with self.subTest(key=key):
                with self.assertRaises(exc):
                    self.menu([key])

    def test_no_colour_means_no_sgr(self):
        value, term = self.menu(["down", "enter"], color=False, body=["some body text"])
        self.assertEqual(value, "two")
        self.assertIn("Beta", term.out)
        self.assertIsNone(SGR.search(term.out))

    def test_any_terminal_size_fits_and_navigates(self):
        items = [("v%d" % i, "Option number %d with a very long label that keeps going" % i,
                  "a long hint for option %d explaining many things in detail" % i)
                 for i in range(12)]
        body = ["body line %d " % i + "x" * 150 for i in range(15)]
        body += ["壁紙 wallpaper café é " * 12 for _ in range(15)]
        for size in ((20, 6), (32, 10), (80, 24), (200, 60)):
            with self.subTest(size=size):
                term = FakeTerm(keys=["down"] * 11 + ["enter"], size=size)
                value = tui.TUI(term).menu("s", "Pick an option", items, body=body)
                self.assertEqual(value, "v11")
                for line in CSI.sub("", term.out).split("\n"):
                    self.assertLessEqual(len(line.rstrip("\r")), size[0], repr(line))

    def test_typing_a_line(self):
        term = FakeTerm(keys=["u", "x", "backspace", "s", "enter"])
        self.assertEqual(tui.TUI(term).ask("keyboard_typed", "Enter a layout", ["Type it"]), "us")
        with self.assertRaises(tui.Back):
            tui.TUI(FakeTerm(keys=["enter"])).ask("keyboard_typed", "Enter a layout")
        term = FakeTerm(keys=["e", "enter"])   # a rejected answer is edited, not retyped
        self.assertEqual(tui.TUI(term).ask("keyboard_typed", "Enter a layout", [], "us,d"), "us,de")

    def test_help_key_opens_help_and_returns_to_the_menu(self):
        value, term = self.menu(["?", "esc", "down", "enter"])
        self.assertEqual(value, "two")
        self.assertIn("Up / Down", term.out)

    def test_end_to_end_default_install_with_real_tui(self):
        # main, scope, theme, wallpaper: Enter takes the default each time.
        # On the last screen the default is "Read the full preview", so Apply needs Down.
        term = FakeTerm(keys=["enter"] * 4 + ["down", "enter"])
        be = self.backend()
        rc = tui.run(be, tui.TUI(term), env={"HOME": self.home})
        self.assertEqual(rc, 0)
        self.assertEqual(be.kinds(), ["check", "check", "dry-run", "apply"])
        self.assertEqual(be.argvs("apply"), [PREFIX])
        self.assertEqual(term.keys, [])
        self.assertIn("Finished", term.out)


class PlainTuiTests(Base):
    def term(self, lines):
        return FakeTerm(lines=lines, interactive=False, color=False, unicode=False)

    def menu(self, lines, **kw):
        term = self.term(lines)
        return tui.TUI(term).menu("s", "Pick one", ITEMS, **kw), term

    def test_number_default_and_reprompt(self):
        value, term = self.menu(["2"])
        self.assertEqual(value, "two")
        for text in ("Alpha", "Beta", "Gamma", "2"):
            self.assertIn(text, term.out)
        self.assertNotIn("\x1b", term.out)
        self.assertEqual(term.key_reads, 0)
        self.assertEqual(self.menu([""], default=1)[0], "two")
        value, term = self.menu(["zzz", "99", "3"])
        self.assertEqual((value, term.lines), ("three", []))

    def test_back_quit_and_eof(self):
        for lines, exc in ((["b"], tui.Back), (["q"], tui.Cancelled), ([], tui.Cancelled)):
            with self.subTest(lines=lines):
                with self.assertRaises(exc):
                    self.menu(lines)

    def test_ask(self):
        term = self.term(["  /tmp/x.png  "])
        self.assertEqual(tui.TUI(term).ask("wallpaper_typed", "Wallpaper", ["Type a path"]),
                         "/tmp/x.png")
        self.assertNotIn("\x1b", term.out)
        with self.assertRaises(tui.Back):
            tui.TUI(self.term([""])).ask("wallpaper_typed", "Wallpaper")

    def test_pager_writes_everything_and_reads_no_keys(self):
        term = self.term(["", "", ""])   # spare lines in case it waits for Enter
        tui.TUI(term).pager("preview", "Preview", ["line one", "line two", "line three"])
        for line in ("line one", "line two", "line three"):
            self.assertIn(line, term.out)
        self.assertEqual(term.key_reads, 0)
        self.assertNotIn("\x1b", term.out)

    def test_end_to_end_files_only_with_numbered_prompts(self):
        # 1 Set up Tahoe, 2 Files only, 1 Tahoe Dark, 2 Apply now.
        term = self.term(["1", "2", "1", "2"])
        be = self.offline()
        rc = tui.run(be, tui.TUI(term), env={"HOME": self.home})
        self.assertEqual(rc, 0)
        self.assertEqual(be.argvs("apply"), [PREFIX + ["--files-only"]])
        self.assertEqual((term.lines, term.key_reads), ([], 0))
        self.assertNotIn("\x1b", term.out)
        for error in BLOCKERS:   # the blockers were shown, and did not lock the menu
            self.assertIn(error.split(".")[0], term.out)


if __name__ == "__main__":
    unittest.main()
