"""Quick Look: preview.py and the tahoe-quicklook launcher.

Hermetic by construction. Every file lives in a TemporaryDirectory, HOME points
into it, and file/pdfinfo/pdftoppm/ffmpeg/qs/hyprctl/tahoe-shell are replaced by
fakes. No desktop session, clipboard, network or personal file is touched, and
nothing is written to the source tree (the sources are compiled in memory).

"""
import base64
import contextlib
import io
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import types
import unittest
from unittest import mock
from urllib.parse import unquote_to_bytes

ROOT = Path(os.environ.get("TAHOE_TEST_HOME") or Path(__file__).resolve().parents[1] / "home")
LAUNCHER = ROOT / ".local/bin/tahoe-quicklook"
PREVIEW = ROOT / ".local/share/tahoe/shell/tools/preview.py"

# Names a file manager can legitimately hand over. None may be split, globbed,
# read as an option, or change meaning on the way to the preview.
SPECIAL = [
    "two words.txt",
    "-leading-dash.txt",
    "--help",
    "quote's \"double\" `tick` $HOME.txt",
    "semi;colon & pipe|.txt",
    "hash#frag?query=1&x.txt",
    "percent%20%41.txt",
    "line\nbreak.txt",
    "tab\there.txt",
    "*glob[1]?.txt",
    "ünïcödé 日本語 🙂.txt",
]
CLIPBOARD = {"wl-paste", "wl-copy", "xclip", "xsel", "cliphist", "copyq"}


def setUpModule():
    missing = [str(path) for path in (LAUNCHER, PREVIEW) if not path.is_file()]
    if missing:
        raise FileNotFoundError("Quick Look sources not found (set TAHOE_TEST_HOME): " + ", ".join(missing))


def load(name, path):
    """Compile a script in memory: no __pycache__, and `__main__` blocks stay dormant."""
    module = types.ModuleType(name)
    module.__file__ = str(path)
    exec(compile(path.read_bytes(), str(path), "exec"), module.__dict__)
    return module


class Fixture(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix="tahoe-quicklook-")
        self.addCleanup(temp.cleanup)
        self.base = Path(temp.name).resolve()
        self.home = self.base / "home"
        self.files = self.base / "files"
        self.home.mkdir()
        self.files.mkdir()

    def put(self, name, data=b"body\n", parent=None):
        path = (parent or self.files) / name
        path.write_bytes(data)
        return path

    def chdir(self, path):
        self.addCleanup(os.chdir, os.getcwd())
        os.chdir(path)


class Tools:
    """Stand-in for preview.command(): records each argv and answers from a table."""

    def __init__(self, **replies):
        self.replies = replies
        self.calls = []

    def __call__(self, *args):
        self.calls.append(args)
        return self.replies.get(args[0], b"")


class PreviewCase(Fixture):
    def setUp(self):
        super().setUp()
        self.preview = load("tahoe_preview_under_test", PREVIEW)
        # Even code that bypasses command() cannot reach a real tool.
        guard = mock.patch.object(self.preview.subprocess, "run",
                                  side_effect=FileNotFoundError("external tools are disabled in tests"))
        guard.start()
        self.addCleanup(guard.stop)

    def look(self, path, page=1, mime="text/plain", **tools):
        self.tools = Tools(file=mime.encode() + b"\n", **tools)
        with mock.patch.object(self.preview, "command", self.tools):
            info = self.preview.metadata(str(path), page)
        json.dumps(info)  # The shell parses this; it must always serialise.
        return info

    def call(self, tool):
        calls = [args for args in self.tools.calls if args[0] == tool]
        self.assertEqual(len(calls), 1, self.tools.calls)
        return calls[0]

    def assertNoPreview(self, info):
        self.assertEqual(info["kind"], "info", info)
        for key in ("text", "image", "files"):
            self.assertNotIn(key, info)


class Preview(PreviewCase):
    def test_text_file(self):
        path = self.put("notes.txt", "héllo\nwörld\n".encode())
        info = self.look(path)
        self.assertEqual((info["kind"], info["text"], info["truncated"]), ("text", "héllo\nwörld\n", False))
        self.assertEqual((info["name"], info["parent"], info["path"]), ("notes.txt", str(self.files), str(path)))
        self.assertEqual(info["url"], path.as_uri())
        self.assertTrue(info["summary"].startswith("text/plain"), info["summary"])
        self.assertRegex(info["date"], r"^\d{2} \w+ \d{4}, \d{2}:\d{2}$")
        self.assertEqual({args[0] for args in self.tools.calls}, {"file"})
        self.assertEqual(self.tools.calls[0][-2:], ("--", str(path)))

    def test_text_is_bounded_and_bom_is_dropped(self):
        self.assertEqual(self.look(self.put("bom.txt", b"\xef\xbb\xbfhi\n"))["text"], "hi\n")
        info = self.look(self.put("exact.txt", b"a" * 65536))
        self.assertEqual((len(info["text"]), info["truncated"]), (65536, False))
        info = self.look(self.put("long.txt", b"a" * 65536 + b"TAIL"))
        self.assertEqual((len(info["text"]), info["truncated"]), (65536, True))
        self.assertNotIn("TAIL", info["text"])

    def test_empty_file_is_not_an_error(self):
        info = self.look(self.put("empty.txt", b""), mime="inode/x-empty")
        self.assertEqual(info["kind"], "text")
        self.assertLessEqual({args[0] for args in self.tools.calls}, {"file"})

    def test_binary_is_described_not_dumped(self):
        for name, data in (("nul.bin", bytes(range(256)) * 8), ("noise.bin", b"\x80\x81\x82\x83" * 300)):
            with self.subTest(name=name):
                path = self.put(name, data)
                info = self.look(path, mime="application/octet-stream")
                self.assertNoPreview(info)
                self.assertTrue(info["summary"].startswith("application/octet-stream"), info["summary"])
                self.assertEqual(info["url"], path.as_uri())

    def test_size_labels(self):
        for size, label in ((5, "5 bytes"), (1536, "1.5 KB"), (1048576, "1.0 MB")):
            with self.subTest(size=size):
                info = self.look(self.put(f"{size}.bin", b"\0" * size), mime="application/octet-stream")
                self.assertTrue(info["summary"].endswith(label), info["summary"])

    def test_special_names_survive_unchanged(self):
        for name in SPECIAL:
            with self.subTest(name=name):
                path = self.put(name)
                info = self.look(path)
                self.assertEqual((info["kind"], info["text"]), ("text", "body\n"))
                self.assertEqual((info["name"], info["path"]), (name, str(path)))
                self.assertEqual(json.loads(json.dumps(info)), info)
                # The URL is what the shell opens: fully escaped and reversible.
                self.assertNotRegex(info["url"], r"[#?\s]")
                self.assertEqual(unquote_to_bytes(info["url"].removeprefix("file://")), os.fsencode(str(path)))
                # One argv element, after "--", so a name can never be an option.
                self.assertEqual(self.tools.calls[0][-2:], ("--", str(path)))

    def test_name_that_is_not_utf8(self):
        raw = os.fsencode(str(self.files)) + b"/latin-\xe9.txt"
        try:
            with open(raw, "wb") as handle:
                handle.write(b"body\n")
        except OSError:
            self.skipTest("filesystem refuses names that are not UTF-8")
        info = self.look(os.fsdecode(raw))
        self.assertEqual((info["kind"], info["text"]), ("text", "body\n"))
        self.assertEqual(unquote_to_bytes(info["url"].removeprefix("file://")), raw)
        self.assertEqual(json.loads(json.dumps(info)), info)

    def test_relative_dash_name_is_made_absolute_before_any_tool_sees_it(self):
        path = self.put("-rf")
        self.chdir(self.files)
        info = self.look("-rf")
        self.assertEqual((info["kind"], info["path"]), ("text", str(path)))
        self.assertEqual(self.tools.calls[0][-1], str(path))

    def test_folder_lists_visible_entries_folders_first(self):
        folder = self.files / "Folder"
        for name in ("sub", "Zeta"):
            (folder / name).mkdir(parents=True)
        for name in ("b.txt", "A.txt", ".hidden", "sub/inner.txt"):
            self.put(name, parent=folder)
        (folder / "gone").symlink_to(folder / "nowhere")
        info = self.look(folder)
        self.assertEqual(info["kind"], "folder")
        self.assertEqual([entry["name"] for entry in info["files"]], ["sub", "Zeta", "A.txt", "b.txt", "gone"])
        self.assertEqual([entry["folder"] for entry in info["files"]], [True, True, False, False, False])
        self.assertEqual([entry["path"] for entry in info["files"]],
                         [str(folder / entry["name"]) for entry in info["files"]])
        self.assertRegex(info["summary"], r"\b5 visible items$")
        self.assertEqual(self.tools.calls, [])  # Listing a folder never runs a tool.

    def test_preview_may_cut_a_multibyte_character(self):
        info = self.look(self.put("unicode.txt", b"a" * 65535 + "⚡".encode()))
        self.assertTrue(info["truncated"])
        self.assertEqual(info["text"], "a" * 65535)

    def test_folder_counts_and_limits(self):
        empty, single, large = (self.files / name for name in ("empty", "single", "large"))
        for folder in (empty, single, large):
            folder.mkdir()
        self.put("only.txt", parent=single)
        for index in range(600):
            self.put(f"{index:04}.txt", b"", parent=large)
        self.assertEqual(self.look(empty)["files"], [])
        self.assertRegex(self.look(empty)["summary"], r"\b0 visible items$")
        self.assertRegex(self.look(single)["summary"], r"\b1 visible item$")
        self.assertEqual(len(self.look(large)["files"]), 500)
        self.assertNotIn("visible item", self.look(large)["summary"])

    def test_folder_with_special_names(self):
        folder = self.files / "odd names"
        folder.mkdir()
        for name in SPECIAL:
            self.put(name, parent=folder)
        info = self.look(folder)
        self.assertEqual(sorted(entry["name"] for entry in info["files"]), sorted(SPECIAL))
        self.assertEqual(json.loads(json.dumps(info)), info)

    def test_symlink_keeps_its_own_name(self):
        link = self.files / "link.txt"
        link.symlink_to(self.put("target.txt"))
        info = self.look(link)
        self.assertEqual((info["kind"], info["name"], info["path"]), ("text", "link.txt", str(link)))

    def test_missing_dangling_and_looping_paths_are_reported_not_raised(self):
        dangling, loop = self.files / "dangling", self.files / "loop"
        dangling.symlink_to(self.files / "nowhere")
        loop.symlink_to(loop)
        for path in (self.files / "absent.txt", dangling, loop):
            with self.subTest(path=path.name):
                info = self.look(path)
                self.assertNoPreview(info)
                self.assertTrue(info["summary"])
                self.assertEqual(self.tools.calls, [])

    @unittest.skipIf(os.geteuid() == 0, "root ignores file modes")
    def test_unreadable_file_and_folder(self):
        secret, locked = self.put("secret.txt"), self.files / "locked"
        locked.mkdir()
        self.put("inside.txt", parent=locked)
        for path in (secret, locked):
            path.chmod(0)
            self.addCleanup(path.chmod, 0o700)
            with self.subTest(path=path.name):
                self.assertNoPreview(self.look(path))

    def test_image_is_referenced_never_converted(self):
        path = self.put("pic #1?.png", b"\x89PNG\r\n\x1a\n")
        info = self.look(path, mime="image/png")
        self.assertEqual((info["kind"], info["image"]), ("image", path.as_uri()))
        self.assertEqual({args[0] for args in self.tools.calls}, {"file"})

    def test_pdf_page_is_rendered_and_clamped(self):
        path = self.put("-report #1.pdf", b"%PDF-1.7\n")
        jpeg = b"\xff\xd8fake-jpeg"
        for asked, shown in ((1, 1), (2, 2), (0, 1), (-7, 1), (99, 3)):
            with self.subTest(page=asked):
                info = self.look(path, asked, mime="application/pdf",
                                 pdfinfo=b"Title: x\nPages:          3\n", pdftoppm=jpeg)
                self.assertEqual((info["kind"], info["page"], info["pages"]), ("image", shown, 3))
                self.assertEqual(info["image"], "data:image/jpeg;base64," + base64.b64encode(jpeg).decode())
                render = self.call("pdftoppm")
                self.assertIn("-singlefile", render)
                self.assertEqual(render[render.index("-f") + 1], str(shown))
                self.assertEqual(render[-1], str(path))
                self.assertEqual(self.call("pdfinfo")[-1], str(path))

    def test_pdf_without_poppler_or_password_explains_itself(self):
        info = self.look(self.put("locked.pdf", b"%PDF-1.7\n"), mime="application/pdf")
        self.assertNoPreview(info)
        self.assertTrue(info.get("message"))

    def test_media_gets_one_local_frame(self):
        png = b"\x89PNG-fake"
        for mime, name in (("video/mp4", "clip.mp4"), ("audio/mpeg", "song.mp3")):
            with self.subTest(mime=mime):
                path = self.put(name, b"\x00\x00\x00\x18ftyp")
                info = self.look(path, mime=mime, ffmpeg=png)
                self.assertEqual(info["kind"], "image")
                self.assertEqual(info["image"], "data:image/png;base64," + base64.b64encode(png).decode())
                ffmpeg = self.call("ffmpeg")
                self.assertIn("-nostdin", ffmpeg)
                self.assertEqual(ffmpeg[ffmpeg.index("-protocol_whitelist") + 1], "file,pipe")
                self.assertLess(ffmpeg.index("-t"), ffmpeg.index("-i"))
                self.assertEqual(ffmpeg[ffmpeg.index("-i") + 1], str(path))
                self.assertNoPreview(self.look(path, mime=mime))  # ffmpeg missing or failed

    def test_command_is_bounded_and_never_uses_a_shell(self):
        done = subprocess.CompletedProcess(("file",), 0, b"text/plain\n", b"")
        with mock.patch.object(self.preview.subprocess, "run", return_value=done) as run:
            self.assertEqual(self.preview.command("file", "--", "/x; echo $HOME"), b"text/plain\n")
        (argv,), options = run.call_args
        self.assertEqual(tuple(argv), ("file", "--", "/x; echo $HOME"))
        self.assertFalse(options.get("shell"))
        self.assertTrue(options.get("timeout"))
        self.assertEqual(options.get("stdin"), subprocess.DEVNULL)

    def test_command_failures_become_empty_output(self):
        for failure in (FileNotFoundError("file"), PermissionError("file"),
                        subprocess.TimeoutExpired("file", 4), subprocess.CalledProcessError(1, "file")):
            with self.subTest(failure=type(failure).__name__):
                with mock.patch.object(self.preview.subprocess, "run", side_effect=failure):
                    self.assertEqual(self.preview.command("file", "x"), b"")


class EdgeCases(PreviewCase):

    def test_text_in_a_legacy_encoding_is_still_previewed(self):
        """Show Latin-1 prose even when more than one percent of bytes are non-ASCII."""
        for name, data in (("menu.txt", "Crème brûlée à la carte, déjà vu\n".encode("latin-1")),
                           ("short.txt", b"caf\xe9\n")):
            with self.subTest(name=name):
                info = self.look(self.put(name, data))
                self.assertEqual(info["kind"], "text", info["summary"])
                self.assertEqual(info["text"], data.decode("latin-1"))

    def test_hidden_entries_do_not_use_up_the_folder_scan(self):
        folder = self.files / "mostly hidden"
        folder.mkdir()
        hidden = [f".h{index:04}" for index in range(2050)]
        for name in hidden + ["a.txt", "b.txt", "c.txt"] + [name + "x" for name in hidden]:
            self.put(name, b"", parent=folder)
        info = self.look(folder)
        self.assertEqual([entry["name"] for entry in info["files"]], ["a.txt", "b.txt", "c.txt"])
        self.assertRegex(info["summary"], r"\b3 visible items$")


class PreviewCli(Fixture):
    """The real entry point in isolated mode, with an empty PATH so no helper tool exists."""

    def cli(self, *args):
        empty = self.base / "no-tools"
        empty.mkdir(exist_ok=True)
        return subprocess.run([sys.executable, "-I", str(PREVIEW), *map(str, args)], cwd=self.files,
                              env={"PATH": str(empty), "HOME": str(self.home), "LC_ALL": "C.UTF-8"},
                              stdin=subprocess.DEVNULL, capture_output=True, timeout=30)

    def info(self, *args):
        done = self.cli(*args)
        self.assertEqual((done.returncode, done.stderr), (0, b""))
        return json.loads(done.stdout)

    def test_text_without_any_helper_tool(self):
        info = self.info(self.put("notes.txt"), 1)
        self.assertEqual((info["kind"], info["text"]), ("text", "body\n"))

    def test_special_names(self):
        for name in SPECIAL:
            with self.subTest(name=name):
                path = self.put(name)
                self.assertEqual(self.info(path, 1)["path"], str(path))

    def test_folder_and_missing_path(self):
        self.put("notes.txt")
        self.assertEqual([entry["name"] for entry in self.info(self.files, 1)["files"]], ["notes.txt"])
        self.assertEqual(self.info(self.files / "absent", 1)["kind"], "info")

    def test_fifo_is_refused_without_blocking(self):
        fifo = self.files / "pipe"
        os.mkfifo(fifo)
        info = self.info(fifo, 1)  # A regression that opens the pipe hits the 30 s timeout.
        self.assertEqual(info["kind"], "info")
        self.assertNotIn("text", info)


class Desktop:
    """Fake qs, hyprctl and tahoe-shell. Nothing here reaches a real session."""

    def __init__(self, close=None, preview=None, active=None, selected=None, start=None):
        self.answers = {"close": close, "preview": preview, "active": active, "selected": selected}
        self.start = start
        self.calls, self.options = [], []
        self.started, self.environ = None, {}

    def run(self, args, **options):
        args = tuple(args)
        self.calls.append(args)
        self.options.append(options)
        key = {"hyprctl": "active", "tahoe-shell": "selected"}.get(args[0])
        if args[0] == "qs":
            key = "close" if args[-1] == "close" else "preview"
        answer = self.answers.get(key)
        if isinstance(answer, BaseException):
            raise answer
        if answer is None:
            return subprocess.CompletedProcess(args, 1, "", "unavailable\n")
        return subprocess.CompletedProcess(args, 0, answer + "\n", "")

    def execute(self, file, argv, *env):
        self.started = (file, list(argv))
        self.environ = dict(os.environ)
        if self.start:
            raise self.start

    def tools(self):
        return [args[0] for args in self.calls]

    def previewed(self):
        return [args[-1] for args in self.calls if args[0] == "qs" and args[-2:-1] == ("preview",)]


class LauncherCase(Fixture):
    def setUp(self):
        super().setUp()
        with mock.patch.dict(os.environ, {"HOME": str(self.home), "TAHOE_SHELL_DIR": "", "XDG_DATA_HOME": ""}):
            self.launcher = load("tahoe_quicklook_under_test", LAUNCHER)
        self.entry = str(self.home / ".local/share/tahoe/shell/quicklook.qml")

    def launch(self, *argv, **answers):
        self.desk = desk = Desktop(**answers)
        self.stdout = io.StringIO()
        with contextlib.ExitStack() as stack:
            stack.enter_context(mock.patch.dict(os.environ, {"HOME": str(self.home)}))
            stack.enter_context(mock.patch.object(sys, "argv", ["tahoe-quicklook", *map(str, argv)]))
            stack.enter_context(mock.patch.object(subprocess, "run", side_effect=desk.run))
            stack.enter_context(mock.patch.object(subprocess, "Popen", side_effect=AssertionError("unexpected spawn")))
            for name in ("execv", "execve", "execvp", "execvpe"):
                stack.enter_context(mock.patch.object(os, name, side_effect=desk.execute))
            stack.enter_context(contextlib.redirect_stdout(self.stdout))
            try:
                self.launcher.main()
            finally:
                self.assertFalse(CLIPBOARD.intersection(desk.tools()), "Quick Look must never read the clipboard")
                for args, options in zip(desk.calls, desk.options):
                    self.assertFalse(options.get("shell"), args)
                    self.assertTrue(options.get("timeout"), args)
        return desk

    def assertStarted(self, desk, path):
        file, argv = desk.started
        self.assertEqual((file, argv[0]), ("qs", "qs"))
        self.assertIn("-n", argv)  # Never a second instance.
        self.assertEqual(argv[argv.index("-p") + 1], self.entry)
        self.assertEqual(desk.environ.get("TAHOE_PREVIEW_PATH"), str(path))


class Launcher(LauncherCase):
    def test_help_touches_nothing(self):
        for flag in ("-h", "--help"):
            with self.subTest(flag=flag):
                desk = self.launch(flag)
                self.assertIn("tahoe-quicklook", self.stdout.getvalue())
                self.assertEqual((desk.calls, desk.started), ([], None))

    def test_explicit_path_reuses_a_running_instance(self):
        target = self.put("notes.txt")
        desk = self.launch("--", target, preview="ok")
        self.assertEqual(desk.calls, [("qs", "-p", self.entry, "ipc", "call", "quicklook", "preview", str(target))])
        self.assertIsNone(desk.started)

    def test_explicit_path_starts_an_instance_when_none_answers(self):
        target = self.put("notes.txt")
        before = os.environ.get("TAHOE_PREVIEW_PATH")
        for answer in (None, "busy", subprocess.TimeoutExpired("qs", 1.2), FileNotFoundError("qs")):
            with self.subTest(answer=answer):
                desk = self.launch(target, preview=answer)
                self.assertStarted(desk, target)
                # An explicit path never toggles an open preview shut or asks the desktop.
                self.assertEqual(desk.tools(), ["qs"])
                self.assertEqual(desk.previewed(), [str(target)])
        self.assertEqual(os.environ.get("TAHOE_PREVIEW_PATH"), before)  # The harness leaks nothing.

    def test_special_names_arrive_verbatim_as_one_argument(self):
        for name in SPECIAL:
            with self.subTest(name=name):
                target = self.put(name)
                desk = self.launch("--", target)
                self.assertEqual(desk.previewed(), [str(target)])
                self.assertStarted(desk, target)

    def test_relative_and_dash_names_become_absolute_paths(self):
        self.chdir(self.files)
        for argv in (("--", "-rf"), ("--", "--help"), ("--", "-h"), ("-rf",), ("two words.txt",)):
            with self.subTest(argv=argv):
                desk = self.launch(*argv)
                self.assertEqual(desk.previewed(), [str(self.files / argv[-1])])
                self.assertStarted(desk, self.files / argv[-1])

    def test_more_than_one_path_is_refused_before_any_tool_runs(self):
        with self.assertRaises(SystemExit) as stop:
            self.launch("--", "a", "b")
        self.assertTrue(stop.exception.code)
        self.assertEqual((self.desk.calls, self.desk.started), ([], None))

    def test_bare_invocation_closes_an_open_preview(self):
        for argv in ((), ("--",)):
            with self.subTest(argv=argv):
                desk = self.launch(*argv, close="ok", active="{}", selected=str(self.files))
                self.assertEqual(desk.calls, [("qs", "-p", self.entry, "ipc", "call", "quicklook", "close")])
                self.assertIsNone(desk.started)

    def test_desktop_selection_is_used_only_when_no_window_has_focus(self):
        target = self.put("two words.txt")
        desk = self.launch(active="{}", selected=str(target))
        self.assertEqual(desk.tools(), ["qs", "hyprctl", "tahoe-shell", "qs"])
        self.assertEqual(desk.previewed(), [str(target)])
        self.assertStarted(desk, target)
        desk = self.launch(active='{"class": "kitty", "address": "0x1"}', selected=str(target))
        self.assertNotIn("tahoe-shell", desk.tools())
        self.assertNotIn(str(target), desk.previewed())

    def test_unusable_selections_are_never_forwarded(self):
        first, second = self.put("a.txt"), self.put("b.txt")
        for selected in ("", "a.txt", "~/a.txt", f"file://{first}", f"{first}\n{second}", "https://example.invalid/x"):
            with self.subTest(selected=selected):
                desk = self.launch(active="{}", selected=selected)
                shown = set(desk.previewed())
                if desk.started:
                    shown.add(desk.environ.get("TAHOE_PREVIEW_PATH"))
                self.assertLessEqual(shown, {str(self.home)})

    def test_a_broken_compositor_query_is_not_fatal(self):
        target = self.put("a.txt")
        for active in (None, "", "[]", "true", "null", "not json", FileNotFoundError("hyprctl"), subprocess.TimeoutExpired("hyprctl", 1.2)):
            with self.subTest(active=active):
                desk = self.launch(active=active, selected=str(target))
                self.assertNotIn("tahoe-shell", desk.tools())
                self.assertNotIn(str(target), desk.previewed())


if __name__ == "__main__":
    unittest.main()
