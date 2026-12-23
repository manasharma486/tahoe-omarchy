#!/usr/bin/env python3
"""Tests for the Tahoe launchers (Spotlight and the command menu).

Standard library only. Nothing here talks to a desktop, the network or the
clipboard: the helper script runs with a PATH holding a few real tools and the
fake commands of the test, and with HOME and the XDG roots in a temp directory.

    cd tests && python3 -m unittest -v
    TAHOE_LAUNCHER_DIR=<dir with Search.qml> python3 tests/test_launcher.py
"""
import json
import os
import re
import shlex
import shutil
import subprocess
import tempfile
import unittest
from urllib.parse import quote
from xml.sax.saxutils import quoteattr

HERE = os.path.dirname(os.path.abspath(__file__))
REAL_PATH = os.environ.get("PATH") or os.defpath
TOOLS = ("bash", "sh", "env", "cat", "grep", "sed", "head", "tail", "sort", "cut", "tr", "sleep",
         "timeout", "mkdir", "rm", "printf", "id", "dirname", "basename", "jq", "python3")
BASH = shutil.which("bash", path=REAL_PATH)
JQ = shutil.which("jq", path=REAL_PATH)
PYTHON3 = shutil.which("python3", path=REAL_PATH)
QML_FILES = ("Search.qml", "CommandMenu.qml", "MenuData.qml", "LauncherStyle.qml")
NEW_IDS = {"quicklook", "overview", "windows", "weather", "groups"}
BARE_TEXT = re.compile(r"(?<![A-Za-z.])Text\s*\{")
PRIVACY = (
    ("a fixed home path", re.compile(r"/home/[A-Za-z0-9_]|/Users/")),  # privacy-pattern
    ("an e-mail address", re.compile(r"[A-Za-z0-9._%+-]+@[A-Za-z][A-Za-z0-9-]*\.[A-Za-z]{2,}")),  # privacy-pattern
    ("a latitude/longitude pair", re.compile(r"-?\d{1,3}\.\d{4,}\s*,\s*-?\d{1,3}\.\d{4,}")),  # privacy-pattern
    ("a screen resolution", re.compile(  # privacy-pattern
        r"\b(?:1280|1366|1440|1536|1600|1680|1920|2560|2880|3440|3840|5120)\s*[x×]\s*"  # privacy-pattern
        r"(?:720|768|800|900|1024|1050|1080|1200|1440|1600|1800|2160|2880)\b")),  # privacy-pattern
)


def launcher_dir():
    override = os.environ.get("TAHOE_LAUNCHER_DIR")
    path = os.path.abspath(override) if override else os.path.normpath(
        os.path.join(HERE, "..", "home", ".local", "share", "tahoe"))
    if not os.path.isfile(os.path.join(path, "Search.qml")):
        raise AssertionError("no Search.qml in %s: set TAHOE_LAUNCHER_DIR to the launcher directory" % path)
    return path


def read_source(name):
    path = os.path.join(launcher_dir(), name)
    if not os.path.isfile(path):
        raise AssertionError("%s is missing from %s" % (name, launcher_dir()))
    with open(path, encoding="utf-8") as handle:
        return handle.read()


def code_only(text):
    """Drop whole-line // comments (and so never the // of a "file://" string)."""
    return "\n".join(line for line in text.split("\n") if not line.lstrip().startswith("//"))


def clip_key(text):
    return "%d:%d" % (len(text), sum(map(ord, text)))


def stamp(n):
    return "2026-01-01T%02d:%02d:00Z" % divmod(n, 60)


def bracket_counts(text):
    """Count brackets outside strings, comments and (heuristically) regex literals."""
    counts = dict.fromkeys("{}()[]", 0)
    i, n, prev, word = 0, len(text), "", ""
    while i < n:
        c, two = text[i], text[i:i + 2]
        if two == "//":
            i = text.find("\n", i)
            i = n if i < 0 else i
        elif two == "/*":
            i = text.find("*/", i + 2)
            i = n if i < 0 else i + 2
        elif c in "\"'`":
            i += 1
            while i < n and text[i] != c and (c == "`" or text[i] != "\n"):
                i += 2 if text[i] == "\\" else 1
            i, prev, word = i + 1, c, ""
        elif c == "/" and (prev == "" or prev in "(,=:[!&|?{};+-*%<>~^" or word in ("return", "typeof", "case")):
            i, in_class = i + 1, False
            while i < n and text[i] != "\n":
                if text[i] == "\\":
                    i += 2
                    continue
                if text[i] == "[":
                    in_class = True
                elif text[i] == "]":
                    in_class = False
                elif text[i] == "/" and not in_class:
                    break
                i += 1
            i, prev, word = i + 1, "/", ""
        elif c.isspace():
            i += 1
        else:
            if c.isalnum() or c in "_$":
                joined = i > 0 and (text[i - 1].isalnum() or text[i - 1] in "_$")
                word = word + c if joined else c
            else:
                word = ""
                if c in counts:
                    counts[c] += 1
            prev, i = c, i + 1
    return counts


class HelperCase(unittest.TestCase):
    """Runs search/spotlight-sources in a sealed environment."""

    def setUp(self):
        self.script = os.path.join(launcher_dir(), "search", "spotlight-sources")
        self.assertTrue(os.path.isfile(self.script), "missing helper: " + self.script)
        if not BASH:
            self.skipTest("bash not found")
        holder = tempfile.TemporaryDirectory(prefix="tahoe-launcher-test-")
        self.addCleanup(holder.cleanup)
        self.tmp = os.path.realpath(holder.name)
        for name in ("bin", "home", "config", "data", "xdgstate", "state", "work"):
            os.mkdir(os.path.join(self.tmp, name))
        self.bin, self.home, self.config, self.data, self.xdgstate, self.state, self.work = (
            os.path.join(self.tmp, name) for name in ("bin", "home", "config", "data", "xdgstate", "state", "work"))
        self.log = os.path.join(self.tmp, "calls.log")
        self.copied = os.path.join(self.tmp, "wl-copy.stdin")
        self.fakes = []
        for tool in TOOLS:
            real = shutil.which(tool, path=REAL_PATH)
            if real and os.path.exists(real):
                os.symlink(real, os.path.join(self.bin, tool))

    def need(self, *tools):
        for tool in tools:
            if not os.path.exists(os.path.join(self.bin, tool)):
                self.skipTest(tool + " not found")

    def fake(self, name, code=0, out="", stdin_to=None):
        """A command that logs its name, argc and argv (NUL separated), then prints `out`."""
        lines = ["#!" + BASH, "printf '%s\\0' {} \"$#\" \"$@\" >>{}".format(shlex.quote(name), shlex.quote(self.log))]
        if stdin_to:
            lines.append("cat >" + shlex.quote(stdin_to))
        if out:
            lines.append("printf '%s' " + shlex.quote(out))
        lines.append("exit %d" % code)
        path = os.path.join(self.bin, name)
        with open(path, "w", encoding="utf-8") as handle:
            handle.write("\n".join(lines) + "\n")
        os.chmod(path, 0o755)
        self.fakes.append(path)

    def clear(self):
        """Forget the fakes and what they logged (between subTests)."""
        for path in self.fakes + [self.log, self.copied]:
            if os.path.lexists(path):
                os.remove(path)
        self.fakes = []

    def calls(self, only=None):
        if not os.path.exists(self.log):
            return []
        with open(self.log, "rb") as handle:
            parts = handle.read().decode("utf-8", "surrogateescape").split("\0")[:-1]
        found, i = [], 0
        while i < len(parts):
            argc = int(parts[i + 1])
            found.append((parts[i], parts[i + 2:i + 2 + argc]))
            i += 2 + argc
        return [call for call in found if only is None or call[0] == only]

    def helper(self, *args, env=None, unset=()):
        """Run the helper; every mode must exit 0. Returns its stdout as bytes."""
        environ = {"PATH": self.bin, "HOME": self.home, "XDG_CONFIG_HOME": self.config,
                   "XDG_DATA_HOME": self.data, "XDG_STATE_HOME": self.xdgstate,
                   "TAHOE_OMARCHY_STATE": self.state, "LC_ALL": "C.UTF-8"}
        environ.update(env or {})
        for name in unset:
            environ.pop(name, None)
        try:
            done = subprocess.run([BASH, self.script] + list(args), env=environ, cwd=self.work, timeout=20,
                                  stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        except subprocess.TimeoutExpired:
            self.fail("spotlight-sources %r did not finish in 20 s" % (args,))
        self.assertEqual(done.returncode, 0, "spotlight-sources %r must exit 0; stderr: %s"
                         % (args, done.stderr.decode("utf-8", "replace")))
        return done.stdout

    def lines(self, *args, **kwargs):
        return [line for line in self.helper(*args, **kwargs).decode("utf-8").split("\n") if line]

    def write(self, path, content):
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "wb") as handle:
            handle.write(content if isinstance(content, bytes) else content.encode("utf-8"))
        return path

    def write_history(self, entries, state=None):
        return self.write(os.path.join(state or self.state, "clipboard-history.json"),
                          json.dumps(entries, ensure_ascii=False))


class TestHelperBasics(HelperCase):
    def test_syntax(self):
        done = subprocess.run([BASH, "-n", self.script], env={"PATH": self.bin}, cwd=self.work, timeout=20,
                              stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        self.assertEqual(done.returncode, 0, "bash -n failed: " + done.stderr.decode("utf-8", "replace"))

    def test_unknown_or_missing_mode_does_nothing(self):
        for name in ("tahoe-shell", "desktop-search", "tahoe-quicklook", "wl-copy", "qs"):
            self.fake(name)
        for args in ((), ("",), ("nonsense",), ("--help",), ("Actions",), ("overview; home",)):
            with self.subTest(args=args):
                self.assertEqual(self.helper(*args), b"", "an unknown mode must print nothing")
                self.assertEqual(self.calls(), [], "an unknown mode must not run anything")


class TestActions(HelperCase):
    TARGETS = "target shell\n  function ping(): string\ntarget overview\n  function toggle(): void\n  function groups(): void\n"

    def test_no_commands_no_actions(self):
        self.assertEqual(self.lines("actions"), [], "without any command on PATH no action may be offered")

    def test_new_action_ids(self):
        table = (
            ("tahoe-quicklook alone", {"tahoe-quicklook": ""}, {"quicklook"}),
            ("desktop-search alone", {"desktop-search": ""}, {"overview", "windows"}),
            ("tahoe-shell alone, no qs", {"tahoe-shell": ""}, {"overview", "weather"}),
            ("tahoe-shell, qs without the overview target",
             {"tahoe-shell": "", "qs": "target notifcenter\ntarget desktop\ntarget overviewer\n"}, {"overview", "weather"}),
            ("tahoe-shell, qs with the overview target", {"tahoe-shell": "", "qs": self.TARGETS},
             {"overview", "weather", "groups"}),
            ("qs with the overview target but no tahoe-shell", {"qs": self.TARGETS}, set()),
            ("desktop-search and qs, no tahoe-shell", {"desktop-search": "", "qs": self.TARGETS}, {"overview", "windows"}),
            ("everything", {"tahoe-quicklook": "", "desktop-search": "", "tahoe-shell": "", "qs": self.TARGETS}, NEW_IDS),
        )
        for label, fakes, expected in table:
            with self.subTest(label):
                self.clear()
                for name, out in fakes.items():
                    self.fake(name, out=out)
                ids = self.lines("actions")
                self.assertEqual(set(ids) & NEW_IDS, expected, "actions printed %r" % ids)
                self.assertEqual(len(ids), len(set(ids)), "an id was printed twice: %r" % ids)

    def test_shell_targets_and_qs_argv(self):
        self.write(os.path.join(self.data, "tahoe", "shell", "shell.qml"), "import QtQuick")
        self.fake("tahoe-shell")
        self.fake("qs", out="target notifcenter\n  function toggle(): void\ntarget desktop\n")
        ids = self.lines("actions")
        for wanted in ("settings", "notifcenter", "widgets"):
            self.assertIn(wanted, ids)
        self.assertNotIn("groups", ids)
        shell_dir = os.path.join(self.data, "tahoe", "shell")
        self.assertEqual(self.calls("qs"), [("qs", ["-p", shell_dir, "ipc", "--any-display", "show"])])
        for label, env, unset, wanted in (
                ("TAHOE_SHELL_DIR", {"TAHOE_SHELL_DIR": os.path.join(self.tmp, "other shell")}, (),
                 os.path.join(self.tmp, "other shell")),
                ("HOME default", {}, ("XDG_DATA_HOME",), os.path.join(self.home, ".local", "share", "tahoe", "shell"))):
            with self.subTest(label):
                os.remove(self.log)
                self.lines("actions", env=env, unset=unset)
                self.assertEqual(self.calls("qs"), [("qs", ["-p", wanted, "ipc", "--any-display", "show"])])

    def test_shell_path_if_xdg_contains_only_application_data(self):
        self.fake("tahoe-shell")
        self.fake("qs", out="target overview\n")
        shell_dir = os.path.join(self.home, ".local", "share", "tahoe", "shell")
        self.write(os.path.join(shell_dir, "shell.qml"), "import QtQuick")
        self.assertIn("groups", self.lines("actions"))
        self.assertEqual(self.calls("qs"), [("qs", ["-p", shell_dir, "ipc", "--any-display", "show"])])

    def test_existing_action_ids(self):
        for name in ("omarchy-system-lock", "omarchy-system", "systemctl", "omarchy-capture-screenshot",
                     "omarchy-capture-screenrecording", "omarchy-toggle-nightlight", "gio", "hyprpicker"):
            self.fake(name)
        ids = self.lines("actions")
        for wanted in ("lock", "restart", "shutdown", "logout", "sleep", "shot-area", "shot-full", "record",
                       "state:recording", "nightlight", "trash", "picker"):
            self.assertIn(wanted, ids)
        self.assertEqual(set(ids) & (NEW_IDS | {"settings", "notifcenter", "widgets"}), set())
        self.assertIn(("omarchy-capture-screenrecording", ["--status"]), self.calls())
        self.fake("omarchy-capture-screenrecording", code=1)
        ids = self.lines("actions")
        self.assertIn("record", ids)
        self.assertNotIn("state:recording", ids)

    def test_sleep_follows_omarchy_switches(self):
        table = (
            ("no systemctl", {}, False),
            ("systemctl only", {"systemctl": 0}, True),
            ("suspend-off toggle set", {"systemctl": 0, "omarchy-toggle-enabled": 0}, False),
            ("suspend-off toggle unset", {"systemctl": 0, "omarchy-toggle-enabled": 1}, True),
            ("sleep disabled", {"systemctl": 0, "omarchy-sleep-disabled": 0}, False),
            ("sleep not disabled", {"systemctl": 0, "omarchy-sleep-disabled": 1}, True),
        )
        for label, fakes, offered in table:
            with self.subTest(label):
                self.clear()
                for name, code in fakes.items():
                    self.fake(name, code=code)
                self.assertEqual("sleep" in self.lines("actions"), offered)
                if "omarchy-toggle-enabled" in fakes:
                    self.assertIn(("omarchy-toggle-enabled", ["suspend-off"]), self.calls())


class TestOverview(HelperCase):
    SHELL_FAILS = (("exit 1", 1, ""), ("exit 0, target missing", 0, "Target not found.\n"),
                   ("exit 0, function missing", 0, "Function not found.\n"), ("exit 1 with reply", 1, "Target not found.\n"))

    def test_shell_answers(self):
        for fn in ("toggle", "groups"):
            for label, out in (("silent", ""), ("with a reply", "ok\n")):
                with self.subTest(fn=fn, reply=label):
                    self.clear()
                    self.fake("tahoe-shell", out=out)
                    self.fake("desktop-search")
                    self.helper("overview", fn)
                    self.assertEqual(self.calls(), [("tahoe-shell", ["ipc", "overview", fn])],
                                     "the shell answered, so nothing else may run")

    def test_falls_back_to_window_spread(self):
        for fn in ("toggle", "groups"):
            for label, code, out in self.SHELL_FAILS:
                with self.subTest(fn=fn, shell=label):
                    self.clear()
                    self.fake("tahoe-shell", code=code, out=out)
                    self.fake("desktop-search")
                    self.helper("overview", fn)
                    self.assertEqual(self.calls(), [("tahoe-shell", ["ipc", "overview", fn]), ("desktop-search", ["windows"])])

    def test_without_shell(self):
        for fn in ("toggle", "groups"):
            with self.subTest(fn=fn):
                self.clear()
                self.fake("desktop-search")
                self.helper("overview", fn)
                self.assertEqual(self.calls(), [("desktop-search", ["windows"])])

    def test_without_fallback(self):
        for fn in ("toggle", "groups"):
            with self.subTest(fn=fn, case="shell fails, no desktop-search"):
                self.clear()
                self.fake("tahoe-shell", code=1)
                self.helper("overview", fn)
                self.assertEqual(self.calls(), [("tahoe-shell", ["ipc", "overview", fn])])
            with self.subTest(fn=fn, case="neither command"):
                self.clear()
                self.assertEqual(self.helper("overview", fn), b"")
                self.assertEqual(self.calls(), [])

    def test_other_arguments_run_nothing(self):
        self.fake("tahoe-shell")
        self.fake("desktop-search")
        marker = os.path.join(self.work, "x")
        self.write(marker, "keep")
        for args in ((), ("",), ("toggle; rm -rf x",), ("TOGGLE",), ("toggle groups",), (" toggle",), ("groups\n",),
                     ("windows",), ("--help",), ("$(rm -rf x)",), ("../toggle",)):
            with self.subTest(args=args):
                self.assertEqual(self.helper("overview", *args), b"")
                self.assertEqual(self.calls(), [], "only toggle and groups may reach a command")
        self.assertTrue(os.path.isfile(marker))


class TestHome(HelperCase):
    ODD_NAMES = ("Quarterly Report (draft) #2.txt", "Résumé — notes (v2) #3 100%.txt",
                 "it's \"quoted\" $HOME & co.txt", "%41 is not A; a+b=c, [x] {y} ~ what?.md",
                 "日本語 ファイル.txt", "  leading and trailing  ", "back\\slash `tick` <tag> *.log")

    def href(self, path):
        return "file://" + quote(path)

    def doc(self, name):
        return self.write(os.path.join(self.tmp, "docs dir", name), "x")

    def write_xbel(self, entries):
        rows = ['<?xml version="1.0" encoding="UTF-8"?>', '<xbel version="1.0">']
        for href, attrs in entries:
            extra = "".join(" %s=%s" % (key, quoteattr(value)) for key, value in attrs.items())
            rows.append("  <bookmark href=%s%s><title>t</title></bookmark>" % (quoteattr(href), extra))
        self.write(os.path.join(self.data, "recently-used.xbel"), "\n".join(rows + ["</xbel>", ""]))

    def files(self, **kwargs):
        out = self.helper("home", **kwargs)
        for line in out.split(b"\n"):
            self.assertTrue(line == b"" or line.startswith((b"pin ", b"file ")), "unexpected home line: %r" % line)
        return [line[5:] for line in out.split(b"\n") if line.startswith(b"file ")]

    def test_nothing_to_read(self):
        self.assertEqual(self.helper("home"), b"")

    def test_pins(self):
        self.need("jq")
        pinned = ["firefox", "org.example.Files.desktop", 7, None, {"id": "x"}, ["y"], True, "My App"]
        self.write(os.path.join(self.config, "omarchy", "shell.json"), json.dumps({"dock": {"pinned": pinned}}))
        self.assertEqual(self.lines("home"), ["pin firefox", "pin org.example.Files.desktop", "pin My App"])
        for label, content in (("no pins", "{}"), ("pins not a list", '{"dock":{"pinned":"firefox"}}'), ("broken", "{")):
            with self.subTest(label):
                self.write(os.path.join(self.config, "omarchy", "shell.json"), content)
                self.assertEqual(self.helper("home"), b"")

    def test_pins_follow_home_without_xdg(self):
        self.need("jq")
        self.write(os.path.join(self.home, ".config", "omarchy", "shell.json"), '{"dock":{"pinned":["a"]}}')
        self.assertEqual(self.lines("home", unset=("XDG_CONFIG_HOME",)), ["pin a"])

    def test_recent_documents_with_unavailable_user_python(self):
        shim = os.path.join(self.bin, "python3")
        if os.path.islink(shim):
            os.unlink(shim)
        self.fake("python3", code=1)
        path = self.doc("example.txt")
        self.write_xbel([(self.href(path), {"modified": stamp(1)})])
        self.assertEqual(self.files(), [os.fsencode(path)])

    def test_pins_with_separate_empty_xdg_directory(self):
        self.need("jq")
        self.write(os.path.join(self.home, ".config", "omarchy", "shell.json"), '{"dock":{"pinned":["browser"]}}')
        self.assertEqual(self.lines("home"), ["pin browser"])

    def test_odd_file_names_come_back_exactly(self):
        self.need("python3")
        paths = [self.doc(name) for name in self.ODD_NAMES]
        self.write_xbel([(self.href(path), {"modified": stamp(i)}) for i, path in enumerate(paths)])
        self.assertEqual(self.files(), [os.fsencode(path) for path in reversed(paths)])

    def test_newest_first_by_latest_stamp(self):
        self.need("python3")
        a, b, c, d = (self.doc(name) for name in ("a.txt", "b.txt", "c.txt", "d.txt"))
        self.write_xbel([
            (self.href(d), {"added": stamp(5)}),
            (self.href(b), {"added": stamp(8), "modified": stamp(3), "visited": stamp(3)}),
            (self.href(a), {"added": stamp(1), "modified": stamp(9), "visited": stamp(2)}),
            (self.href(c), {"added": stamp(1), "modified": stamp(1), "visited": stamp(7)}),
        ])
        self.assertEqual(self.files(), [os.fsencode(path) for path in (a, b, c, d)])

    def test_only_existing_plain_files_once(self):
        self.need("python3")
        good, other = self.doc("good one.txt"), self.doc("other.txt")
        folder = os.path.join(self.tmp, "docs dir", "folder")
        os.mkdir(folder)
        newline, tab = self.doc("bad\nfile injected.txt"), self.doc("tab\there.txt")
        self.write_xbel([
            (self.href(good), {"modified": stamp(21)}),
            (self.href(good), {"modified": stamp(20)}),
            (self.href(os.path.join(self.tmp, "docs dir", "gone.txt")), {"modified": stamp(30)}),
            (self.href(folder), {"modified": stamp(31)}),
            (self.href(newline), {"modified": stamp(32)}),
            (self.href(tab), {"modified": stamp(33)}),
            ("sftp://host.invalid" + quote(other), {"modified": stamp(34)}),
            ("https://example.invalid/page", {"modified": stamp(35)}),
            ("trash:///other.txt", {"modified": stamp(36)}),
            (quote(other), {"modified": stamp(37)}),
            (self.href(other), {"modified": stamp(10)}),
        ])
        self.assertEqual(self.files(), [os.fsencode(good), os.fsencode(other)])

    def test_at_most_twelve(self):
        self.need("python3")
        paths = [self.doc("note %02d.txt" % i) for i in range(20)]
        self.write_xbel([(self.href(path), {"visited": stamp(i)}) for i, path in enumerate(paths)])
        self.assertEqual(self.files(), [os.fsencode(path) for path in reversed(paths[8:])])

    def test_malformed_xbel(self):
        self.need("python3")
        path = self.doc("real.txt")
        for label, content in (("truncated", '<xbel><bookmark href="%s"' % self.href(path)), ("not xml", "\x00\x01 nope"),
                               ("empty", "")):
            with self.subTest(label):
                self.write(os.path.join(self.data, "recently-used.xbel"), content)
                self.assertEqual(self.helper("home"), b"")

    def test_pins_and_files_together(self):
        self.need("jq", "python3")
        path = self.doc("both.txt")
        self.write(os.path.join(self.config, "omarchy", "shell.json"), '{"dock":{"pinned":["one","two"]}}')
        self.write_xbel([(self.href(path), {"added": stamp(1)})])
        self.assertEqual(sorted(self.helper("home").split(b"\n")),
                         sorted([b"", b"pin one", b"pin two", b"file " + os.fsencode(path)]))


class TestClipboard(HelperCase):
    def setUp(self):
        super().setUp()
        self.need("jq")

    def listing(self, **kwargs):
        out = self.helper("clipboard", **kwargs).decode("utf-8")
        self.assertEqual(len([line for line in out.split("\n") if line]), 1, "expected one JSON line, got %r" % out)
        value = json.loads(out)
        self.assertIsInstance(value, list)
        return value

    def test_entries(self):
        long_text = "".join("line %d — “quoted” é\n" % i for i in range(80))
        self.assertGreater(len(long_text), 600)
        shot = os.path.join(self.state, "clipboard-images", "shot one.png")
        self.write_history([
            {"type": "text", "text": "hello"},
            "bare string",
            {"type": "text", "text": "  \n\t "},
            {"type": "image", "path": shot, "mime": "image/jpeg", "capturedAt": "2026-01-02T03:04:05Z"},
            {"type": "image", "path": shot},
            42, None, {"type": "weird", "text": "x"}, {"type": "text"}, ["nested"], {"type": "image"},
            {"type": "text", "text": long_text},
        ])
        got = self.listing()
        text = lambda i, t: {"i": i, "y": "t", "n": len(t), "k": clip_key(t), "t": t[:600]}
        self.assertEqual([e for e in got if e.get("y") == "t"], [text(0, "hello"), text(1, "bare string"), text(11, long_text)])
        images = [e for e in got if e.get("y") == "i"]
        self.assertEqual([(e.get("i"), e.get("p"), e.get("m")) for e in images],
                         [(3, shot, "image/jpeg"), (4, shot, "image/png")])
        self.assertEqual(images[0].get("w"), "2026-01-02T03:04:05Z")
        self.assertIn("w", images[1])
        self.assertEqual([e["i"] for e in got], [0, 1, 3, 4, 11], "entries keep the history's order")

    def test_at_most_300(self):
        self.write_history(["entry %d" % i for i in range(350)])
        self.assertEqual([e["i"] for e in self.listing()], list(range(300)))

    def test_fails_soft(self):
        self.assertEqual(self.helper("clipboard"), b"", "a missing history prints nothing")
        for label, content in (("object", '{"a": 1}'), ("string", '"text"'), ("number", "3"), ("broken", "[{")):
            with self.subTest(label):
                self.write(os.path.join(self.state, "clipboard-history.json"), content)
                self.assertEqual(self.helper("clipboard").strip(), b"")

    def test_state_directory(self):
        self.write_history(["from tahoe state"])
        self.write_history(["from xdg state"], os.path.join(self.xdgstate, "omarchy"))
        self.write_history(["from home state"], os.path.join(self.home, ".local", "state", "omarchy"))
        for label, unset, wanted in (("TAHOE_OMARCHY_STATE wins", (), "from tahoe state"),
                                     ("XDG_STATE_HOME", ("TAHOE_OMARCHY_STATE",), "from xdg state"),
                                     ("HOME", ("TAHOE_OMARCHY_STATE", "XDG_STATE_HOME"), "from home state")):
            with self.subTest(label):
                self.assertEqual([e["t"] for e in self.listing(unset=unset)], [wanted])


class TestClipCopy(HelperCase):
    LONG = "first line\n\tsecond 'single' \"double\" \\ $HOME `x` — é 日本\n" + "0123456789 " * 80 + "end"

    def setUp(self):
        super().setUp()
        self.images = os.path.join(self.state, "clipboard-images")
        self.shot = self.write(os.path.join(self.images, "shot one.png"), b"\x89PNG\r\n\x1a\n\x00\xff\xfe binary\n")
        self.write_history(["short", {"type": "text", "text": self.LONG}, {"type": "image", "path": self.shot},
                            {"type": "text", "text": "ends with newlines\n\n"}])

    def copied_bytes(self):
        with open(self.copied, "rb") as handle:
            return handle.read()

    def assert_nothing_copied(self):
        self.assertEqual(self.calls("wl-copy"), [], "wl-copy must not run")
        self.assertFalse(os.path.exists(self.copied))

    def test_text(self):
        self.need("jq")
        table = (("at its index", "1", self.LONG), ("moved to another index", "0", self.LONG),
                 ("index past the end", "99", self.LONG), ("trailing newlines kept", "3", "ends with newlines\n\n"),
                 ("bare string", "0", "short"))
        for label, index, text in table:
            with self.subTest(label):
                self.clear()
                self.fake("wl-copy", stdin_to=self.copied)
                self.assertEqual(self.helper("clip-copy", "text", index, clip_key(text)), b"")
                self.assertEqual(self.calls("wl-copy"), [("wl-copy", [])])
                self.assertEqual(self.copied_bytes(), text.encode("utf-8"))

    def test_text_refused(self):
        self.need("jq")
        key = clip_key(self.LONG)
        self.fake("wl-copy", stdin_to=self.copied)
        for label, args in (("unknown key", ("1", "5:1")), ("key of nothing at all", ("1", "nonsense")),
                            ("index not a number", ("abc", key)), ("index with a command", ("1; echo x", key)),
                            ("negative index", ("-1", key)), ("empty index", ("", key)), ("no key", ("1",)),
                            ("empty key", ("1", "")), ("no arguments", ())):
            with self.subTest(label):
                self.assertEqual(self.helper("clip-copy", "text", *args), b"")
                self.assert_nothing_copied()

    def test_image(self):
        self.fake("wl-copy", stdin_to=self.copied)
        self.assertEqual(self.helper("clip-copy", "image", "image/png", self.shot), b"")
        self.assertEqual(self.calls("wl-copy"), [("wl-copy", ["--type", "image/png"])])
        self.assertEqual(self.copied_bytes(), b"\x89PNG\r\n\x1a\n\x00\xff\xfe binary\n")

    def test_image_refused(self):
        self.fake("wl-copy", stdin_to=self.copied)
        outside = self.write(os.path.join(self.state, "outside.png"), b"outside")
        elsewhere = self.write(os.path.join(self.tmp, "elsewhere", "clipboard-images", "x.png"), b"elsewhere")
        os.mkdir(os.path.join(self.images, "folder"))
        for label, mime, path in (
                ("outside the image store", "image/png", outside),
                ("another clipboard-images directory", "image/png", elsewhere),
                ("dot-dot back into the store", "image/png", os.path.join(self.images, "..", "clipboard-images", "shot one.png")),
                ("dot-dot out of the store", "image/png", os.path.join(self.images, "..", "outside.png")),
                ("missing file", "image/png", os.path.join(self.images, "gone.png")),
                ("a directory", "image/png", os.path.join(self.images, "folder")),
                ("the store itself", "image/png", self.images),
                ("text mime", "text/plain", self.shot), ("empty mime", "", self.shot),
                ("mime that only contains image/", "text/image/png", self.shot)):
            with self.subTest(label):
                self.assertEqual(self.helper("clip-copy", "image", mime, path), b"")
                self.assert_nothing_copied()

    def test_other_kinds_and_no_wl_copy(self):
        key = clip_key(self.LONG)
        for args in (("text", "1", key), ("image", "image/png", self.shot)):
            with self.subTest("no wl-copy", args=args[0]):
                self.assertEqual(self.helper("clip-copy", *args), b"")
        self.fake("wl-copy", stdin_to=self.copied)
        for args in ((), ("file", "1", key), ("", "1", key)):
            with self.subTest("unknown kind", args=args):
                self.assertEqual(self.helper("clip-copy", *args), b"")
                self.assert_nothing_copied()


class TestSources(unittest.TestCase):
    """Static checks on the QML sources."""

    def code(self, name):
        return code_only(read_source(name))

    def need(self, name, text, *patterns, literal=True):
        for pattern in patterns:
            found = pattern in text if literal else re.search(pattern, text)
            self.assertTrue(found, "%s should contain %s" % (name, pattern))

    def test_qml_name_collisions(self):
        # QML reserves onXxx for handlers. Text.style is an integer enum
        # which also takes precedence over any outer object named style.
        self.assertNotRegex(self.code("LauncherStyle.qml"), r"\bproperty\s+\w+\s+on[A-Z]")
        for name in ("Search.qml", "CommandMenu.qml"):
            self.assertNotRegex(self.code(name), r"\bLauncherStyle\s*\{\s*id:\s*style\b")

    def test_style(self):
        text = self.code("LauncherStyle.qml")
        self.assertNotIn("pragma Singleton", text, "both launchers instantiate the style; it is no singleton")
        self.need("LauncherStyle.qml", text, "TAHOE_CONFIG_DIR", "TAHOE_OMARCHY_STATE", "XDG_CONFIG_HOME", "XDG_STATE_HOME",
                  "colors.toml", "shell-config.json", "reduceMotion", "accentOverride", '"Inter"')
        self.need("LauncherStyle.qml", text, r"component\s+Label\s*:", r"component\s+Surface\s*:",
                  r"component\s+KeyHint\s*:", literal=False)
        self.assertGreaterEqual(text.count("Text.PlainText"), len(BARE_TEXT.findall(text)),
                                "every Text in LauncherStyle.qml must set textFormat: Text.PlainText")

    def test_launchers_use_the_style(self):
        for name in ("Search.qml", "CommandMenu.qml"):
            with self.subTest(name):
                text = self.code(name)
                self.need(name, text, r"(?<![A-Za-z.])LauncherStyle\s*\{", r"LauncherStyle\.Label\b", literal=False)
                self.assertIsNone(BARE_TEXT.search(text), name + ": use LauncherStyle.Label (plain text), not a bare Text")
                colours = re.findall(r'"#[0-9a-fA-F]{3,8}"', text)
                self.assertEqual(colours, [], name + ": colours belong in LauncherStyle.qml")
                families = re.findall(r'"(?:Inter(?: Display| Variable)?|Adwaita Sans|JetBrainsMono Nerd Font[^"]*)"', text)
                self.assertEqual(families, [], name + ": font families belong in LauncherStyle.qml")
        self.need("CommandMenu.qml", self.code("CommandMenu.qml"), r"\.dur\s*\(", literal=False)

    def test_no_private_or_fixed_data(self):
        texts = {name: read_source(name) for name in QML_FILES + (os.path.join("search", "spotlight-sources"),)}
        with open(os.path.abspath(__file__), encoding="utf-8") as handle:
            texts["tests/test_launcher.py"] = "\n".join(
                line for line in handle.read().split("\n") if "privacy-pattern" not in line)
        for name, text in texts.items():
            for what, pattern in PRIVACY:
                with self.subTest(file=name, check=what):
                    found = pattern.search(text)
                    self.assertIsNone(found, "%s contains %s: %r" % (name, what, found and found.group(0)))

    def test_search_interface_kept(self):
        text = self.code("Search.qml")
        self.need("Search.qml", text, r'WlrLayershell\.namespace\s*:\s*"tahoe-search"', r'target\s*:\s*"search"', literal=False)
        self.need("Search.qml", text, "TAHOE_VIEW", "TAHOE_FOCUS_ORDER", "TAHOE_SEARCH_DRYRUN", '"DRYRUN "', "tahoe-menu",
                  "find-files", "clip-copy", "xdg-open", "wl-copy", "spotlight-sources")

    def test_search_quick_look(self):
        text = self.code("Search.qml")
        self.need("Search.qml", text, "Qt.Key_Y", "ControlModifier", "MetaModifier", "LauncherStyle.KeyHint", "Quick Look")
        self.need("Search.qml", text, r'\[\s*"tahoe-quicklook"\s*,\s*"--"\s*,', literal=False)
        for literal in re.findall(r'"(?:[^"\\\n]|\\.)*"|\'(?:[^\'\\\n]|\\.)*\'', text):
            if "tahoe-quicklook" in literal:
                self.assertIsNone(re.search(r"\bsh -c\b|\bbash\b", literal), "Quick Look must not go through a shell: " + literal)
        for line in text.split("\n"):
            if "tahoe-quicklook" in line:
                self.assertIsNone(re.search(r'"-c"|"(?:ba|z|da)?sh"', line), "Quick Look must not go through a shell: " + line.strip())

    def test_search_actions(self):
        text = self.code("Search.qml")
        self.need("Search.qml", text, r'"overview"\s*,\s*"toggle"', r'"overview"\s*,\s*"groups"',
                  r'\[\s*"tahoe-shell"\s*,\s*"settings"\s*,\s*"WeatherPage"\s*\]',
                  r'\[\s*"desktop-search"\s*,\s*"windows"\s*\]', literal=False)
        for action in sorted(NEW_IDS):
            self.need("Search.qml", text, r'add\(\s*"%s"' % action, literal=False)
        for match in re.finditer(r'add\(\s*"overview"', text):
            following = re.search(r"add\(", text[match.end():])
            call = text[match.start():match.end() + (following.start() if following else 800)]
            self.assertIsNone(re.search(r'"desktop-search"\s*,\s*"windows"', call),
                              "the overview action must go through spotlight-sources (which falls back itself)")

    def test_search_encodes_file_urls(self):
        self.need("Search.qml", self.code("Search.qml"), "encodeURIComponent", "file://")

    def test_command_menu_kept(self):
        text = self.code("CommandMenu.qml")
        self.need("CommandMenu.qml", text, r'WlrLayershell\.namespace\s*:\s*"tahoe-command-menu"', r'target\s*:\s*"commandMenu"',
                  r"function\s+open\s*\(", r"function\s+close\s*\(", r"function\s+toggle\s*\(", r"function\s+quit\s*\(",
                  r'Qt\.resolvedUrl\(\s*"MenuData\.qml"\s*\)', literal=False)
        self.need("CommandMenu.qml", text, "Omarchy Menu…", "Show All Windows", "tahoe-shell ipc overview toggle",
                  "desktop-search windows", "Target not found", "LauncherStyle.KeyHint")
        self.assertNotIn("omarchy-hyprland-animations-off", text, "the motion check lives in LauncherStyle.qml")

    def test_menu_data(self):
        text = self.code("MenuData.qml")
        self.need("MenuData.qml", text, "overview toggle", "overview groups", "spotlight-sources", "desktop-search windows",
                  "tahoe-quicklook", "tahoe-shell settings WeatherPage", "Show All Windows", "Window Groups", "Quick Look",
                  "XDG_CONFIG_HOME")
        self.need("MenuData.qml", text, r"signal\s+dismissRequested\b", r"function\s+activate\s*\(", r"function\s+back\s*\(",
                  r"function\s+reset\s*\(", r'"env"\s*,\s*"-u"\s*,\s*"MALLOC_CONF"', literal=False)
        for match in re.finditer(r'HOME"\s*\)\s*\+\s*"/\.config', text):
            self.assertIn("XDG_CONFIG_HOME", text[max(0, match.start() - 200):match.start()],
                          "MenuData.qml: $HOME/.config is only the fallback for XDG_CONFIG_HOME")

    def test_brackets_balance(self):
        for name in QML_FILES:
            with self.subTest(name):
                counts = bracket_counts(read_source(name))
                for opening, closing in ("{}", "()", "[]"):
                    self.assertEqual(counts[opening], counts[closing], "%s: %d '%s' but %d '%s'"
                                     % (name, counts[opening], opening, counts[closing], closing))


if __name__ == "__main__":
    unittest.main(verbosity=2)
