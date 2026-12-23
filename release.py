#!/usr/bin/python3 -B
"""Validate and package a portable Tahoe snapshot without touching the desktop."""
import argparse
import gzip
import hashlib
import io
import json
from pathlib import Path
import re
import shlex
import sys
import tarfile
import tempfile

sys.dont_write_bytecode = True
import snapshot as desktop

NAME = "tahoe-omarchy"
REQUIRED = ("install.sh", "capture.sh", "snapshot.py", "tui.py", "release.py", "state.env",
            "README.md", "AGENTS.md")
# Only these reviewed captures may ship. Do not include arbitrary local screenshots.
GALLERY = ("finder", "desktop", "light", "widgets", "overview", "spotlight", "installer")
OPTIONAL = ("LICENSE", "LICENSE.md", "LICENSE.txt", "COPYING", "NOTICE", "CLAUDE.md", ".gitignore")
STATIC = set(desktop.PATHS) | set(desktop.HARDWARE) | {
    desktop.ENTRY, desktop.AUTO, desktop.CONFIG, desktop.BAR,
    ".local/share/icons/hicolor/scalable/apps/madn-finder.svg",
}
# Only source and design assets are allowed inside the shared code trees.
CODE = {".qml", ".js", ".py", ".qsb", ".sh", ".qss", ".md", ".png", ".svg"}
SCRIPTS = {"gtk-apply", "find-files", "focus-window", "spotlight-sources", "dev", "bind-keys",
           "claude-hook", "herdr-feed", "install-claude-hooks", "LICENSE", "NOTICE"}
CREDENTIAL_PATTERN = re.compile(rb"""(?i)\b(?:api[_-]?key|access[_-]?token|password|client[_-]?secret|secret|token)["']?\s*[:=]\s*["']?[\w./+-]{8,}|-----BEGIN (?:OPENSSH |RSA |EC |DSA |ENCRYPTED )?PRIVATE KEY-----""")
PERSONAL = re.compile(rb"/home/(?!me/|demo/)[\w.-]+/")


def allowed(relative, link):
    name = str(relative)
    if name in STATIC:
        return not link
    if name.startswith((".local/share/tahoe/", desktop.PLUGINS)):
        if not any(name.startswith(root + "/") for root in desktop.PATHS
                   if root.startswith(desktop.PLUGINS) or root == ".local/share/tahoe"):
            return False
        return not link and (relative.suffix in CODE or relative.name in SCRIPTS or
                             relative.name == "manifest.json" or "/licenses/" in name or
                             (relative.suffix == ".json" and "/i18n/" in name))
    if name.startswith(desktop.FINDER + "icons/"):
        return relative.suffix == ".svg"
    if name.startswith(".local/share/fonts/Inter/"):
        return relative.suffix == ".ttf" or relative.name == "LICENSE.txt"
    if name.startswith((".local/share/icons/WhiteSur/", ".local/share/icons/WhiteSur-cursors/",
                        ".themes/WhiteSur-Dark/")):
        return (link or relative.suffix in (".png", ".svg", ".css", ".rc", ".theme", ".gresource", ".xml")
                or relative.name in ("COPYING", "gtkrc", "themerc") or
                name.startswith(".local/share/icons/WhiteSur-cursors/cursors/") or
                ("/cursors_scalable/" in name and relative.suffix == ".json"))
    return False


def check_portable(home):
    desktop.validate(home)
    if json.loads((home / desktop.BAR).read_text()) != desktop.portable_bar():
        raise ValueError("Rebuild the portable shell template with capture.sh")
    if (home / desktop.ENTRY).read_text() != desktop.integrate_hyprland(desktop.BASE):
        raise ValueError("Hyprland entry point must be the portable template")
    for name in desktop.HARDWARE:
        if any(line.strip() and not line.lstrip().startswith("--") for line in (home / name).read_text().splitlines()):
            raise ValueError("Hardware or personal bindings found in " + name)
    if (home / desktop.AUTO).read_text() != "-- Tahoe desktop\n" + desktop.START + "\n":
        raise ValueError("Unrecognized autostart commands")
    if json.loads((home / desktop.CONFIG).read_text()) != desktop.shell_defaults():
        raise ValueError("Personal Tahoe preferences detected")
    state = dict(item.split("=", 1) for item in shlex.split((home.parent / "state.env").read_text()))
    if (state.get("BACKGROUND") != desktop.DEFAULT_BG or
            set(state) != {"THEME", "BACKGROUND", "WORKSPACE_LAYOUT", "GTK_THEME", "ICON_THEME",
                           "CURSOR_THEME", "CAPTURED_OMARCHY"}):
        raise ValueError("Release requires clean state.env and the default bundled wallpaper")


def selected(repo):
    home = repo / "home"
    if home.is_symlink() or (repo / "tests").is_symlink():
        raise ValueError("Release roots must be real directories")
    check_portable(home)
    for name in (*REQUIRED, *(n for n in OPTIONAL if (repo / n).exists())):
        path = repo / name
        if path.is_symlink() or not path.is_file():
            raise ValueError(f"Missing or linked release file {name}")
        yield path
    gallery = repo / "docs/screenshots"
    if gallery.parent.is_symlink() or gallery.is_symlink():
        raise ValueError("Screenshot directories must not be symlinks")
    for name in GALLERY:
        path = gallery / (name + ".png")
        if path.is_symlink() or not path.is_file():
            raise ValueError(f"Missing or linked screenshot {name}")
        yield path
    for path in sorted((repo / "tests").glob("test_*")):
        if path.suffix in (".py", ".js"):
            if path.is_symlink() or not path.is_file():
                raise ValueError("Invalid test file " + path.name)
            yield path
    # The private display fixture uses precisely these three helpers.
    # Exclude captures, logs, bytecode and other unreviewed test artifacts.
    tests = repo / "tests"
    if (tests / "test_overview.py").is_file():
        fixtures = tests / "overview"
        for name in ("MockHyprland.qml", "shell.qml", "pointer.py"):
            path = fixtures / name
            if fixtures.is_symlink() or path.is_symlink() or not path.is_file():
                raise ValueError("Missing or linked Overview fixture " + name)
            yield path
    for path in sorted(home.rglob("*")):
        relative = path.relative_to(home)
        link = path.is_symlink()
        if not link and path.is_dir():
            continue
        if relative.name == ".gitignore" and not link:
            continue
        if (not allowed(relative, link) or any(part in (".git", ".env", ".cache", "__pycache__")
                                               for part in relative.parts)):
            raise ValueError(f"Unexpected distribution path {relative}")
        if link:
            if path.readlink().is_absolute() or not path.resolve(strict=True).is_relative_to(home):
                raise ValueError(f"Unsafe link {relative}")
        elif not path.is_file():
            raise ValueError(f"Unsupported file {relative}")
        yield path


def sha(data):
    return hashlib.sha256(data).hexdigest()


def inventory(repo):
    result = {}
    for path in selected(repo):
        name = str(path.relative_to(repo))
        if path.is_symlink():
            result[name] = {"link": str(path.readlink()), "mode": 0o777}
            continue
        data = path.read_bytes()
        if CREDENTIAL_PATTERN.search(data) or (path.suffix != ".svg" and PERSONAL.search(data)):
            raise ValueError(f"Review possible credential or personal path in {name}")
        result[name] = {"sha256": sha(data), "mode": 0o755 if path.stat().st_mode & 0o111 else 0o644}
    return dict(sorted(result.items()))


def manifest(files):
    return (json.dumps(files, ensure_ascii=False, sort_keys=True, separators=(",", ":")) + "\n").encode()


def build(repo, files):
    dist = repo / "dist"
    if dist.is_symlink():
        raise ValueError("Refusing a symlinked dist directory")
    dist.mkdir(exist_ok=True)
    target = dist / (NAME + ".tar.gz")
    with tempfile.TemporaryDirectory(dir=dist) as temp:
        archive = Path(temp) / target.name
        with archive.open("wb") as raw, gzip.GzipFile(filename="", mode="wb", fileobj=raw,
                                                      compresslevel=6, mtime=0) as compressed, \
                tarfile.open(mode="w|", fileobj=compressed) as tar:
            for name, entry in [*files.items(), ("MANIFEST.json", {"mode": 0o644})]:
                member = tarfile.TarInfo(f"{NAME}/{name}")
                member.mode = entry["mode"]
                if "link" in entry:
                    member.type = tarfile.SYMTYPE
                    member.linkname = entry["link"]
                    tar.addfile(member)
                else:
                    data = manifest(files) if name == "MANIFEST.json" else (repo / name).read_bytes()
                    member.size = len(data)
                    tar.addfile(member, io.BytesIO(data))
        verify(archive, files)
        archive.replace(target)
    return target


def verify(archive, files):
    # Compare against the trusted source inventory without extracting archive paths.
    expected = {**files, "MANIFEST.json": {"mode": 0o644, "sha256": sha(manifest(files))}}
    with tarfile.open(archive, "r|gz") as tar:
        for member in tar:
            if not member.name.startswith(NAME + "/"):
                raise ValueError("Unexpected archive prefix")
            name = member.name[len(NAME) + 1:]
            entry = expected.pop(name, None)
            if not entry or member.mode != entry["mode"]:
                raise ValueError(f"Unexpected or duplicate archive member {name}")
            if "link" in entry:
                if not member.issym() or member.linkname != entry["link"]:
                    raise ValueError(f"Unexpected archive symlink {name}")
            elif not member.isfile() or hashlib.file_digest(tar.extractfile(member), "sha256").hexdigest() != entry["sha256"]:
                raise ValueError(f"Invalid file in archive {name}")
    if expected:
        raise ValueError(f"Archive missing {len(expected)} entries")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--check", action="store_true", help="validate source only")
    mode.add_argument("--verify", type=Path, help="verify an archive against this snapshot")
    args = parser.parse_args()
    repo = Path(__file__).resolve().parent
    files = inventory(repo)
    if args.verify:
        verify(args.verify, files)
    elif not args.check:
        print(build(repo, files))
    print(f"Validated {len(files)} release entries")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, RuntimeError, EOFError, tarfile.TarError) as exc:
        sys.exit(f"Tahoe release failed: {exc}")
