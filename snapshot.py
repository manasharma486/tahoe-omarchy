"""Capture a portable Tahoe desktop and apply it with reversible file backups."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shlex
import configparser
import shutil
import subprocess
import sys
import tempfile
import time

REPO = Path(__file__).resolve().parent
HOME = Path.home().resolve()
OMARCHY = Path(os.environ.get("OMARCHY_PATH") or "/usr/share/omarchy")
ENTRY = ".config/hypr/hyprland.lua"
TOGGLES = 'require("default.hypr.toggles")'
BEFORE = """-- Tahoe title bars must be prepared before Omarchy's toggles.
local tahoe_ok, tahoe = pcall(require, "hypr.tahoe")
local tahoe_err = not tahoe_ok and tahoe or nil
if tahoe_ok then
  local ok, err = pcall(tahoe.before)
  if not ok then tahoe_err = err end
end
"""
AFTER = """-- Apply Tahoe last.
if tahoe_err then error(tahoe_err) end
tahoe.after()
"""
BASE = """dofile((os.getenv("OMARCHY_PATH") or "/usr/share/omarchy") .. "/default/hypr/bootstrap.lua")
require("default.hypr.omarchy")
require("hypr.monitors")
require("hypr.input")
require("hypr.bindings")
require("hypr.looknfeel")
require("hypr.autostart")
require("default.hypr.toggles")
"""
THEME = ".config/omarchy/themes/tahoe"
WALL = THEME + "/backgrounds/"
DEFAULT_BG = WALL + "1-tahoe-dark.jpg"
BAR = ".config/omarchy/shell.json"
CONFIG = ".config/tahoe/shell-config.json"
AUTO = ".config/hypr/autostart.lua"
START = 'o.launch_on_start("tahoe-shell start")'
PLUGINS = ".config/omarchy/plugins/"
MADN = ["madn." + p for p in "apple battery clock controls layout menubar spaces tahoedock".split()]
MANAGER = "io.github.6-nine.plugin-manager"
LAUNCHERS = ["tahoe-" + p for p in "menu files shell doctor quicklook".split()] + ["desktop-search"]
HARDWARE = [".config/hypr/" + p + ".lua" for p in ("input", "bindings", "monitors")]
# These may be touched by Omarchy's font command during session recovery.
TERMINALS = [".config/" + p for p in ("alacritty/alacritty.toml", "foot/foot.ini", "ghostty/config", "kitty/kitty.conf")]
MODULES = {"desktop": "Desktop", "notch": "Notch", "notifcenter": "NotifCenter",
           "switcher": "Switcher", "overview": "Overview"}
FINDER = ".config/pcmanfm-qt/tahoe/"
ADW = ".themes/WhiteSur-Dark/libadwaita/"
GTK = [".config/gtk-4.0/" + n for n in ("gtk.css", "gtk-dark.css", "assets", "windows-assets")]
XDG = {"XDG_CONFIG_HOME": ".config", "XDG_DATA_HOME": ".local/share", "XDG_STATE_HOME": ".local/state"}


def xdg_home(key):
    """Map app-owned paths into the same home-relative backup namespace."""
    value = Path(os.environ.get(key) or HOME / XDG[key])
    if not value.is_absolute():
        return Path(XDG[key])
    value = value.resolve()
    if not value.is_relative_to(HOME) or value == HOME or value.is_relative_to(HOME / ".macos-backup"):
        raise ValueError(f"{key} points outside the supported home backup area. "
                         "Tahoe cannot safely back up app files there.")
    return value.relative_to(HOME)


def app_path(name):
    for key, prefix in XDG.items():
        if name.startswith(prefix + "/"):
            return str(xdg_home(key) / name[len(prefix) + 1:])
    return name


def relocate_apps(stage):
    # Omarchy's bootstrap, shell and hook scripts use HOME literals. Only
    # relocate things looked up by XDG-aware applications and the MIME system.
    for name in (".config/pcmanfm-qt/tahoe", ".local/share/applications",
                 ".local/share/file-manager/actions", ".local/share/fonts/Inter", ".local/share/icons"):
        old, new = stage / name, stage / app_path(name)
        if new == old or not old.exists():
            continue
        if new.exists() or new.is_symlink() or new.is_relative_to(old):
            raise ValueError(f"Conflict in staged XDG destination {name}")
        new.parent.mkdir(parents=True, exist_ok=True)
        old.rename(new)

PATHS = [
    ".config/hypr/looknfeel.lua", ".config/hypr/tahoe.lua",
    ".config/omarchy/shell.toml", THEME + "/colors.toml",
    DEFAULT_BG, WALL + "2-tahoe-beach-dusk.jpg", WALL + "3-tahoe-beach-night.jpg",
    THEME + "-light/colors.toml", THEME + "-light/backgrounds/1-tahoe-beach-dusk.jpg",
    THEME + "-light/backgrounds/2-tahoe-beach-night.jpg",
    *(PLUGINS + p for p in MADN + [MANAGER]),
    ".config/omarchy/hooks/theme-set.d/tahoe-gtk",
    ".config/omarchy/hooks/post-update.d/tahoe-doctor",
    ".config/omarchy/hooks/post-boot.d/tahoe-doctor",
    ".local/share/tahoe", *(".local/bin/" + name for name in LAUNCHERS),
    ".local/share/applications/madn-finder.desktop",
    ".local/share/applications/tahoe-settings.desktop",
    ".local/share/file-manager/actions/tahoe-quicklook.desktop",
    *(FINDER + p for p in ("icons", "qtengine.colors", "qtengine.json", "settings.conf")),
    ".themes/WhiteSur-Dark", ".local/share/icons/WhiteSur",
    ".local/share/icons/WhiteSur-cursors", ".local/share/fonts/Inter",
]
SKIP = (".git", ".cache", "__pycache__", ".env*", "*.lock", "*.log", "*.bak*", "*.orig",
        "*.save", "*.sw?", "*~", "*.cache", "*.pyc", "*.tmp", "*.local", "recent-files.conf",
        "notes.json", "alarms.json", "widgets.json", "notifcenter.json", "desktop-seeded",
        "weather.json", "history.json", "shell-config.json", "*.jsonl",
        # Match databases and journals without dropping application-vnd.sqlite3.svg.
        "*.sqlite", "*.sqlite[0-9]", "*.sqlite-*", "*.sqlite[0-9]-*", "*.db", "*.db-*")
PACKAGES = ["pcmanfm-qt", "jq", "fd", "quickshell", "omarchy-hyprland-titlebars", "file", "python"]


def run(*args, output=False):
    limit = 35 if Path(args[0]).name in {"hyprctl", "gsettings", "xdg-mime", "tahoe-shell", "tahoe-doctor"} else None
    if args[0] == "omarchy" and output:
        limit = 10
    result = subprocess.run(args, check=True, text=True, timeout=limit, stdout=subprocess.PIPE if output else None)
    return result.stdout.strip() if output else None


def write_json(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n")


def copy_source(source, dest):
    if source.is_symlink():
        raise ValueError(f"Refusing symlink at capture root {source}")
    dest.parent.mkdir(parents=True, exist_ok=True)
    if source.is_dir():
        shutil.copytree(source, dest, symlinks=True, ignore=shutil.ignore_patterns(*SKIP))
    else:
        shutil.copy2(source, dest)


def portable_bar():
    # Do not export installed third-party plugins, account settings or custom commands.
    return {
        "bar": {"background": "none", "layout": {
            "center": [], "centerBegin": [], "centerEnd": [],
            "left": [{"id": "madn." + p} for p in ("apple", "layout", "spaces", "menubar")],
            "right": [{"id": "omarchy.indicators", "items": ["ScreenRecording"]},
                      {"id": "omarchy.tray"}, {"id": "omarchy.audio"}, {"id": "madn.battery"},
                      {"id": "omarchy.network"}, {"id": "madn.controls"},
                      {"format": "ddd d MMM  h:mm AP", "id": "madn.clock"}],
            "tray": [{"id": p} for p in ("omarchy.bluetooth", "omarchy.monitor", MANAGER)]
        }, "position": "top"},
        "disabledPlugins": ["omarchy.dock"],
        "dock": {"background": "glassy", "pinned": ["madn-finder"],
                 "position": "bottom", "visibility": "always"},
        "idle": {"lock": 300, "screensaver": 150},
        "plugins": [{"id": "madn.tahoedock"}], "version": 1,
    }


def integrate_hyprland(data):
    # Keep user configuration and avoid duplicating existing Tahoe hooks.
    active = "\n".join(line for line in data.splitlines() if not line.lstrip().startswith("--"))
    if all(token in active for token in ('"hypr.tahoe"', "tahoe.before", "tahoe.after()")):
        return data
    if "hypr.tahoe" in active:
        raise ValueError("Partial Tahoe integration in hyprland.lua. Review it before installing.")
    match = re.search(r"""(?m)^[ \t]*require\s*\(?\s*['"]default\.hypr\.toggles['"]""", data)
    if not match or "default.hypr.omarchy" not in active:
        raise ValueError("Unsupported Hyprland entry point. Omarchy Lua defaults and toggles are required.")
    extra = "".join(f'require("hypr.{name}")\n' for name in ("looknfeel", "autostart")
                    if f"hypr.{name}" not in active)
    return data[:match.start()] + extra + BEFORE + data[match.start():].rstrip() + "\n\n" + AFTER


def merged_lua():
    """Parse proposed edits without running any user Lua or creating output files."""
    edits = {}
    for name in (ENTRY, AUTO):
        path = HOME / name
        if not path.is_file():
            continue
        old = path.read_text()
        if name == ENTRY:
            new = integrate_hyprland(old)
        elif any(line.split("--", 1)[0].strip() == START for line in old.splitlines()):
            new = old
        else:
            new = old.rstrip() + "\n\n" + START + "\n"
        if new != old:
            compiler = shutil.which("luac")
            if not compiler:
                raise ValueError(f"Install the lua package (luac) to validate changes to {name}")
            check = subprocess.run([compiler, "-p", "-"], input=new, text=True,
                                   capture_output=True, timeout=5)
            if check.returncode:
                raise ValueError(f"Cannot safely merge {name}. Review the Lua configuration "
                                 f"and any final return statement. {check.stderr.strip()}")
        edits[name] = new if new != old else None
    return edits


def shell_defaults():
    return {"modules": dict.fromkeys(MODULES, True),
            "appearance": {"darkStyle": "glass"}, "widgets": {"imageDir": "~/Pictures"}}


def clean_capture(root):
    write_json(root / BAR, portable_bar())
    (root / ENTRY).write_text(integrate_hyprland(BASE))
    for name in HARDWARE:
        (root / name).write_text("-- Use Omarchy defaults. Local overrides are preserved on install.\n")
    write_json(root / CONFIG, shell_defaults())
    icon = root / ".local/share/tahoe/dock-icons/madn-finder.svg"
    if icon.is_file():
        copy_source(icon, root / ".local/share/icons/hicolor/scalable/apps/madn-finder.svg")
    (root / AUTO).write_text("-- Tahoe desktop\n" + START + "\n")
    settings = root / FINDER / "settings.conf"
    data = re.sub(r"(?m)^(TabPaths|ContentPatterns|NamePatterns|ScreenNames|DesktopShortcuts)=.*$",
                  r"\1=@Invalid()", settings.read_text())
    data = re.sub(r"(?m)^(Wallpaper|WallpaperDirectory|LastSlide)=.*$", r"\1=", data)
    data = re.sub(r"(?m)^Terminal=.*$", "Terminal=xdg-terminal-exec", data)
    data = re.sub(r"(?m)^(Archiver|SuCommand)=.*\n?", "", data)
    settings.write_text(data)
    # Templates get expanded only in the installer, never by the shell.
    for path in root.rglob("*"):
        if path.is_symlink():
            if path.readlink().is_absolute() or not path.resolve().is_relative_to(root):
                raise ValueError(f"External link in snapshot: {path.relative_to(root)}")
            continue
        if not path.is_file() or path.suffix in (".png", ".jpg", ".ttf", ".qsb"):
            continue
        if path.suffix == ".svg":
            # Some upstream icon sources retain the artist's local export
            # directory. Strip only the editor attribute in the staged copy.
            raw = path.read_bytes()
            if b"/home/" in raw or b"/Users/" in raw:
                clean = re.sub(rb'\s+inkscape:export-filename\s*=\s*"[^"]*"', b"", raw)
                if b"/home/" in clean or b"/Users/" in clean:
                    raise ValueError(f"Personal path in icon {path.relative_to(root)}")
                path.write_bytes(clean)
            continue
        try:
            data = path.read_text()
        except UnicodeDecodeError:
            continue
        if re.search(r"""(?im)\b(?:api[_-]?key|access[_-]?token|password|client[_-]?secret|secret|token)["']?\s*[:=]\s*["']?[\w./+-]{8,}|-----BEGIN .*PRIVATE KEY-----""", data):
            raise ValueError(f"Possible credential in {path.relative_to(root)}. Review before capture.")
        if str(HOME) in data:
            if path.name == "DEV.md":
                data = data.replace(f"[lickintosh]({HOME}/Downloads/repos/lickintosh)", "lickintosh")
            if str(HOME) in data and path.name not in (
                    "madn-finder.desktop", "tahoe-settings.desktop", "tahoe-quicklook.desktop", "qtengine.json", "finder.qss"):
                raise ValueError(f"Personal path in {path.relative_to(root)}")
            path.write_text(data.replace(str(HOME), "@TAHOE_HOME@"))


TAHOE = ".local/share/tahoe/"
SEARCH_HELPERS = ("search/find-files", "search/focus-window", "search/spotlight-sources")
# Check dynamically loaded screens as well as the shell entry points. Without
# them a damaged archive can install cleanly but fail on first interaction.
RUNTIME_FILES = (
    "shell/shell.qml", "shell/settings.qml", "shell/quicklook.qml", "shell/tools/preview.py",
    "gtk-apply", "finder-selected.py", "finder.qss", "CommandMenu.qml", "MenuData.qml",
    "LauncherStyle.qml", "Search.qml", "search/SpotlightUnits.js", *SEARCH_HELPERS,
    "shell/core/ModuleScan.qml", "shell/services/WidgetLayout.js", "shell/services/WidgetState.qml",
    "shell/services/ShellConfig.qml", "shell/services/WeatherState.qml",
    "shell/modules/settings/pages/WeatherPage.qml", "shell/modules/settings/pages/DesktopNotchPage.qml",
    "shell/modules/desktop/widgets/WidgetGallery.qml", "shell/modules/desktop/widgets/WidgetContextMenu.qml",
    "shell/modules/desktop/widgets/types/WeatherWidget.qml", "shell/modules/desktop/WidgetSelection.qml",
    "shell/modules/desktop/SelectionBar.qml",
    *(f"shell/modules/{name}/{entry}.qml" for name, entry in MODULES.items()),
    *("shell/modules/overview/" + name for name in (
        "OverviewWindow.qml", "OverviewToast.qml", "OverviewToolbar.qml", "WindowGrid.qml", "GroupsView.qml",
        "WindowCard.qml", "WindowThumbnail.qml", "WorkspaceStrip.qml", "WorkspaceTile.qml", "StagePile.qml",
        "PillButton.qml", "Look.qml", "FocusRing.qml", "Glyph.qml", "model.js", "guard.js", "filter.js", "layout.js")),
)


def validate(root):
    for relative in RUNTIME_FILES:
        path = root / TAHOE / relative
        if path.is_symlink() or not path.is_file() or not path.stat().st_size:
            raise ValueError(f"Incomplete snapshot. Missing or invalid {relative}")
    for name in [*PATHS, *HARDWARE, ENTRY, BAR, AUTO, CONFIG,
                 *(ADW + Path(link).name for link in GTK),
                 *(PLUGINS + p + "/manifest.json" for p in MADN + [MANAGER])]:
        if not (root / name).exists():
            raise ValueError(f"Incomplete snapshot. Missing {name}")
    for plugin in MADN + [MANAGER]:
        folder = root / PLUGINS / plugin
        manifest = json.loads((folder / "manifest.json").read_text())
        entries = manifest.get("entryPoints") if isinstance(manifest, dict) else None
        if not isinstance(entries, dict) or not entries or manifest.get("id") != plugin:
            raise ValueError(f"Invalid plugin manifest for {plugin}")
        for item in entries.values():
            path = folder / item if isinstance(item, str) else folder
            if (not path.is_file() or path.is_symlink() or Path(item).is_absolute()
                    or not path.resolve().is_relative_to(folder.resolve())):
                raise ValueError(f"Missing or invalid plugin entry point for {plugin}")
    for name in [*(".local/bin/" + entry for entry in LAUNCHERS),
                 TAHOE + "gtk-apply", *(TAHOE + name for name in SEARCH_HELPERS),
                 *(path for path in PATHS if path.startswith(".config/omarchy/hooks/"))]:
        if not os.access(root / name, os.X_OK):
            raise ValueError(f"Script is not executable: {name}")
    for name in (BAR, CONFIG, FINDER + "qtengine.json"):
        json.loads((root / name).read_text())
    if START not in (root / AUTO).read_text() or "hypr.tahoe" not in (root / ".config/hypr/hyprland.lua").read_text():
        raise ValueError("Tahoe autostart or Hyprland integration is missing")


def capture(args):
    with tempfile.TemporaryDirectory(dir=REPO, prefix=".tahoe-stage-") as temp:
        stage = Path(temp)
        root = stage / "home"
        for name in PATHS:
            copy_source(HOME / name, root / name)
        clean_capture(root)
        bg = DEFAULT_BG
        if args.include_wallpaper:
            source = (HOME / ".local/state/omarchy/current/background").resolve()
            if source.is_file() and source.suffix.lower() in (".jpg", ".jpeg", ".png", ".webp", ".mp4", ".webm"):
                bg = WALL + source.name if str(source.parent) == str(HOME / WALL) and WALL + source.name in PATHS else WALL + "4-current" + source.suffix.lower()
                if bg not in PATHS:
                    copy_source(source, root / bg)
            else:
                print("Wallpaper unavailable or unsupported. Using the Tahoe default.")
        validate(root)
        state = {"THEME": "Tahoe", "BACKGROUND": bg, "WORKSPACE_LAYOUT": "floating",
                 "GTK_THEME": "WhiteSur-Dark", "ICON_THEME": "WhiteSur",
                 "CURSOR_THEME": "WhiteSur-cursors", "CAPTURED_OMARCHY": run("omarchy", "version", output=True)}
        (stage / "state.env").write_text("".join(f"{k}={shlex.quote(v)}\n" for k, v in state.items()))
        if args.dry_run:
            print(f"Capture validated. Wallpaper {bg}. No repository changes.")
            return
        # Stage on the same filesystem. Keep the old tree until both renames succeed.
        old = stage / "old"
        if (REPO / "home").exists():
            (REPO / "home").rename(old)
        try:
            root.rename(REPO / "home")
            (stage / "state.env").replace(REPO / "state.env")
        except BaseException:
            if (REPO / "home").exists():
                (REPO / "home").rename(root)
            if old.exists():
                old.rename(REPO / "home")
            raise
        print(f"Captured Tahoe with {bg}. Review git status and git diff before publishing.")


def applications():
    """Resolved desktop IDs from the target user's XDG application search path."""
    roots = [os.environ.get("XDG_DATA_HOME") or HOME / ".local/share", HOME / ".local/share",
             *(os.environ.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share").split(":")]
    found = {"madn-finder": "madn-finder", "tahoe-settings": "tahoe-settings"}
    for root in dict.fromkeys(roots):
        folder = Path(root) / "applications"
        if not folder.is_absolute() or not folder.is_dir():
            continue
        for entry in folder.rglob("*.desktop"):
            name = str(entry.relative_to(folder))[:-8].replace("/", "-")
            if name.lower() in found:
                continue
            try:
                data = configparser.ConfigParser(interpolation=None, strict=False)
                data.read(entry, encoding="utf-8")
                section = data["Desktop Entry"]
                executable = section.get("TryExec")
                eligible = (section.get("Type") == "Application" and not section.getboolean("Hidden", False)
                            and not section.getboolean("NoDisplay", False)
                            and (section.get("Exec") or section.getboolean("DBusActivatable", False))
                            and (not executable or shutil.which(executable)))
                found[name.lower()] = name if eligible else None
            except (configparser.Error, OSError, ValueError, KeyError):
                continue
    return found


def read_shell(path):
    """Normalize optional null sections without losing malformed user settings."""
    data = json.loads(path.read_text()) if path.is_file() else {}
    if not isinstance(data, dict):
        raise ValueError(f"Expected an object in {path}")

    def section(parent, key, kind, prefix=""):
        if parent.get(key) is None:
            parent.pop(key, None)
            return kind()
        if not isinstance(parent[key], kind):
            raise ValueError(f"Invalid {prefix}{key} in {path}. Expected a JSON "
                             + ("object" if kind is dict else "array"))
        return parent[key]

    dock = section(data, "dock", dict)
    pins = section(dock, "pinned", list, "dock.")
    disabled = section(data, "disabledPlugins", list)
    if any(not isinstance(item, str) for item in pins + disabled):
        raise ValueError(f"Expected desktop and plugin IDs in dock.pinned and disabledPlugins in {path}")
    bar = section(data, "bar", dict)
    layout = section(bar, "layout", dict, "bar.")
    entries = {"plugins": section(data, "plugins", list)}
    for key in list(layout):
        entries["bar.layout." + key] = section(layout, key, list, "bar.layout.")
    for key, items in entries.items():
        if any(not isinstance(item, dict) or not isinstance(item.get("id"), str) for item in items):
            raise ValueError(f"Expected plugin objects with IDs in {key} in {path}")
    return data


def target_shell(path):
    old = read_shell(HOME / BAR)
    base = json.loads(path.read_text())
    stock = OMARCHY / "config/omarchy/shell.json"
    defaults = read_shell(stock)
    # Respect current pins first, then distribution defaults. Only offer apps
    # whose desktop entries can be resolved on this machine.
    installed = applications()
    pins = old.get("dock", {}).get("pinned")
    if not isinstance(pins, list):
        pins = defaults.get("dock", {}).get("pinned", [])
    resolved = ["madn-finder"]
    for pin in pins:
        if isinstance(pin, str):
            app = installed.get(pin.removesuffix(".desktop").lower())
            if app and app not in resolved:
                resolved.append(app)
    base["dock"]["pinned"] = resolved
    if any(isinstance(p, dict) and p.get("id") == "madn.tahoedock" for p in old.get("plugins", [])):
        existing_dock = old.get("dock", {})
        base["dock"] = {**base["dock"], **existing_dock, "pinned": resolved}
        # Preserve an existing Tahoe installation's edge, style and widget
        # preferences. New profiles use the portable template.
        previous = old.get("bar", {})
        edge = previous.get("position")
        if edge in ("left", "right", "top", "bottom"):
            base["bar"]["position"] = edge
        if previous.get("background") in ("none", "glassy", "opaque", "solid", "auto"):
            base["bar"]["background"] = previous["background"]
        previous_widgets = {item.get("id"): item for entries in previous.get("layout", {}).values()
                            if isinstance(entries, list) for item in entries
                            if isinstance(item, dict) and item.get("id") in MADN}
        for entries in base["bar"]["layout"].values():
            for item in entries:
                item.update(previous_widgets.get(item.get("id"), {}))
        if base["dock"].get("position") == base["bar"]["position"]:
            base["dock"]["position"] = "top" if edge == "bottom" else "bottom"
    if "idle" in old:
        base["idle"] = old["idle"]
    disabled = old.get("disabledPlugins", [])
    layout = base["bar"]["layout"]
    included = {e["id"] for entries in layout.values() for e in entries} | {"madn.tahoedock"}
    base["disabledPlugins"].extend(p for p in disabled if p not in included | {"omarchy.dock"})
    for section, dest in [*layout.items(), (None, base["plugins"])]:
        prior = old.get("bar", {}).get("layout", {}).get(section, []) if section else old.get("plugins", [])
        for index, entry in enumerate(prior):
            plugin = entry.get("id", "") if isinstance(entry, dict) else ""
            if (not isinstance(plugin, str) or not re.fullmatch(r"[A-Za-z0-9_.-]+", plugin) or
                    plugin in included or plugin in disabled or plugin.startswith("omarchy.")):
                continue
            if (HOME / PLUGINS / plugin / "manifest.json").is_file():
                dest.insert(index, entry)
                included.add(plugin)
    write_json(path, {**old, **base})


def prepare(stage, args):
    root = REPO / "home"
    validate(root)
    run("rsync", "-rl", "--executability", str(root) + "/", str(stage) + "/")
    for name in (".local/share/applications/madn-finder.desktop", ".local/share/applications/tahoe-settings.desktop",
                 ".local/share/file-manager/actions/tahoe-quicklook.desktop", ".local/share/tahoe/finder.qss",
                 FINDER + "qtengine.json"):
        path = stage / name
        if path.is_symlink():
            raise ValueError(f"Expected a regular template: {name}")
        data = path.read_text()
        home = str(HOME)
        if name.endswith(".desktop"):
            if re.search(r"[^a-zA-Z0-9_./-]", home):
                data = re.sub(r"(?m)^Exec=(@TAHOE_HOME@/[^ ]+)", r'Exec="\1"', data)
                home = re.sub(r'(["`$\\])', r'\\\\\1', home).replace("%", "%%")
        elif name.endswith(".json"):
            engine = json.loads(data)
            engine.setdefault("theme", {})["colorScheme"] = str(HOME / app_path(FINDER + "qtengine.colors"))
            path.write_text(json.dumps(engine, indent=2) + "\n")
            continue
        else:
            home = home.replace("\\", "\\\\").replace('"', '\\"')
        path.write_text(data.replace("@TAHOE_HOME@", home))
    # A QML import is a literal URL, so it cannot evaluate Quickshell.env().
    for name in (PLUGINS + "madn.apple/MenuSource.qml", ".local/share/tahoe/MenuData.qml"):
        path = stage / name
        if path.is_file() and not path.is_symlink():
            path.write_text(path.read_text().replace("file:///usr/share/omarchy/", OMARCHY.as_uri() + "/"))
    target_shell(stage / BAR)
    for name, merged in merged_lua().items():
        if merged is None:
            (stage / name).unlink()
        else:
            (stage / name).write_text(merged)
    for name in HARDWARE:
        if os.path.lexists(HOME / name):
            (stage / name).unlink()
        elif name.endswith("monitors.lua") and args.scale != "auto":
            (stage / name).write_text('hl.monitor({ output = "", mode = "preferred", position = "auto", scale = '
                                      + str(float(args.scale)) + ' })\n')
        elif name.endswith("input.lua") and args.keyboard:
            (stage / name).write_text('hl.config({ input = { kb_layout = "' + args.keyboard + '" } })\n')
    if (HOME / CONFIG).exists() or (HOME / app_path(CONFIG)).exists():
        (stage / CONFIG).unlink()
    profile = stage / FINDER / "settings.conf"
    installed = HOME / app_path(FINDER + "settings.conf")
    if installed.is_file():
        # Updates retain the target's folder view and terminal preferences.
        profile.unlink()
    relocate_apps(stage)
    if args.no_theme or (args.files_only and args.theme == "tahoe-light"):
        return
    for link in map(app_path, GTK):
        target = HOME / link
        if target.exists() and not target.is_symlink():
            print(f"Keeping existing GTK override {link}. WhiteSur may be incomplete.")
            continue
        (stage / link).parent.mkdir(parents=True, exist_ok=True)
        (stage / link).symlink_to(HOME / ADW / target.name)


LAYOUT = ["omarchy", "hyprland", "workspace", "layout", "default"]
MIME = ["xdg-mime", "query", "default", "inode/directory"]
HIDDEN = ".local/state/omarchy/toggles/bar-off"
BG_LINK = ".local/state/omarchy/current/background"
PREFERENCES = {
    "org.gnome.desktop.interface": ("color-scheme", "gtk-theme", "icon-theme", "cursor-theme",
                                    "cursor-size", "font-name", "document-font-name"),
    "org.gnome.desktop.wm.preferences": ("button-layout",),
}
BACKUP_FORMAT = "tahoe-installer-v1"
STARTUP = [AUTO, ENTRY, *(name for name in PATHS if name.endswith(".d/tahoe-doctor"))]


def file_hash(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def recovery_hint(backup, session):
    flag = "--restore-session" if session else "--restore"
    print("Recovery command:", shlex.join(["./install.sh", flag, str(backup)]), file=sys.stderr)



def session_state():
    background = HOME / BG_LINK
    return {
        "layout": run(*LAYOUT, output=True), "hidden": (HOME / HIDDEN).exists(),
        "finder": run(*MIME, output=True), "theme": run("omarchy", "theme", "current", output=True),
        "font": run("omarchy", "font", "current", output=True),
        "background": str(background.resolve()) if background.is_file() else None,
        "settings": {key: run("gsettings", "get", schema, key, output=True)
                     for schema, keys in PREFERENCES.items() for key in keys},
    }


def sync(root, dry=True):
    # Never follow a target directory link into unrelated user files. Do not let
    # rsync turn an existing directory into a file, including an empty directory.
    for folder, dirs, files in os.walk(root):
        target = HOME / Path(folder).relative_to(root)
        if target.is_symlink() or (target.exists() and not target.is_dir()):
            raise ValueError(f"Expected a directory at {target}")
        for leaf in files + [d for d in dirs if (Path(folder) / d).is_symlink()]:
            dest = target / leaf
            if not dest.is_symlink() and dest.exists() and not dest.is_file():
                raise ValueError(f"Unsafe file destination: {dest}")
    flags = ["--dry-run"] if dry else []
    return run("rsync", "-rlc", "--executability", "--omit-dir-times", "--itemize-changes",
               "--out-format=%i %n", "--8-bit-output", *flags, str(root) + "/", str(HOME) + "/", output=True)


def inventory(root):
    result = {}
    for path in root.rglob("*"):
        name = str(path.relative_to(root))
        if path.is_symlink():
            # Hashing or resolving the target would lose broken and absolute links.
            result[name] = {"link": os.readlink(path)}
        elif path.is_file():
            result[name] = {"sha256": file_hash(path), "mode": path.stat().st_mode & 0o777}
        elif path.is_dir():
            result[name] = "directory"
        else:
            raise ValueError(f"Unsupported backup entry {name}")
    return result


def session_paths(warnings):
    """Back up indirect session effects at restorable paths, preserving leaf links."""
    names = [*map(app_path, [".config/mimeapps.list", ".local/share/applications/mimeapps.list",
                            ".config/qtengine/config.json", *GTK]),
             ".config/fontconfig/fonts.conf", *TERMINALS, HIDDEN]
    layouts = HOME / app_path(".local/state/omarchy/workspace-layouts")
    if layouts.resolve().is_relative_to(HOME):
        names.extend(str(p.relative_to(HOME)) for p in layouts.glob("*.lua"))
    else:
        warnings.append("Skipping workspace layout backup outside HOME.")
    paths = set()
    for name in names:
        path = HOME / name
        # A user may keep e.g. ~/.config/kitty as a link to ~/dotfiles/kitty.
        # Never store a restore destination below such a link.
        parent = path.parent.resolve()
        if not parent.is_relative_to(HOME) or parent.is_relative_to(HOME / ".macos-backup"):
            warnings.append(f"Skipping session backup of {name} outside the safe home area.")
            continue
        paths.add(str((parent / path.name).relative_to(HOME)))
    return paths


def transient_wallpaper(path):
    # omarchy-theme-set replaces current/theme, including its backgrounds.
    return path and Path(path).resolve().is_relative_to(HOME / ".local/state/omarchy/current/theme")


def wallpaper_copy(backup, path):
    return backup / ("background" + Path(path).suffix)


def preserve_selection(backup, selection):
    if not transient_wallpaper(selection):
        return selection
    source = Path(selection)
    saved = wallpaper_copy(backup, source)
    if not saved.is_file() or file_hash(saved) != file_hash(source):
        saved = backup / ("selected" + source.suffix)
        shutil.copyfile(source, saved)
    print(f"Keeping the selected wallpaper in {saved}")
    return str(saved)


def save_backup(root, diff, session, extra=()):
    backups = HOME / ".macos-backup"
    if backups.is_symlink():
        raise ValueError("Backup directory must not be a symlink")
    backups.mkdir(mode=0o700, exist_ok=True)
    backup = Path(tempfile.mkdtemp(prefix=time.strftime("%Y%m%d-%H%M%S-"), dir=backups))
    payload = backup / "files"
    payload.mkdir()
    # %i is always eleven characters. Reject escaped or ambiguous names rather
    # than risk making a partial backup. Recheck the plan before writing.
    changed, added = set(extra), []
    for line in diff.splitlines():
        name = line[12:].rstrip("/")
        path = Path(name)
        if (not name or path.is_absolute() or ".." in path.parts or
                not os.path.lexists(root / path) or line[11:12] != " "):
            raise ValueError(f"Unexpected rsync item: {line!r}")
        if not os.path.lexists(HOME / path):
            added.append(name)
        elif line[1] != "d":
            changed.add(name)
    previous = session_state() if session else None
    if session:
        notices = []
        changed.update(session_paths(notices))
        for notice in notices:
            print("Notice:", notice)
    for name in sorted(changed):
        source = HOME / name
        if source.is_symlink() or source.is_file():
            dest = payload / name
            dest.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(source, dest, follow_symlinks=False)
    tracked = STARTUP + ([BAR, ".local/bin/tahoe-shell"] if session else [])
    startup = {name: file_hash(root / name) for name in tracked if name in added
               and not (root / name).is_symlink() and (root / name).is_file()}
    (backup / "changes.txt").write_text(diff + "\n")
    xdg = {key: str(xdg_home(key)) for key in XDG} if session else {}
    if not session and any("/gtk-4.0/" in name for name in added):
        xdg["XDG_CONFIG_HOME"] = str(xdg_home("XDG_CONFIG_HOME"))
    manifest = {"format": BACKUP_FORMAT, "home": str(HOME), "files": inventory(payload), "xdg": xdg,
                "added": added, "startup": startup, "session": previous}
    if previous and transient_wallpaper(previous.get("background")):
        saved = wallpaper_copy(backup, previous["background"])
        shutil.copyfile(previous["background"], saved)
        manifest["background_hash"] = file_hash(saved)
    write_json(backup / "manifest.tmp", manifest)
    (backup / "manifest.tmp").rename(backup / "manifest.json")
    print(f"Backup {backup}", flush=True)
    return backup


def install_files(root, dry, session, extra=()):
    diff = sync(root)
    if dry:
        print(diff or "Files already match.")
        return
    backup = save_backup(root, diff, session, extra)
    try:
        if sync(root) != diff:
            raise ValueError("Destination changed while backing up. Review a new dry run.")
        changes = sync(root, dry=False)
        print(f"{len(changes.splitlines())} file and directory changes")
        diff = sync(root)
        if diff:
            raise ValueError(f"Copy verification failed:\n{diff[:1000]}")
    except (Exception, KeyboardInterrupt):
        recovery_hint(backup, False)
        raise
    return backup


def restore_session(previous, saved_background=None):
    if run("omarchy", "theme", "current", output=True) != previous["theme"]:
        run("env", "OMARCHY_THEME_WAIT=1", "omarchy", "theme", "set", previous["theme"])
    if previous["background"]:
        original = Path(previous["background"])
        if saved_background and (not original.is_file() or file_hash(original) != file_hash(saved_background)):
            previous = {**previous, "background": str(saved_background)}
        run("omarchy", "theme", "bg", "set", previous["background"])
    if run("omarchy", "font", "current", output=True) != previous["font"]:
        run("omarchy", "font", "set", previous["font"])
    if run(*LAYOUT, output=True) != previous["layout"]:
        run(*LAYOUT, previous["layout"])
    if previous["finder"] and run(*MIME, output=True) != previous["finder"]:
        run("xdg-mime", "default", previous["finder"], "inode/directory")
    for schema, keys in PREFERENCES.items():
        for key in keys:
            run("gsettings", "set", schema, key, previous["settings"][key])
    run("omarchy", "toggle", "bar", "on" if previous["hidden"] else "off")
    run("hyprctl", "reload")
    run("omarchy", "restart", "shell")
    for _ in range(30):
        if not previous["background"] or str((HOME / BG_LINK).resolve()) == previous["background"]:
            break
        time.sleep(0.2)
    current = session_state()
    failed = [key for key in previous if previous[key] != current.get(key)]
    if failed:
        raise ValueError(f"Session settings not restored: {failed}")


def restore(args):
    request = Path(args.restore if args.restore is not None else args.restore_session)
    backup = request.resolve(strict=True)
    metadata, root = backup / "manifest.json", backup / "files"
    if (request.is_symlink() or backup.parent != HOME / ".macos-backup" or
            metadata.is_symlink() or not metadata.is_file() or root.is_symlink() or not root.is_dir()):
        raise ValueError("Select a completed Tahoe installer backup under ~/.macos-backup/")
    manifest = json.loads(metadata.read_text())
    if (not isinstance(manifest, dict) or manifest.get("format") != BACKUP_FORMAT or manifest.get("home") != str(HOME)
            or manifest.get("files") != inventory(root)):
        raise ValueError("Backup is from another home, incomplete or changed")
    if not isinstance(manifest.get("added"), list) or not isinstance(manifest.get("xdg", {}), dict):
        raise ValueError("Invalid installer backup metadata")
    previous = manifest.get("session")
    saved_roots = manifest.get("xdg", {})
    config = Path(saved_roots.get("XDG_CONFIG_HOME", ".config"))
    if config.is_absolute() or ".." in config.parts or not config.parts or config.parts[0] == ".macos-backup":
        raise ValueError("Invalid config root in backup")
    saved_background = None
    if args.restore_session:
        if not previous:
            raise ValueError("This backup contains no session preferences")
        expected = {"theme", "font", "layout", "hidden", "background", "finder", "settings"}
        keys = {key for group in PREFERENCES.values() for key in group}
        if (not isinstance(previous, dict) or set(previous) != expected or
                not isinstance(previous["settings"], dict) or set(previous["settings"]) != keys or
                not isinstance(previous["hidden"], bool)):
            raise ValueError("Incomplete session preferences")
        # Session command side effects must use the captured app roots even if the
        # caller has changed XDG variables. File-only recovery uses saved paths.
        if saved_roots:
            for key in XDG:
                relative = Path(saved_roots[key])
                if relative.is_absolute() or ".." in relative.parts:
                    raise ValueError("Invalid application root in session backup")
                os.environ[key] = str(HOME / relative)
                xdg_home(key)
        if "background_hash" in manifest:
            saved_background = wallpaper_copy(backup, previous["background"])
            if (saved_background.is_symlink() or not saved_background.is_file()
                    or file_hash(saved_background) != manifest["background_hash"]):
                raise ValueError("The saved wallpaper is missing or changed. Use --restore for files only.")
        elif previous["background"] and not Path(previous["background"]).is_file():
            raise ValueError("Previous wallpaper is unavailable. Use --restore for files only.")
        if not args.dry_run and not getattr(args, "check", False):
            run("hyprctl", "version", output=True)
        if not getattr(args, "check", False):
            print("Also restore theme, wallpaper, font, GTK, layout, bar and file association.")
    if getattr(args, "check", False):
        sync(root, dry=True)
        return
    # Both restore modes undo links from the original install. Never follow a
    # changed directory or use the caller's current XDG variables here.
    detach = []
    for link in GTK:
        name = str(config / "gtk-4.0" / Path(link).name)
        path = HOME / name
        if (name in manifest["added"] and path.parent.resolve() == path.parent
                and path.is_symlink() and path.readlink() == HOME / ADW / path.name):
            detach.append(name)
            print(f"Park installer link {name}")
    # A surviving repair hook would add the Tahoe autostart line again. Park
    # only original, unchanged entries that did not exist before this install.
    startup = manifest.get("startup", {})
    park = []
    for name in STARTUP + ([BAR] if args.restore_session else []):
        path = HOME / name
        if name not in startup or name not in manifest["added"] or not os.path.lexists(path):
            continue
        if path.parent.resolve() != path.parent or path.is_symlink() or not path.is_file() or file_hash(path) != startup[name]:
            print(f"Keeping edited startup file {name}. Check this file before login.")
        else:
            park.append(name)
            print(f"Park installer startup file {name}")
    launcher = ".local/bin/tahoe-shell"
    shell = HOME / launcher
    stop_shell = (args.restore_session and launcher in manifest["added"] and launcher in startup
                  and shell.resolve() == shell and shell.is_file() and os.access(shell, os.X_OK)
                  and file_hash(shell) == startup[launcher])
    if stop_shell:
        print("Stop the Tahoe shell introduced by this installation.")
    modes = {name: entry["mode"] for name, entry in manifest["files"].items()
             if isinstance(entry, dict) and "mode" in entry}
    permissions = [name for name, mode in modes.items() if (HOME / name).is_file()
                   and not (HOME / name).is_symlink() and (HOME / name).stat().st_mode & 0o777 != mode]
    for name in permissions:
        print(f"Restore permissions {name}")
    reverse = install_files(root, args.dry_run, bool(args.restore_session), detach + permissions + park)
    if not args.dry_run:
        for name in park:
            path = HOME / name
            if not path.is_symlink() and path.is_file() and file_hash(path) == startup[name]:
                moved = reverse / "parked" / name
                moved.parent.mkdir(parents=True, exist_ok=True)
                path.rename(moved)
        for name, mode in modes.items():
            path = HOME / name
            if not path.is_symlink() and path.stat().st_nlink == 1 and path.stat().st_mode & 0o777 != mode:
                path.chmod(mode)
        for name in detach:
            path = HOME / name
            if path.is_symlink() and path.readlink() == HOME / ADW / path.name:
                moved = reverse / "parked" / path.name
                moved.parent.mkdir(exist_ok=True)
                path.rename(moved)
    if args.restore_session and not args.dry_run:
        try:
            if stop_shell and shell.resolve() == shell and file_hash(shell) == startup[launcher]:
                run(shell, "stop")
            restore_session(previous, saved_background)
        except (Exception, KeyboardInterrupt):
            recovery_hint(reverse, True)
            raise
    print("Other new files are retained. See added in manifest.json for the inventory.")


def activate(state, args):
    run("fc-cache", "-f")
    run("update-desktop-database", HOME / app_path(".local/share/applications"))
    run("xdg-mime", "default", "madn-finder.desktop", "inode/directory")
    layout = ["omarchy", "hyprland", "workspace", "layout", "default"]
    if run(*layout, output=True) != state["WORKSPACE_LAYOUT"]:
        run(*layout, state["WORKSPACE_LAYOUT"])
    if not args.no_theme:
        # Wait for Omarchy's GTK/Qt hooks before enforcing the Tahoe overrides.
        run("env", "OMARCHY_THEME_WAIT=1", "omarchy", "theme", "set", state["THEME"])
        run("omarchy", "theme", "bg", "set", HOME / state["BACKGROUND"])
        run(HOME / ".local/share/tahoe/gtk-apply")
        run("gsettings", "set", "org.gnome.desktop.wm.preferences", "button-layout", ":")
    if (HOME / ".local/state/omarchy/toggles/bar-off").exists():
        run("omarchy", "toggle", "bar", "off")
    run("hyprctl", "reload")
    time.sleep(1)
    errors = run("hyprctl", "configerrors", output=True)
    if errors:
        raise ValueError("Hyprland configuration errors: " + errors)
    run("omarchy", "restart", "shell")
    run(HOME / ".local/bin/tahoe-shell", "restart")
    prefs = HOME / app_path(CONFIG)
    if not prefs.is_file():
        prefs = HOME / CONFIG
    enabled = json.loads(prefs.read_text()).get("modules", {})
    expected_modules = {name for name in MODULES if enabled.get(name, True)}
    for _ in range(30):
        modules = run(HOME / ".local/bin/tahoe-shell", "ipc", "shell", "modules", output=True)
        missing = expected_modules - {name for name in MODULES if name + " loaded" in modules.splitlines()}
        if not missing:
            break
        time.sleep(0.2)
    else:
        raise ValueError(f"Tahoe modules failed to load: {sorted(missing)}")
    run(HOME / ".local/bin/tahoe-shell", "status")
    run(HOME / ".local/bin/tahoe-doctor", "--no-repair")
    plugins = json.loads(run("omarchy", "plugin", "list", "--json", output=True))
    missing = set(MADN) - {p["id"] for p in plugins if p["enabled"]}
    if missing:
        raise ValueError(f"Inactive plugins: {sorted(missing)}")
    checks = [
        (layout, state["WORKSPACE_LAYOUT"]),
        (["xdg-mime", "query", "default", "inode/directory"], "madn-finder.desktop"),
        (["omarchy", "bar", "position"], state.get("BAR_POSITION", "top")),
    ]
    if not args.no_theme:
        checks.extend([
            (["gsettings", "get", "org.gnome.desktop.interface", "gtk-theme"], repr(state["GTK_THEME"])),
            (["gsettings", "get", "org.gnome.desktop.interface", "icon-theme"], repr(state["ICON_THEME"])),
            (["omarchy", "theme", "current"], state["THEME"]),
        ])
    for cmd, expected in checks:
        if run(*cmd, output=True) != expected:
            raise ValueError(f"{' '.join(cmd)} did not report {expected}")
    if (HOME / ".local/state/omarchy/toggles/bar-off").exists():
        raise ValueError("Bar remains hidden")
    if not args.no_theme:
        link = HOME / ".local/state/omarchy/current/background"
        for _ in range(30):
            if link.resolve() == (HOME / state["BACKGROUND"]).resolve():
                break
            time.sleep(0.2)
        else:
            raise ValueError("Wallpaper transition did not complete")
    for key, expected in (("plugin:hyprbars:bar_height", 30), ("decoration:rounding", 12)):
        if not re.search(rf"int:\s*{expected}\b", run("hyprctl", "getoption", key, output=True)):
            raise ValueError(f"{key} did not report {expected}")
    if "hyprbars" not in run("hyprctl", "plugin", "list", output=True):
        raise ValueError("Hyprbars title bars are missing")
    print("Tahoe desktop and shell checks passed.")


THEMES = ("tahoe", "tahoe-light")
MEDIA = (".jpg", ".jpeg", ".png", ".webp", ".mp4", ".webm")
ERRORS = (ValueError, KeyError, OSError, TypeError, AttributeError, subprocess.SubprocessError)


def probe(*cmd):
    try:
        return subprocess.run(cmd, timeout=4, check=True, text=True, stdout=subprocess.PIPE,
                              stderr=subprocess.DEVNULL).stdout.strip()
    except (OSError, subprocess.SubprocessError):
        return ""


def wallpapers():
    return {theme: sorted(path.name for path in (REPO / "home/.config/omarchy/themes" / theme / "backgrounds").glob("*")
                          if path.is_file() and not path.is_symlink() and path.suffix.lower() in MEDIA)
            for theme in THEMES}


def selected_wallpaper(args, names):
    folder = Path(".config/omarchy/themes") / args.theme / "backgrounds"
    choice = args.wallpaper
    if choice == "keep":
        path = (HOME / BG_LINK).resolve()
    elif choice == "default" or choice in names:
        if not names:
            raise ValueError("No bundled wallpapers for this theme")
        return str(folder / (names[0] if choice == "default" else choice))
    else:
        path = Path(choice).expanduser()
    if not path.is_absolute() or not path.is_file() or path.suffix.lower() not in MEDIA:
        raise ValueError("Choose a bundled filename or an existing absolute image or video path.")
    return str(path)


def initial_report():
    return {"ready": False, "home": str(HOME), "omarchy_path": str(OMARCHY),
            "omarchy_version": "", "current_theme": "", "errors": [], "warnings": [],
            "session": False, "monitors": [], "keyboard": "", "missing_packages": [],
            "wallpaper_names": wallpapers()}


def preflight(args):
    report = initial_report()
    errors, warnings = report["errors"], report["warnings"]
    recovering = args.restore is not None or args.restore_session is not None
    live = (not args.files_only and args.restore is None)
    report.update(theme=args.theme, wallpaper=args.wallpaper)
    if os.geteuid() == 0:
        errors.append("Run as a normal user")
    if not HOME.is_dir() or HOME == Path("/") or not os.access(HOME, os.W_OK):
        errors.append("HOME must be a writable user directory")
    if not OMARCHY.is_absolute():
        errors.append("OMARCHY_PATH must be absolute")
    if not shutil.which("rsync"):
        errors.append("Install rsync before continuing")
    if (HOME / ".macos-backup").is_symlink():
        errors.append("Backup directory must not be a symlink")
    if args.check or live:
        report["omarchy_version"] = probe("omarchy", "version")
        report["current_theme"] = probe("omarchy", "theme", "current")
        report["session"] = bool(probe("hyprctl", "version"))
        if report["session"]:
            try:
                screens = json.loads(probe("hyprctl", "monitors", "-j"))
                report["monitors"] = [{k: item.get(k) for k in ("name", "width", "height", "scale")}
                                      for item in screens if not item.get("disabled")]
                devices = json.loads(probe("hyprctl", "devices", "-j"))
                keyboards = devices.get("keyboards", [])
                main = next((kb for kb in keyboards if kb.get("main")), keyboards[0] if keyboards else {})
                report["keyboard"] = main.get("layout") or main.get("active_keymap") or ""
            except ERRORS:
                warnings.append("Display or keyboard details unavailable. The existing configuration will be kept.")
    if live:
        if not report["omarchy_version"]:
            errors.append("Omarchy unavailable. Use --files-only to stage files without activating.")
        if not report["session"]:
            (warnings if args.dry_run and not args.check else errors).append(
                "No Hyprland session. Run inside Hyprland or choose --files-only.")
        for tool in ("gsettings", "xdg-mime", "fc-cache", "update-desktop-database"):
            if not shutil.which(tool):
                errors.append(f"Missing required command {tool}")
    if recovering:
        if args.files_only or args.no_packages or args.no_theme or args.wallpaper != "default" or args.theme != "tahoe":
            errors.append("Use recovery with --check or --dry-run only")
        if args.check and not errors:
            try:
                restore(args)
            except ERRORS as exc:
                errors.append(str(exc))
    else:
        if live:
            for resource in ("default/hypr/bootstrap.lua", "default/hypr/toggles.lua", "shell/plugins/menu/MenuModel.js"):
                if not (OMARCHY / resource).is_file():
                    errors.append(f"Missing required Omarchy resource {resource}")
        if args.check or live:
            if shutil.which("pacman"):
                report["missing_packages"] = [name for name in PACKAGES if not probe("pacman", "-Qq", name)]
            elif live:
                errors.append("Package checks require pacman")
            if report["missing_packages"]:
                (errors if live and args.no_packages else warnings).append(
                    "Missing packages: " + ", ".join(report["missing_packages"]))
        try:
            validate(REPO / "home")
            for key in XDG:
                if key == "XDG_STATE_HOME" and args.files_only:
                    continue
                if str(xdg_home(key)) != XDG[key]:
                    warnings.append(f"Using {key} for app resources. Omarchy's Lua modules, themes, hooks and shell use the standard HOME paths.")
            if app_path(CONFIG) != CONFIG and (HOME / app_path(ENTRY)).is_file():
                warnings.append("A separate XDG Hyprland entry point exists. The installer preserves it and integrates with Omarchy's standard ~/.config/hypr entry point only.")
            if app_path(".local/share/tahoe") != ".local/share/tahoe" and (HOME / app_path(".local/share/tahoe/shell/shell.qml")).is_file():
                warnings.append("An existing XDG Tahoe shell overrides the bundled source. It will be preserved.")
            if live:
                session_paths(warnings)
            merged_lua()
            read_shell(HOME / BAR)
            read_shell(OMARCHY / "config/omarchy/shell.json")
            if args.keyboard and not re.fullmatch(r"[a-zA-Z0-9_-]+(?:,[a-zA-Z0-9_-]+)*", args.keyboard):
                raise ValueError("Use a comma-separated list of XKB layout codes")
            if args.scale != "auto" and not 0.25 <= float(args.scale) <= 8:
                raise ValueError("Use a valid monitor scale or auto")
            if not args.no_theme:
                report["background"] = selected_wallpaper(args, report["wallpaper_names"][args.theme])
            if args.scale != "auto" and (HOME / HARDWARE[2]).exists():
                warnings.append("Keeping existing monitors.lua. Scale override skipped.")
            if args.keyboard and (HOME / HARDWARE[0]).exists():
                warnings.append("Keeping existing input.lua. Keyboard override skipped.")
        except ERRORS as exc:
            errors.append(str(exc))
    report["ready"] = not errors
    return report


def install(args):
    report = preflight(args)
    if args.json:
        print(json.dumps(report))
    else:
        print("Target home", HOME)
        if report["omarchy_version"]:
            print("Omarchy", report["omarchy_version"], "in", OMARCHY)
        for issue in report["warnings"]:
            print("Notice:", issue)
        for issue in report["errors"]:
            print("Error:", issue, file=sys.stderr)
    if not report["ready"]:
        raise SystemExit(1)
    if args.check:
        if not args.json:
            print("Compatibility checks passed. No files changed.")
        return
    if args.restore is not None or args.restore_session is not None:
        restore(args)
        return
    light = args.theme == "tahoe-light"
    gtk = "WhiteSur-Dark"
    if light:
        roots = (HOME / ".themes", HOME / app_path(".local/share/themes"), Path("/usr/share/themes"))
        gtk = "WhiteSur-Light" if any((base / "WhiteSur-Light/gtk-3.0/gtk.css").is_file() for base in roots) else "Adwaita"
    state = {"THEME": "Tahoe Light" if light else "Tahoe", "WORKSPACE_LAYOUT": "floating",
             "GTK_THEME": gtk, "ICON_THEME": "WhiteSur", "BACKGROUND": report.get("background")}
    if not args.files_only:
        if not args.no_theme:
            print(f"Theme {state['THEME']}, wallpaper {state['BACKGROUND']}")
    with tempfile.TemporaryDirectory(prefix="tahoe-install-") as temp:
        stage = Path(temp)
        prepare(stage, args)
        if not args.files_only:
            state["BAR_POSITION"] = json.loads((stage / BAR).read_text())["bar"]["position"]
            print(f"Apply floating layout, {state['BAR_POSITION']} bar and Finder association. Restart both shells.")
        if not args.files_only and not args.dry_run and report["missing_packages"]:
            run("omarchy", "pkg", "add", *report["missing_packages"])
            if any(not probe("pacman", "-Qq", pkg) for pkg in report["missing_packages"]):
                raise ValueError("Package installation incomplete")
        backup = install_files(stage, args.dry_run, not args.files_only)
    if not args.files_only and not args.dry_run:
        try:
            if not args.no_theme:
                state["BACKGROUND"] = preserve_selection(backup, state["BACKGROUND"])
            activate(state, args)
        except (Exception, KeyboardInterrupt):
            recovery_hint(backup, True)
            raise


class Options(argparse.ArgumentParser):
    def error(self, message):
        if "--json" in sys.argv:
            report = initial_report()
            report["errors"].append(message)
            print(json.dumps(report))
            raise SystemExit(2)
        super().error(message)


def main():
    mode = sys.argv[1]
    parser = Options(prog=f"./{mode}.sh", allow_abbrev=False)
    parser.add_argument("--dry-run", action="store_true", help="preview without applying")
    if mode == "capture":
        parser.add_argument("--include-wallpaper", action="store_true", help="bundle the current wallpaper")
        capture(parser.parse_args(sys.argv[2:]))
    elif mode == "install":
        parser.add_argument("--check", action="store_true", help="check compatibility without making changes")
        parser.add_argument("--json", action="store_true", help="structured --check output")
        parser.add_argument("--theme", choices=THEMES, default="tahoe")
        parser.add_argument("--wallpaper", default="default", help="default, keep, bundled filename or absolute media path")
        parser.add_argument("--keyboard", help="XKB layout codes if input.lua is absent")
        parser.add_argument("--scale", default="auto", help="fallback scale if monitors.lua is absent")
        parser.add_argument("--no-theme", action="store_true", help="skip theme, wallpaper and GTK preferences")
        parser.add_argument("--no-packages", action="store_true", help="require dependencies to be installed already")
        parser.add_argument("--files-only", action="store_true", help="copy files without packages or session commands")
        recovery = parser.add_mutually_exclusive_group()
        recovery.add_argument("--restore", metavar="BACKUP", help="restore overwritten files without session commands")
        recovery.add_argument("--restore-session", metavar="BACKUP", help="restore files and desktop preferences")
        args = parser.parse_args(sys.argv[2:])
        if args.json and not args.check:
            parser.error("--json requires --check")
        install(args)
    else:
        parser.error("use capture.sh or install.sh")


if __name__ == "__main__":
    try:
        main()
    except ERRORS as exc:
        if "--json" in sys.argv:
            report = initial_report()
            report["errors"].append(str(exc))
            print(json.dumps(report))
            raise SystemExit(1)
        sys.exit(f"Tahoe failed: {exc}")
