#!/usr/bin/env python3
"""Interactive terminal setup for the portable Tahoe desktop.

Launched by ./install.sh for interactive TTY sessions.  This module only asks
questions and shows results: every check, preview, write, package install and
restore is done by snapshot.py, which is always started as

    [sys.executable, "-B", <this directory>/snapshot.py, "install", ...]

Nothing is written, and no setting is touched, before the user picks
"Apply now" on the screen that follows a check and a dry run of their choices.

Layout of this file: text helpers, backend contract, backups, terminal,
screens (TUI), flow (the wizard), entry point.  Python standard library only.
"""
from __future__ import annotations

import codecs
import json
import locale
import os
import re
import select
import shlex
import shutil
import signal
import subprocess
import sys
import unicodedata
from dataclasses import dataclass, field
from typing import Optional

try:
    import termios
except ImportError:  # no POSIX terminal control: line-by-line mode is used
    termios = None

APP = "Tahoe Desktop Setup"
EXIT_OK = 0
EXIT_ERROR = 1
EXIT_CANCELLED = 130
THEMES = ("tahoe", "tahoe-light")
THEME_NAMES = {"tahoe": "Tahoe Dark", "tahoe-light": "Tahoe Light"}
MEDIA = (".jpg", ".jpeg", ".png", ".webp", ".mp4", ".webm")  # wallpapers snapshot.py accepts
SNAPSHOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "snapshot.py")
BACKUP_DIR = ".macos-backup"
BACKUP_FORMAT = "tahoe-installer-v1"
# Home-relative paths snapshot.py looks at; the flow only tests whether they exist.
INPUT_LUA = ".config/hypr/input.lua"
MONITORS_LUA = ".config/hypr/monitors.lua"
BACKGROUND = ".local/state/omarchy/current/background"
TYPED = "<typed>"  # menu value of "let me type it"; never sent to the backend
USAGE = "usage: tui.py [--plain]\n  --plain  numbered prompts, no full-screen drawing"


class Back(Exception):
    """The user asked to go back one screen."""


class Cancelled(Exception):
    """The user asked to quit (q or Ctrl+C)."""


class Alert(str):
    """A body line that needs the user's attention (still an ordinary str)."""


# ---------------------------------------------------------------- text helpers

_CSI = re.compile(r"\x1b\[[0-9;?]*[ -/]*[@-~]")


def clean(text):
    """Make untrusted text safe to draw: no escape codes or control bytes."""
    text = _CSI.sub("", unicodedata.normalize("NFC", str(text))).expandtabs(4)
    return "".join(ch for ch in text if ch == "\n" or ch.isprintable())


def char_width(ch):
    if unicodedata.combining(ch) or unicodedata.category(ch) in ("Mn", "Me", "Cf"):
        return 0
    return 2 if unicodedata.east_asian_width(ch) in ("W", "F") else 1


def width(text):
    """Number of terminal columns the text occupies."""
    return sum(char_width(ch) for ch in text)


def _take(text, cols):
    """Longest prefix of text that fits in cols columns."""
    used = 0
    for i, ch in enumerate(text):
        used += char_width(ch)
        if used > cols:
            return text[:i]
    return text


def clip(text, cols, ellipsis="…"):
    """Shorten text to cols columns, marking the cut."""
    if width(text) <= cols:
        return text
    if cols <= width(ellipsis):
        return _take(ellipsis, max(cols, 0))
    return _take(text, cols - width(ellipsis)) + ellipsis


def wrap(text, cols):
    """Wrap one line to cols columns; indentation is kept, long words split."""
    cols = max(cols, 1)
    if width(text) <= cols:
        return [text]  # fits: keep its spacing, so aligned columns stay aligned
    indent = text[: len(text) - len(text.lstrip(" "))]
    if len(indent) * 2 >= cols:
        indent = ""
    lines, current = [], indent
    for word in text.split():
        gap = " " if current != indent else ""
        if width(current) + len(gap) + width(word) <= cols:
            current += gap + word
            continue
        if current != indent:
            lines.append(current)
            current = indent
        while width(current) + width(word) > cols:
            head = _take(word, cols - width(current)) or word[:1]
            lines.append(current + head)
            word, current = word[len(head):], indent
        current += word
    if current != indent or not lines:
        lines.append(current)
    return lines


# ------------------------------------------------------------ backend contract


@dataclass
class Choices:
    mode: str = "install"           # "install" | "restore" | "restore-session"
    files_only: bool = False        # True  -> --files-only
    theme: Optional[str] = "tahoe"  # None keeps the current theme (--no-theme)
    wallpaper: str = "default"      # "default" | "keep" | bundled NAME | ABSOLUTE_PATH
    keyboard: Optional[str] = None  # XKB layouts for a new input.lua; "" default, None not asked
    scale: str = "auto"             # fallback scale for a new monitors.lua
    backup: Optional[str] = None    # absolute backup folder, restore modes only


@dataclass
class Preflight:
    ready: bool = False
    errors: list = field(default_factory=list)
    warnings: list = field(default_factory=list)
    missing_packages: list = field(default_factory=list)
    wallpaper_names: dict = field(default_factory=dict)  # theme -> [bundled filename]
    session: bool = False
    monitors: list = field(default_factory=list)
    keyboard: str = ""
    home: str = ""
    omarchy_version: str = ""
    current_theme: str = ""


_LAYOUT = re.compile(r"[a-zA-Z0-9][a-zA-Z0-9_-]*(?:,[a-zA-Z0-9_-]+)*")  # never looks like a flag


def keyboard_layout(text):
    """XKB layout codes as snapshot.py accepts them, or ValueError."""
    text = str(text).strip()
    if not _LAYOUT.fullmatch(text):
        raise ValueError("Use XKB layout codes separated by commas, for example us,de.")
    return text


def scale_value(text):
    """A monitor scale as snapshot.py accepts it (0.25 to 8), or ValueError."""
    try:
        value = float(str(text).strip())
    except ValueError:
        value = 0.0
    if not 0.25 <= value <= 8:
        raise ValueError("Enter a scale from 0.25 to 8, for example 1.5.")
    return f"{value:g}"


def _safe_wallpaper(value):
    if not isinstance(value, str) or not value or value.startswith("-"):
        return False
    if any(ch in value for ch in "\0\n\r"):
        return False
    return "/" not in value or os.path.isabs(value)


def build_argv(choices, *, check=False, dry_run=False, script=None):
    """The exact backend command for these choices.  Raises ValueError if unsafe.

    Always a list (never a shell string).  Only flags that differ from the
    backend's defaults are passed, and only where they have an effect: no
    wallpaper when the theme is kept or with --files-only.  --no-packages is
    never passed: the backend accepts it only when it changes nothing.  A
    restore takes nothing but its backup folder.
    """
    script = SNAPSHOT if script is None else script
    if not isinstance(script, str) or not os.path.isabs(script):
        raise ValueError("the backend script path must be absolute")
    if check and dry_run:
        raise ValueError("--check and --dry-run cannot be combined")
    c = choices
    argv = [sys.executable, "-B", script, "install"]
    argv += ["--check", "--json"] if check else ["--dry-run"] if dry_run else []
    if c.mode in ("restore", "restore-session"):
        if not isinstance(c.backup, str) or not os.path.isabs(c.backup) or "\0" in c.backup:
            raise ValueError("a restore needs the absolute path of a backup folder")
        return argv + ["--" + c.mode, c.backup]
    if c.mode != "install":
        raise ValueError(f"unknown mode: {c.mode!r}")
    if c.theme is None:
        argv.append("--no-theme")
    elif c.theme not in THEMES:
        raise ValueError(f"unknown theme: {c.theme!r}")
    elif c.theme != THEMES[0]:
        argv += ["--theme", c.theme]
    if c.theme is not None and not c.files_only and c.wallpaper != "default":
        if not _safe_wallpaper(c.wallpaper):
            raise ValueError(f"unsafe wallpaper value: {c.wallpaper!r}")
        argv += ["--wallpaper", c.wallpaper]
    if c.keyboard:
        argv += ["--keyboard", keyboard_layout(c.keyboard)]
    if c.scale != "auto":
        argv += ["--scale", scale_value(c.scale)]
    if c.files_only:
        argv.append("--files-only")
    return argv


def parse_preflight(text, returncode=0, detail=""):
    """Turn `install --check --json` output into a Preflight.  Never raises.

    ready:false is a normal answer (for example no Hyprland session); the
    errors say why, and the caller decides what is still possible.
    """
    result = Preflight()
    try:
        data = json.loads(text)
    except (TypeError, ValueError):
        data = None
    if not isinstance(data, dict):
        result.errors = ["The check did not return a readable result."]
        if returncode:
            result.errors.append(f"It exited with status {returncode}.")
        result.errors += [line for line in clean(detail).splitlines() if line.strip()][-6:]
        return result

    def strings(key):
        value = data.get(key)
        return [str(item) for item in value] if isinstance(value, list) else []

    def scalar(key):
        value = data.get(key)
        return str(value) if isinstance(value, (str, int, float)) and not isinstance(value, bool) else ""

    result.errors = strings("errors")
    result.warnings = strings("warnings")
    result.missing_packages = strings("missing_packages")
    names = data.get("wallpaper_names")
    if isinstance(names, dict):
        result.wallpaper_names = {str(theme): [str(name) for name in found]
                                  for theme, found in names.items() if isinstance(found, list)}
    result.monitors = data["monitors"] if isinstance(data.get("monitors"), list) else []
    result.session = data.get("session") is True
    result.keyboard, result.home = scalar("keyboard"), scalar("home")
    result.omarchy_version, result.current_theme = scalar("omarchy_version"), scalar("current_theme")
    if returncode and not result.errors:
        result.errors.append(f"The check exited with status {returncode}.")
    if data.get("ready") is not True and not result.errors:
        result.errors.append("The check reported that this is not ready, without saying why.")
    result.ready = not result.errors
    return result


class Backend:
    """Runs snapshot.py.  Tests subclass this and override capture() and run()."""

    def __init__(self, script=None, env=None):
        self.script = SNAPSHOT if script is None else script
        self.env = env  # None: inherit the environment (HOME included)

    def argv(self, choices, *, check=False, dry_run=False):
        return build_argv(choices, check=check, dry_run=dry_run, script=self.script)

    def check(self, choices=None):
        """Preflight for these choices (install or restore); default install if None."""
        try:
            code, out, err = self.capture(self.argv(choices or Choices(), check=True))
        except (OSError, ValueError) as exc:
            return Preflight(errors=[f"Could not run the check: {exc}"])
        return parse_preflight(out, code, err)

    def preview(self, choices):
        """Dry run: (exit code, everything it printed).  Writes nothing."""
        try:
            code, out, _ = self.capture(self.argv(choices, dry_run=True), merge=True)
        except OSError as exc:
            return EXIT_ERROR, f"Could not run the preview: {exc}"
        return code, out

    def apply(self, choices):
        return self.run(self.argv(choices))

    def capture(self, argv, merge=False):
        """Run quietly with no stdin; return (exit code, stdout, stderr)."""
        done = subprocess.run(
            argv, env=self.env, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT if merge else subprocess.PIPE)
        text = [(part or b"").decode("utf-8", "replace") for part in (done.stdout, done.stderr)]
        return _exit_code(done.returncode), text[0], text[1]

    def run(self, argv):
        """Run with the terminal inherited so package and password prompts work."""
        sys.stdout.flush()
        child = subprocess.Popen(argv, env=self.env)
        while True:
            try:
                return _exit_code(child.wait())
            except KeyboardInterrupt:
                continue  # Ctrl+C reached the child too; let it stop cleanly


def _exit_code(code):
    return 128 - code if code < 0 else code  # killed by signal N -> 128 + N


# snapshot.py prints one rsync "%i %n" line per change: eleven flag characters,
# a space, the name.  A new item has nine plus signs.
_ITEM = re.compile(r"^[<>ch.*]([fdLDS])(.{9}) .+$")


@dataclass
class Plan:
    """What a dry run said it would do."""
    warnings: list = field(default_factory=list)  # its "Notice:" lines
    effects: list = field(default_factory=list)   # its other statements, verbatim
    total: int = 0      # changes; the real run reports this same number
    new: int = 0        # of those, items that do not exist yet
    replaced: int = 0   # of those, existing files and links (backed up first)

    def counts(self):
        if not self.total:
            return "Files already match; nothing would be copied."
        return (f"{_n(self.total, 'file and directory change')}: {self.new} new, "
                f"{self.replaced} existing replaced.")


def _n(count, noun):
    return f"{count} {noun}" + ("" if count == 1 else "s")


def read_preview(text):
    """Sort dry-run output into warnings, stated effects and change counts."""
    plan = Plan()
    for line in str(text).splitlines():
        line = line.rstrip()
        item = _ITEM.match(line)
        if item:
            plan.total += 1
            if item.group(2) == "+" * 9:
                plan.new += 1
            elif item.group(1) != "d":
                plan.replaced += 1
        elif line.startswith("Notice: "):
            plan.warnings.append(line[8:])
        elif line.strip() and line != "Files already match.":
            plan.effects.append(line)
    return plan


# --------------------------------------------------------------------- backups


@dataclass
class Backup:
    path: str
    name: str
    detail: str = ""
    session: bool = False  # session settings were saved, so --restore-session can work


def _read_backup(path, home):
    """A Backup if path has the structure snapshot.py writes and restores, else None."""
    manifest, files = os.path.join(path, "manifest.json"), os.path.join(path, "files")
    if any(os.path.islink(item) for item in (path, manifest, files)):
        return None
    if not (os.path.isfile(manifest) and os.path.isdir(files)):
        return None
    try:
        with open(manifest, encoding="utf-8") as handle:
            data = json.load(handle)
    except (OSError, ValueError, RecursionError):
        return None
    if not (isinstance(data, dict) and data.get("format") == BACKUP_FORMAT
            and data.get("home") == home and isinstance(data.get("files"), dict)
            and isinstance(data.get("added"), list)):
        return None
    name = os.path.basename(path)
    session = isinstance(data.get("session"), dict) and bool(data["session"])
    parts = []
    stamp = re.match(r"(\d{4})(\d\d)(\d\d)-(\d\d)(\d\d)\d\d-", name)
    if stamp:
        parts.append("{}-{}-{} {}:{}".format(*stamp.groups()))
    saved = sum(isinstance(entry, dict) for entry in data["files"].values())
    parts.append(_n(saved, "file") + " saved")
    parts.append("with session settings" if session else "no session settings")
    return Backup(path, name, ", ".join(parts), session)


def find_backups(home):
    """(installer backups in ~/.macos-backup newest first, other folders skipped).

    Read-only.  snapshot.py restores only its own completed backups for this
    home, kept directly in that folder, so anything else is left out.
    """
    home = os.path.realpath(home)
    parent = os.path.join(home, BACKUP_DIR)
    try:
        names = [] if os.path.islink(parent) else sorted(os.listdir(parent), reverse=True)
    except OSError:
        return [], 0
    found, skipped = [], 0
    for name in names:
        path = os.path.join(parent, name)
        backup = _read_backup(path, home)
        if backup:
            found.append(backup)
        elif os.path.isdir(path):
            skipped += 1
    return found, skipped


def _is_media(path):
    return os.path.isfile(path) and os.path.realpath(path).lower().endswith(MEDIA)


def wallpaper_file(text, home=None):
    """An absolute path to an existing image or video the user typed, or ValueError."""
    text = (text or "").strip()
    if len(text) >= 2 and text[0] == text[-1] and text[0] in "'\"":
        text = text[1:-1]
    if home and (text == "~" or text.startswith("~/")):
        text = home.rstrip("/") + text[1:]
    if not os.path.isabs(text) or any(ch in text for ch in "\0\n\r"):
        raise ValueError("Enter a full path that starts with / or ~/.")
    if not os.path.isfile(text):
        raise ValueError("No file exists at that path.")
    if not text.lower().endswith(MEDIA):
        raise ValueError("Use an image or video file: " + ", ".join(MEDIA))
    return text


# -------------------------------------------------------------------- terminal

_CONTROL = {"\r": "enter", "\n": "enter", "\x7f": "backspace", "\x08": "backspace",
            "\t": "tab", "\x03": "ctrl-c", "\x04": "ctrl-d", "\x15": "ctrl-u"}
_FINAL = {"A": "up", "B": "down", "C": "right", "D": "left", "H": "home", "F": "end",
          "Z": "up"}  # Z is Shift+Tab
_TILDE = {"1": "home", "7": "home", "4": "end", "8": "end", "5": "pgup", "6": "pgdn"}
_ESCAPE = re.compile(r"\x1b(\[[0-9;?]*[ -/]*[@-~]|O[@-~])")
_PARTIAL = re.compile(r"\x1b(\[[0-9;?]*[ -/]*|O)?")


def _isatty(stream):
    try:
        return stream.isatty()
    except (AttributeError, ValueError):
        return False


class Terminal:
    """The real terminal: capabilities, size, key input, full-screen on/off."""

    def __init__(self, stdin=None, stdout=None, env=None, plain=False):
        self.stdin = sys.stdin if stdin is None else stdin
        self.stdout = sys.stdout if stdout is None else stdout
        env = os.environ if env is None else env
        name = env.get("TERM", "")
        tty = _isatty(self.stdin) and _isatty(self.stdout)
        # interactive: full-screen with single-key input.  Otherwise numbered prompts.
        self.interactive = bool(tty and termios and not plain
                                and name not in ("", "dumb", "unknown"))
        self.color = self.interactive and not env.get("NO_COLOR")
        self.rich = "256color" in name or bool(env.get("COLORTERM"))
        encoding = (getattr(self.stdout, "encoding", "") or "").lower().replace("-", "")
        self.unicode = encoding.startswith("utf") and name not in ("linux", "dumb", "")
        self._saved = None
        self._buf = ""
        self._decoder = codecs.getincrementaldecoder("utf-8")("replace")

    def size(self):
        try:
            cols, rows = os.get_terminal_size(self.stdout.fileno())
        except (OSError, ValueError, AttributeError):
            cols, rows = shutil.get_terminal_size((80, 24))
        return cols or 80, rows or 24

    def write(self, text):
        try:
            self.stdout.write(text)
        except UnicodeEncodeError:
            encoding = getattr(self.stdout, "encoding", None) or "ascii"
            self.stdout.write(text.encode(encoding, "replace").decode(encoding))

    def flush(self):
        self.stdout.flush()

    def start(self):
        """Enter full-screen mode (alternate screen, keys delivered one by one)."""
        if not self.interactive or self._saved is not None:
            return
        fd = self.stdin.fileno()
        self._saved = termios.tcgetattr(fd)
        mode = termios.tcgetattr(fd)
        mode[0] &= ~termios.IXON                      # Ctrl+S must not freeze us
        mode[3] &= ~(termios.ICANON | termios.ECHO)   # ISIG stays: Ctrl+C interrupts
        mode[6][termios.VMIN], mode[6][termios.VTIME] = 1, 0
        mode[6][termios.VSUSP] = b"\0"                # no Ctrl+Z inside the full screen
        mode[6][termios.VQUIT] = b"\0"                # nor Ctrl+\, which would skip stop()
        termios.tcsetattr(fd, termios.TCSADRAIN, mode)
        self.write("\x1b[?1049h\x1b[?25l")
        self.flush()

    def stop(self):
        """Leave full-screen mode and give the terminal back exactly as found."""
        if self._saved is None:
            return
        saved, self._saved = self._saved, None
        try:
            self.write("\x1b[0m\x1b[?25h\x1b[?1049l")
            self.flush()
        finally:
            termios.tcsetattr(self.stdin.fileno(), termios.TCSADRAIN, saved)

    def _read_more(self, timeout):
        fd = self.stdin.fileno()
        if not select.select([fd], [], [], timeout)[0]:
            return False
        data = os.read(fd, 1024)
        if not data:
            raise EOFError
        self._buf += self._decoder.decode(data)
        return True

    def read_key(self):
        """Next key as a name ("up", "enter", "esc", ...) or a single character."""
        size = self.size()
        while not self._buf:
            if not self._read_more(0.25) and self.size() != size:
                return "resize"
        if self._buf[0] != "\x1b":
            ch, self._buf = self._buf[0], self._buf[1:]
            return _CONTROL.get(ch, ch if ch.isprintable() else "")
        while True:
            match = _ESCAPE.match(self._buf)
            if match:
                self._buf = self._buf[match.end():]
                seq = match.group(1)
                if seq.endswith("~"):
                    return _TILDE.get(seq[1:].split(";")[0].rstrip("~"), "")
                return _FINAL.get(seq[-1], "")
            if not (_PARTIAL.fullmatch(self._buf) and self._read_more(0.05)):
                self._buf = self._buf[1:]
                return "esc"

    def read_line(self, prompt=""):
        self.write(prompt)
        self.flush()
        line = self.stdin.readline()
        if not line:
            raise EOFError
        return line.rstrip("\r\n")


# --------------------------------------------------------------------- screens

HELP = [
    "This guide sets up the Tahoe desktop on an Omarchy machine, or undoes a setup.",
    "",
    "Keys",
    "  Up / Down (or k / j)   move between choices",
    "  Enter                  choose the highlighted item",
    "  Esc or Left (or b)     go back one screen",
    "  v                      read all of a screen's text when it does not fit",
    "  ?                      show this help",
    "  q or Ctrl+C            quit; before Apply this changes nothing",
    "",
    "What happens",
    "  1. The machine is checked. If a setup of the running session is blocked, you are told why. Files only and Restore can still be used.",
    "  2. You answer only the questions that apply: this session or files only, theme, wallpaper and, when their files do not exist yet, keyboard layout and monitor scale. Missing packages are listed before Apply and installed by a session setup.",
    "  3. Your choices are checked, then a dry run shows what would change. Nothing is written.",
    "  4. Only Apply now runs the installer. Its output is shown as it happens, and it may ask for your password to install packages.",
    "",
    "Backups and recovery",
    "  Before a file is replaced, your version is saved to a new folder in ~/.macos-backup. This tool never deletes a backup.",
    "  Restore from a backup lists the installer's backups for this home. Restoring files leaves the running session alone and needs neither Omarchy nor Hyprland. Restoring files and session also puts back the saved theme, wallpaper, font, layout and bar, and needs a running session.",
    "",
    "Existing monitor, keyboard and key binding files are kept.",
]

_UNICODE = {"mark": "›", "ell": "…", "sep": " · ", "move": "↑↓"}
_ASCII = {"mark": ">", "ell": "...", "sep": "  ", "move": "Up/Down"}


class TUI:
    """Screens drawn on a terminal object.  The flow only uses the public methods."""

    def __init__(self, term):
        self.term = term
        self.g = _UNICODE if getattr(term, "unicode", False) else _ASCII
        accent = "38;5;75" if getattr(term, "rich", False) else "36"
        self._sgr = {"accent": accent, "sel": "1;" + accent, "bold": "1", "dim": "2", "warn": "33"}
        self._hold = False  # command output is on screen; pause before covering it

    # -- public protocol ---------------------------------------------------

    def menu(self, screen, title, items, body=(), default=0):
        """Let the user pick one of items [(value, label, hint)]; return its value."""
        items = [(tuple(item) + ("", ""))[:3] for item in items]
        body = self._prepare(body)
        index = min(max(default, 0), len(items) - 1)
        if not self.term.interactive:
            return self._plain_menu(title, items, body, index)
        self._enter()
        count = len(items)

        def rows(top, shown, inner):
            out = []
            for i in range(top, top + shown):
                mark = self.g["mark"] if i == index else " "
                label, hint = clean(items[i][1]), clean(items[i][2])
                if inner < 8:
                    out.append(self._clip(f"{mark} {label}", inner))
                    continue
                label = self._clip(label, inner - 2)
                room = inner - 4 - width(label)
                hint = "  " + self._clip(hint, room) if hint and room >= 8 else ""
                kind = "sel" if i == index else None
                out.append(self._style(f"{mark} {label}", kind) + self._style(hint, "dim"))
            return out

        def footers(hidden):
            g, more = self.g, (self.g["sep"] + "v read all" if hidden else "")
            return [f"{g['move']} move{g['sep']}Enter select{g['sep']}Esc back{more}{g['sep']}? help{g['sep']}q quit",
                    f"Enter select{g['sep']}Esc back{more}{g['sep']}? help{g['sep']}q quit",
                    "Enter, Esc, v, ?, q" if hidden else "Enter, Esc, ?, q"]

        while True:
            self._draw(title, body, rows, count, index, footers)
            key = self._key()
            if key in ("up", "k"):
                index = (index - 1) % count
            elif key in ("down", "j", "tab"):
                index = (index + 1) % count
            elif key in ("home", "pgup"):
                index = 0
            elif key in ("end", "pgdn"):
                index = count - 1
            elif key == "enter":
                return items[index][0]
            elif key in ("esc", "left", "b"):
                raise Back()
            elif key in ("q", "Q"):
                raise Cancelled()
            elif key == "?":
                self.pager("help", "Help", HELP)
            elif key == "v" and body:
                self.pager(screen, title, body)

    def ask(self, screen, title, body=(), initial=""):
        """Ask for one line of text, starting from initial.  An empty answer means go back."""
        body = self._prepare(body)
        if not self.term.interactive:
            self._plain_block(title, body)
            answer = self._plain_line("Type it and press Enter (b back, q quit): ").strip()
            if answer.lower() in ("", "b"):
                raise Back()
            if answer.lower() == "q":
                raise Cancelled()
            return answer
        self._enter()
        text = clean(initial).replace("\n", "")

        def rows(top, shown, inner):
            room = max(inner - 3, 1)
            return ["> " + _take(text[::-1], room)[::-1] + "_"]

        def footers(hidden):
            sep = self.g["sep"]
            return [f"Enter accept{sep}Backspace erase{sep}Esc back{sep}Ctrl+C quit",
                    f"Enter accept{sep}Esc back", "Enter, Esc"]

        while True:
            self._draw(title, body, rows, 1, 0, footers)
            key = self._key()
            if key == "enter":
                if not text.strip():
                    raise Back()
                return text.strip()
            if key == "esc":
                raise Back()
            if key == "backspace":
                text = text[:-1]
            elif key == "ctrl-u":
                text = ""
            elif len(key) == 1 and key.isprintable():
                text += key

    def pager(self, screen, title, lines):
        """Show long text with scrolling; returns when the user closes it."""
        lines = self._prepare(lines)
        if not self.term.interactive:
            self._plain_block(title, lines)
            return
        self._enter()
        top, wrapped, wrapped_for = 0, [], None
        while True:
            cols, rows = self._size()
            height = max(rows - 1, 1)
            pad = "  " if cols >= 50 else ""
            inner = max(cols - 1 - len(pad), 1)
            if wrapped_for != inner:
                wrapped, wrapped_for = self._wrap_body(lines, inner), inner
            chrome = height >= 3
            page = height - 2 if chrome else height
            top = max(0, min(top, len(wrapped) - page))
            view = [self._style(text, kind) for text, kind in wrapped[top:top + page]]
            if chrome:
                sep, last = self.g["sep"], min(top + page, len(wrapped))
                place = f"{top + 1}-{last} of {len(wrapped)}"
                foot = self._fit([f"{place}{sep}{self.g['move']} PgUp PgDn scroll{sep}Esc close",
                                  f"{place}{sep}Esc close", place], inner)
                view = ([self._style(self._clip(clean(title), inner), "bold")] + view
                        + [""] * (page - len(view)) + [self._style(foot, "dim")])
            self._frame([pad + line for line in view])
            key = self._key()
            if key in ("esc", "enter", "left", "q", "b"):
                return
            step = {"up": -1, "k": -1, "down": 1, "j": 1, "pgup": -page, "pgdn": page,
                    " ": page, "home": -len(wrapped), "g": -len(wrapped),
                    "end": len(wrapped), "G": len(wrapped)}.get(key, 0)
            top += step

    def status(self, text):
        """Say what is happening while a check or preview runs."""
        if not self.term.interactive:
            self._write(clean(text) + "\n")
            return
        self._enter()
        cols, _ = self._size()
        pad = "  " if cols >= 50 else ""
        inner = max(cols - 1 - len(pad), 1)
        self._frame([pad + self._style(self._clip(APP, inner), "accent"), ""]
                    + [pad + line for line in wrap(clean(text), inner)])

    def say(self, text=""):
        """Print a plain line on the normal screen, outside the full-screen view."""
        self.suspend()
        self._write(clean(text) + "\n")

    def suspend(self):
        """Hand the terminal back so a command can use it directly.

        The next screen re-enters full-screen mode itself, after a pause.
        """
        if self.term.interactive:
            self.term.stop()
            self._hold = True

    def close(self):
        self.term.stop()
        self.term.flush()

    # -- drawing -----------------------------------------------------------

    def _enter(self):
        if self._hold:
            self._hold = False
            try:  # the command's output is still visible: do not cover it yet
                self.term.read_line("\nPress Enter to continue. ")
            except EOFError:
                pass
            except KeyboardInterrupt:
                raise Cancelled() from None
        self.term.start()

    def _size(self):
        cols, rows = self.term.size()
        return max(int(cols), 1), max(int(rows), 1)

    def _key(self):
        try:
            key = self.term.read_key()
        except (KeyboardInterrupt, EOFError):
            raise Cancelled() from None
        if key in ("ctrl-c", "ctrl-d"):
            raise Cancelled()
        return key

    def _style(self, text, kind):
        if not kind or not text or not self.term.color:
            return text
        return f"\x1b[{self._sgr[kind]}m{text}\x1b[0m"

    def _clip(self, text, cols):
        return clip(text, cols, self.g["ell"])

    def _fit(self, variants, cols):
        """The first (longest) variant that fits, else the last one clipped."""
        for text in variants:
            if width(text) <= cols:
                return text
        return self._clip(variants[-1], cols)

    def _prepare(self, body):
        """Body lines made safe to draw; Alert lines stay Alerts."""
        out = []
        for line in [body] if isinstance(body, str) else body:
            kind = Alert if isinstance(line, Alert) else str
            out += [kind(part) for part in clean(line).split("\n")]
        return out

    def _wrap_body(self, body, inner):
        """[(text, style)] wrapped to inner columns.  Alerts get a '! ' marker."""
        out = []
        for line in body:
            if isinstance(line, Alert):
                parts = wrap(line, inner - 2)
                out += [(("! " if i == 0 else "  ") + part, "warn") for i, part in enumerate(parts)]
            else:
                kind = "dim" if line.startswith("$ ") else None
                out += [(part, kind) for part in wrap(line, inner)]
        return out

    def _draw(self, title, body, rows_fn, count, focus, footers):
        """One frame: app name, title, body text, a block of rows, key hints.

        The block (menu items or the input line) always stays visible.  When the
        body does not fit it is cut with a marker and `v` opens all of it, so
        nothing important is ever scrolled away.
        """
        cols, rows = self._size()
        height = max(rows - 1, 1)  # the last row is left free (no accidental scroll)
        pad = "  " if cols >= 50 else ""
        inner = max(cols - 1 - len(pad), 1)
        roomy = height >= 14
        head = [self._style(self._clip(APP, inner), "accent")] if height >= 6 else []
        head += [""] if roomy else []
        head += [self._style(self._clip(clean(title), inner), "bold")] if height >= 2 else []
        head += [""] if roomy else []
        foot_rows = (2 if roomy else 1) if height >= 4 else 0
        avail = max(height - len(head) - foot_rows, 1)
        wrapped = self._wrap_body(body, inner)
        gap = 1 if wrapped and roomy else 0
        wanted = min(count, 4 if height >= 9 else 1)
        block = max(1, min(count, avail, max(wanted, avail - len(wrapped) - gap)))
        body_rows = max(avail - block - gap, 0)
        hidden = len(wrapped) > body_rows
        if hidden:
            total = len(wrapped)
            wrapped = wrapped[:max(body_rows - 1, 0)]
            if body_rows:
                more = total - len(wrapped)
                note = self._fit([f"{self.g['ell']} {more} more lines, press v to read all",
                                  f"{self.g['ell']} press v for more"], inner)
                wrapped.append((note, "dim"))
        top = max(0, min(focus - block // 2, count - block))
        lines = head + [self._style(text, kind) for text, kind in wrapped]
        lines += [""] * gap + rows_fn(top, block, inner)
        if foot_rows:
            place = f"{focus + 1}/{count}{self.g['sep']}" if count > block else ""
            hints = footers(hidden)
            foot = self._fit([place + text for text in hints] + [hints[-1]], inner)
            lines += [""] * (foot_rows - 1) + [self._style(foot, "dim")]
        self._frame([pad + line if line else "" for line in lines[:height]])

    def _frame(self, lines):
        self.term.write("\x1b[H" + "".join(line + "\x1b[K\r\n" for line in lines) + "\x1b[J")
        self.term.flush()

    # -- plain (numbered prompt) mode -----------------------------------------

    def _write(self, text):
        self.term.write(text)
        self.term.flush()

    def _plain_block(self, title, body):
        cols = min(self._size()[0], 100) - 1
        out = ["", clean(title), ""]
        for line in body:
            mark = "! " if isinstance(line, Alert) else ""
            out += wrap("  " + mark + line, cols)
        self._write("\n".join(out) + "\n")

    def _plain_line(self, prompt):
        try:
            return self.term.read_line(prompt)
        except (EOFError, KeyboardInterrupt):
            raise Cancelled() from None

    def _plain_menu(self, title, items, body, default):
        cols = min(self._size()[0], 100) - 1
        redraw = True
        while True:
            if redraw:
                self._plain_block(title, body)
                listing = [""]
                for number, (_, label, hint) in enumerate(items, 1):
                    text = f"  {number}) {clean(label)}" + (f" - {clean(hint)}" if hint else "")
                    listing += wrap(text, cols)
                self._write("\n".join(listing) + "\n")
            redraw = False
            answer = self._plain_line(
                f"Choose 1-{len(items)} [{default + 1}], b back, ? help, q quit: ").strip().lower()
            if answer == "":
                return items[default][0]
            if answer == "b":
                raise Back()
            if answer == "q":
                raise Cancelled()
            if answer == "?":
                self._plain_block("Help", self._prepare(HELP))
                redraw = True
            elif answer.isascii() and answer.isdigit() and 1 <= int(answer) <= len(items):
                return items[int(answer) - 1][0]
            else:
                self._write("Please type one of the numbers shown.\n")


# ------------------------------------------------------------------------ flow


def _monitor(item):
    """One monitor as the check reported it, for display."""
    if not isinstance(item, dict):
        return str(item)
    text = str(item.get("name") or "monitor")
    if item.get("width") and item.get("height"):
        text += f" {item['width']}x{item['height']}"
    if item.get("scale"):
        text += f" @{item['scale']}"
    return text


def _index(items, value, default=0):
    for i, item in enumerate(items):
        if item[0] == value:
            return i
    return default


def _alerts(lines):
    return [Alert(line) for line in dict.fromkeys(lines)]


class Flow:
    """The conversation: check, choose, check and preview the choices, apply."""

    def __init__(self, backend, ui, home):
        self.backend, self.ui = backend, ui
        self.home = os.path.realpath(home)
        self.backup_dir = os.path.join(self.home, BACKUP_DIR)
        self.preflight = Preflight()
        self.install = None    # Choices for the install wizard, kept between visits
        self.backups = {}      # path -> Backup, for the restore wizard
        self.failed = 0        # exit code of an apply that went wrong

    def start(self):
        self._check_system()
        while True:
            try:
                action = self._home()
            except Back:
                continue  # nowhere to go back to; Quit and q leave
            if action == "retry":
                self._check_system()
            elif action in ("install", "restore"):
                code = self._install() if action == "install" else self._restore()
                if code == 0:
                    return self.failed or EXIT_OK
                if code is not None:
                    self.failed = code
            else:
                raise Cancelled()

    def _check_system(self):
        """The default (session) check.  Its errors inform; they do not lock the menu."""
        self.ui.status("Checking this machine. Nothing is being changed.")
        self.preflight = self.backend.check()
        self.install = None

    def _home(self):
        """The first screen: the main menu, or what to do after a failed apply."""
        install = ("install", "Set up Tahoe", "this session or files only")
        restore = ("restore", "Restore from a backup", "undo an earlier setup")
        if self.failed:
            body = [Alert(f"The installer stopped with exit status {self.failed}."),
                    "Its messages are on the normal screen, visible again when you quit.",
                    f"If it printed a Backup line, that folder in {self.backup_dir} holds what "
                    "it replaced, and Restore from a backup puts it back.",
                    "If it stopped earlier, nothing was replaced and you can set up again."]
            return self.ui.menu("failed", "Setup did not finish", [
                restore, install, ("quit", "Quit", f"exit status {self.failed}")], body)
        pf = self.preflight
        body = ["Sets up the Tahoe desktop for this home, or restores a backup. "
                "Nothing changes until you choose Apply now.", ""]
        facts = [("Home", pf.home or self.home), ("Omarchy", pf.omarchy_version),
                 ("Theme", pf.current_theme),
                 ("Session", "running" if pf.session else "not detected"),
                 ("Monitors", ", ".join(_monitor(item) for item in pf.monitors)),
                 ("Keyboard", pf.keyboard)]
        body += [f"{name:<9} {value}" for name, value in facts if value]
        body += _alerts(pf.warnings)
        items = [install, restore]
        if pf.errors:
            body += ["", "Setting up the running session is blocked right now:"]
            body += _alerts(pf.errors)
            body.append("Files only and Restore may still work. Your choices are checked "
                        "before anything is applied.")
            items.append(("retry", "Check again", "after fixing a problem"))
        return self.ui.menu("main", "Welcome", items + [
            ("quit", "Quit", "nothing is changed")], body)

    def _wizard(self, steps, choices):
        """Ask each step, then confirm.  Returns the apply exit code, or None if left.

        A step returns False when it has nothing to ask, so Back passes over it.
        """
        at, move = 0, 1
        while at >= 0:
            try:
                if at == len(steps):
                    return self._confirm(choices)
                if steps[at](choices) is not False:
                    move = 1
            except Back:
                move = -1
            at += move
        return None

    def _choose(self, screen, title, body, items, current, typed):
        """A menu whose last item asks for typed text instead.

        typed is (label, hint, prompt lines, validate).  validate returns the
        value to keep, or raises ValueError with a message for the user.
        """
        label, hint, prompt, validate = typed
        items = list(items)
        if _index(items, current, None) is None:  # typed on an earlier visit
            items.append((current, f"Keep {current}", "entered earlier"))
        items.append((TYPED, label, hint))
        at = _index(items, current)
        while True:
            value = self.ui.menu(screen, title, items, body, at)
            if value != TYPED:
                return value
            at, error, text = len(items) - 1, None, ""
            while True:
                try:  # after a rejected answer: the reason first, the answer kept for editing
                    text = self.ui.ask(screen + "_typed", label,
                                       ([Alert(error)] if error else []) + list(prompt), text)
                except Back:
                    break
                try:
                    return validate(text)
                except ValueError as exc:
                    error = str(exc)

    def _exists(self, name):
        return os.path.lexists(os.path.join(self.home, name))

    # -- install steps -----------------------------------------------------

    def _install(self):
        if self.install is None:
            self.install = Choices(files_only=not self.preflight.ready)
        return self._wizard([self._scope, self._theme, self._wallpaper, self._keyboard,
                             self._scale], self.install)

    def _scope(self, c):
        body = ["Choose how far setup goes."]
        if self.preflight.errors:
            body.append(Alert("The check found problems with a session setup (listed on the "
                              "first screen). Files only may still work."))
        items = [("session", "This session", "copy files and switch the desktop on now"),
                 ("files", "Files only", "copy files; no package or session commands")]
        value = self.ui.menu("scope", "Apply to", items, body, 1 if c.files_only else 0)
        c.files_only = value == "files"

    def _theme(self, c):
        if c.files_only:  # no theme is switched; the backend only stages dark GTK links or not
            body = ["Files only does not switch the theme; a session setup after login does.",
                    "Choose whether to prepare GTK apps for Tahoe Dark."]
            items = [("tahoe", "Prepare Tahoe Dark", "link GTK 4 apps to the WhiteSur dark style"),
                     ("keep", "Leave GTK alone", "for Tahoe Light or your current theme")]
        else:
            body = ["Choose the look."]
            items = [("tahoe", THEME_NAMES["tahoe"], ""),
                     ("tahoe-light", THEME_NAMES["tahoe-light"], ""),
                     ("keep", "Keep my current theme", "also keeps wallpaper, font and GTK settings")]
        value = self.ui.menu("theme", "Theme", items, body, _index(items, c.theme or "keep"))
        theme = None if value == "keep" else value
        if theme != c.theme and c.wallpaper != "keep" and not os.path.isabs(c.wallpaper):
            c.wallpaper = "default"  # a bundled name belongs to one theme
        c.theme = theme

    def _wallpaper(self, c):
        if c.files_only or c.theme is None:
            return False  # neither sets a wallpaper
        names = [name for name in self.preflight.wallpaper_names.get(c.theme, [])
                 if _safe_wallpaper(name) and "/" not in name
                 and name not in ("default", "keep", TYPED)]
        items = [("default", "Tahoe default", names[0] if names else "")]
        items += [(name, name, "bundled") for name in names[1:]]
        if _is_media(os.path.join(self.home, BACKGROUND)):
            items.append(("keep", "Keep my current wallpaper", ""))
        elif c.wallpaper == "keep":
            c.wallpaper = "default"
        c.wallpaper = self._choose(
            "wallpaper", "Wallpaper", ["Choose the desktop background."], items, c.wallpaper,
            ("Use my own image or video", "type or paste its path",
             ["Type or paste the full path of an image or video file."],
             lambda text: wallpaper_file(text, self.home)))

    def _keyboard(self, c):
        if self._exists(INPUT_LUA):
            c.keyboard = None
            return False  # the existing keyboard file is kept
        items = [("", "Omarchy default", "")]
        try:
            detected = keyboard_layout(self.preflight.keyboard)
            items.insert(0, (detected, f"Use {detected}", "the layout in use now"))
        except ValueError:
            detected = ""
        c.keyboard = self._choose(
            "keyboard", "Keyboard layout",
            [f"There is no ~/{INPUT_LUA} yet, so setup creates it. Choose its layout."],
            items, detected if c.keyboard is None else c.keyboard,
            ("Enter a layout", "XKB codes",
             ["Type XKB layout codes separated by commas, for example us,de."],
             keyboard_layout))

    def _scale(self, c):
        if self._exists(MONITORS_LUA):
            c.scale = "auto"
            return False  # the existing monitor file is kept
        items = [("auto", "Automatic", "Omarchy picks the scale")]
        for monitor in self.preflight.monitors:
            try:
                value = scale_value(monitor.get("scale"))
            except (ValueError, AttributeError):
                continue
            if _index(items, value, None) is None:
                items.append((value, f"Scale {value}", "in use now"))
        c.scale = self._choose(
            "scale", "Monitor scale",
            [f"There is no ~/{MONITORS_LUA} yet, so setup creates it. Choose its scale."],
            items, c.scale,
            ("Enter a scale", "0.25 to 8",
             ["Type a number, for example 1.5."], scale_value))

    # -- restore steps -----------------------------------------------------

    def _restore(self):
        return self._wizard([self._pick_backup, self._restore_mode], Choices(mode="restore"))

    def _pick_backup(self, c):
        found, skipped = find_backups(self.home)
        self.backups = {backup.path: backup for backup in found}
        note = ([f"Not listed: {_n(skipped, 'other folder')} there, not a complete "
                 f"installer backup for this home."] if skipped else [])
        if not found:
            body = [Alert(f"No installer backup was found in {self.backup_dir}."),
                    "A backup is a folder there with files/ and the installer's manifest.json. "
                    "One is made each time setup or a restore replaces files."]
            self.ui.menu("restore_none", "Nothing to restore", [("back", "Go back", "")],
                         body + note)
            raise Back()
        items = [(backup.path, backup.name, backup.detail) for backup in found]
        body = [f"Installer backups in {self.backup_dir}, newest first."] + note
        c.backup = self.ui.menu("restore_pick", "Restore from a backup", items, body,
                                _index(items, c.backup))

    def _restore_mode(self, c):
        backup = self.backups.get(c.backup)
        if backup is None or not backup.session:
            c.mode = "restore"
            return False  # no session settings were saved: files are all there is
        body = ["Backup: " + backup.name]
        if not self.preflight.session:
            body.append(Alert("No running session was detected. Restoring the session needs one; "
                              "restoring files does not."))
        items = [("files", "Restore files only", "the running session is left alone"),
                 ("session", "Restore files and desktop session",
                  "also theme, wallpaper, font, layout, bar; restarts the shell")]
        value = self.ui.menu("restore_mode", "What to restore", items, body,
                             1 if c.mode == "restore-session" else 0)
        c.mode = "restore-session" if value == "session" else "restore"

    # -- check, preview, confirm, apply ------------------------------------

    def _summary(self, c, missing=()):
        if c.mode != "install":
            rows = [("Restore", "files and desktop session" if c.mode == "restore-session"
                     else "files only"), ("Backup", c.backup or "")]
        else:
            session = not c.files_only
            rows = [("Apply to", "this session" if session else "files only"),
                    ("Theme", THEME_NAMES.get(c.theme, "keep current"))]
            if session and c.theme:
                rows.append(("Wallpaper", {"default": "Tahoe default", "keep": "keep current"}
                             .get(c.wallpaper, c.wallpaper)))
            if session and missing:
                rows.append(("Packages", "install " + ", ".join(missing)
                             + " (may ask for your password)"))
            if c.keyboard:
                rows.append(("Keyboard", c.keyboard))
            if c.scale != "auto":
                rows.append(("Scale", c.scale))
        return [f"{name:<10} {value}" for name, value in rows]

    def _command(self, c):
        return "$ " + shlex.join(self.backend.argv(c))

    def _confirm(self, c):
        """Check these choices, dry-run them, then ask.  Returns the apply exit code.

        Raises Back to change an answer.  Apply is offered only after the
        backend accepted the choices and the dry run succeeded.
        """
        quit_item = ("quit", "Quit", "" if self.failed else "nothing is changed")
        back = ("back", "Go back", "change an answer")
        while True:
            self.ui.status("Checking your choices. Nothing is being changed.")
            pf = self.backend.check(c)
            if pf.ready:
                break
            body = self._summary(c, pf.missing_packages) + ["", "These choices cannot be applied:"]
            body += _alerts(pf.errors)
            if pf.warnings:
                body += ["Also noted:"] + _alerts(pf.warnings)
            if c.mode == "install" and not c.files_only:
                body.append("To copy files without session commands, go back and choose Files only.")
            elif c.mode == "restore-session":
                body.append("To put files back without session commands, go back and choose "
                            "Restore files only.")
            value = self.ui.menu("check_failed", "Blocked", [
                ("retry", "Check again", "after fixing the problem"), back, quit_item], body)
            if value == "back":
                raise Back()
            if value == "quit":
                raise Cancelled()
        self.ui.status("Preparing the preview. Nothing is being changed.")
        code, output = self.backend.preview(c)
        lines = output.splitlines() or ["(the preview printed nothing)"]
        view = ("view", "Read the full preview", _n(len(lines), "line"))
        body = self._summary(c, pf.missing_packages) + [""]
        if code:
            screen, title, items = "preview_failed", "The preview failed", [view, back, quit_item]
            body += [Alert(f"The preview stopped with exit status {code}, so nothing can be applied."),
                     "The preview changed nothing. Its last lines:"]
            body += [Alert(line) for line in lines[-8:]]
        else:
            screen, title = "confirm", "Ready to apply"
            items = [view, ("apply", "Apply now", "this is the step that writes"), back, quit_item]
            plan = read_preview(output)
            # Not repeated: the Packages row above, and the machine facts of the first screen.
            packaged = c.mode == "install" and not c.files_only
            body += _alerts(line for line in pf.warnings + plan.warnings
                            if not (packaged and line.startswith("Missing packages: ")))
            body += ["The preview reports:"]
            body += ["  " + line for line in plan.effects
                     if not line.startswith(("Target home ", "Omarchy "))]
            body += ["  " + plan.counts(),
                     f"Anything replaced is first saved to a new folder in {self.backup_dir}.",
                     "Apply now runs:", self._command(c)]
        while True:
            value = self.ui.menu(screen, title, items, body, 0)
            if value == "view":
                self.ui.pager("preview", "Preview", lines)
            elif value == "back":
                raise Back()
            elif value == "quit":
                raise Cancelled()
            elif value == "apply":
                return self._apply(c)

    def _apply(self, c):
        """The only place anything is written.  Returns the backend's exit code."""
        self.ui.suspend()
        self.ui.say(f"{APP}: running the installer. Its output follows.")
        self.ui.say(self._command(c))
        self.ui.say()
        try:
            code = self.backend.apply(c)
        except KeyboardInterrupt:
            code = EXIT_CANCELLED
            self.ui.say("Interrupted while applying. Some changes may already have been made.")
        except OSError as exc:
            code = EXIT_ERROR
            self.ui.say(f"The installer could not be started: {exc}")
        self.ui.say()
        if code:
            self.ui.say(f"The installer stopped with exit status {code}.")
            return code
        if c.mode != "install":
            done = ("Your files and session settings were restored."
                    if c.mode == "restore-session" else "Your files were restored.")
        elif c.files_only:
            done = ("The files are in place. Run setup again inside Hyprland and choose "
                    "This session to switch the desktop on.")
        else:
            done = "The Tahoe desktop is set up."
        self.ui.say("Finished. " + done)
        self.ui.say(f"Backups are kept in {self.backup_dir}. To undo, run ./install.sh again "
                    f"and choose Restore from a backup.")
        return code


def run(backend, ui, env=None):
    """Run the whole conversation and return the process exit code."""
    env = os.environ if env is None else env
    flow = Flow(backend, ui, env.get("HOME") or os.path.expanduser("~"))
    try:
        try:
            return flow.start()
        except (Cancelled, KeyboardInterrupt):
            pass
        if flow.failed:
            ui.say(f"Setup did not finish (exit status {flow.failed}). Backups are kept in "
                   f"{flow.backup_dir}; to undo, run ./install.sh again and choose "
                   f"Restore from a backup.")
            return flow.failed
        ui.say("Cancelled. Nothing was changed.")
        return EXIT_CANCELLED
    finally:
        ui.close()


def _interrupt(signum, frame):
    raise KeyboardInterrupt


def main(argv=None):
    plain = False
    for arg in sys.argv[1:] if argv is None else argv:
        if arg in ("-h", "--help"):
            print(USAGE)
            return EXIT_OK
        if arg != "--plain":
            print(f"tui.py: unknown option {arg}\n{USAGE}", file=sys.stderr)
            return 2
        plain = True
    try:
        locale.setlocale(locale.LC_ALL, "")
    except locale.Error:
        pass
    if not os.path.isfile(SNAPSHOT):
        print(f"tui.py: {SNAPSHOT} is missing; nothing was changed.", file=sys.stderr)
        return EXIT_ERROR
    # Shells can launch the wizard with SIGINT ignored, especially inside
    # a terminal multiplexer. Always honor Ctrl+C and restore the terminal.
    for name in ("SIGINT", "SIGTERM", "SIGHUP"):
        if hasattr(signal, name):
            signal.signal(getattr(signal, name), _interrupt)
    term = Terminal(plain=plain)
    try:
        return run(Backend(), TUI(term))
    finally:
        term.stop()


if __name__ == "__main__":
    sys.exit(main())
