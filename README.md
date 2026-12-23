# Tahoe for Omarchy

A macOS-inspired desktop for Omarchy, built with Hyprland and Quickshell.
Use Finder to browse files, Spotlight to launch apps and Overview to move
windows between desktops. The terminal installer previews changes and
backs up your settings before it applies them.

[Download the beta](https://github.com/manasharma486/tahoe-omarchy/releases/tag/v0.1.0-beta.1) · [Install](#install) · [Screenshots](#screenshots) · [Keyboard shortcuts](#desktop-controls) · [Recovery](home/.local/share/tahoe/UPDATE-SAFETY.md)

![Tahoe Dark with Finder showing application categories, the menu bar, dock and desktop widgets](docs/screenshots/finder.png)

## Screenshots

These are full-resolution captures of Tahoe running in a separate
1440 × 900 Hyprland session on Omarchy. The demo uses London weather
and a selection of installed apps. Your dock and weather location are yours to choose.

| Tahoe Dark | Tahoe Light |
| --- | --- |
| [![Dark desktop with clock, calendar, weather and media widgets](docs/screenshots/desktop.png)](docs/screenshots/desktop.png) | [![Finder with the light palette and lakeside wallpaper](docs/screenshots/light.png)](docs/screenshots/light.png) |
| **Widget gallery** | **Window overview** |
| [![Widget gallery with clock styles and the layout lock](docs/screenshots/widgets.png)](docs/screenshots/widgets.png) | [![Overview showing Finder and a terminal with live previews](docs/screenshots/overview.png)](docs/screenshots/overview.png) |
| **Spotlight** | **Interactive installer** |
| [![Spotlight finding Firefox in the light palette](docs/screenshots/spotlight.png)](docs/screenshots/spotlight.png) | [![Installer showing compatibility information, setup and recovery](docs/screenshots/installer.png)](docs/screenshots/installer.png) |

## Install

Use an existing Omarchy installation with Lua-based Hyprland configuration.
This beta was tested on Omarchy 4.6.1-1. Save your work before applying
changes, as setup restarts both desktop shells.

Download [tahoe-omarchy.tar.gz](https://github.com/manasharma486/tahoe-omarchy/releases/download/v0.1.0-beta.1/tahoe-omarchy.tar.gz)
and [its checksum](https://github.com/manasharma486/tahoe-omarchy/releases/download/v0.1.0-beta.1/tahoe-omarchy.tar.gz.sha256)
into the same folder. From that folder, run the following as your normal user.

```bash
sha256sum --check tahoe-omarchy.tar.gz.sha256
tar -xzf tahoe-omarchy.tar.gz
cd tahoe-omarchy
./install.sh --check
./install.sh
```

If you already cloned the repository, run the last two commands from the project root.

The wizard checks this machine, then offers **Set up Tahoe** and **Restore
from a backup**. Choose a theme and wallpaper or keep your current theme.
Use the arrow keys and Enter to choose, Esc to go back, and Ctrl+C to
cancel before applying. Use `./install.sh --plain` for numbered prompts.
Review the preview and backup location before choosing **Apply now**.

The default setup uses floating windows, the Tahoe bar and dock, WhiteSur
styling and Finder. It restarts both shells. It keeps local display, input
and keybinding files, merges the autostart entry and preserves existing
Tahoe settings. Files-only setup also works without a running compositor.
Run setup again inside Omarchy to activate those files.

You need Python 3.11 or newer and rsync. Setup uses the Lua compiler
(`luac` from the `lua` package) to validate changes to existing Hyprland
startup files before applying them. It checks for PCManFM-Qt, jq,
fd, Quickshell, file and Omarchy title bars. Install Poppler and FFmpeg
for extra preview formats. Finder's keyboard selection also needs AT-SPI
and Python GObject bindings. Its right-click action works independently.

## Command line

Use `./install.sh --check` to inspect requirements or `./install.sh --dry-run`
to see the changes. Both leave the desktop untouched. Other command-line
installation and recovery options apply immediately unless combined with
`--dry-run`. A bare command requires a terminal.

| Option | Effect |
|---|---|
| `--interactive` or `--tui` | Start the interactive setup and recovery wizard. |
| `--plain` | Use numbered terminal prompts. |
| `--apply` | Apply defaults without entering the wizard. |
| `--dry-run` | Preview changes for the selected installation or recovery options. |
| `--check` | Inspect compatibility, installed packages and active session without changing files. Add `--json` for structured output. |
| `--theme tahoe-light` | Apply the light palette. The dark variant is `tahoe`. |
| `--wallpaper NAME` | Choose `default`, `keep`, a filename bundled with the selected theme or an absolute path to a local image or video. |
| `--scale NUMBER` | Set a fallback scale only when there is no monitors.lua. Omarchy handles scaling by default. |
| `--keyboard LAYOUT` | Set an XKB layout such as `fr` or `us,de` only when there is no input.lua. |
| `--no-theme` | Skip Omarchy theme, background, terminal font, GTK links, GTK preferences and global Qt configuration. Desktop files still apply. |
| `--no-packages` | Require the dependencies to be present already. |
| `--files-only` | Copy files and links without package, desktop or session commands. Run a regular install after login to activate. |
| `--restore PATH` | Restore overwritten files from the backup directory printed by the installer. Combine with `--dry-run` to preview. |
| `--restore-session PATH` | Also restore the previous session preferences and restart the Omarchy shell. Requires a session backup. |

The installer uses your home directory and the installed Omarchy resources
under `$OMARCHY_PATH`. It keeps existing terminal profiles and resolves
dock pins against installed desktop entries. Existing third-party bar
widgets are carried forward when their plugins are installed. Tahoe
launcher shortcuts take precedence while the theme is loaded. The dock
starts in Always mode. Reinstalling keeps the Tahoe bar edge and widget
options, dock preferences, and the Finder profile's folder view and terminal settings.

Omarchy loads its Lua modules, themes, hooks and shell from the standard
paths under your home directory. The installer honors custom XDG roots
within that home for application resources, including Finder, GTK, desktop
entries, icons and fonts. It warns about separate Hyprland entry points or
Tahoe shell overrides and preserves them. The installer cannot back up
app files outside your home. Check the paths with `./install.sh --check`
before installing.

Backups are private directories under `~/.macos-backup/`. Each contains
`files/` and `manifest.json`. Only installer backups from this home are
accepted. Recovery moves unchanged startup files introduced by that install
into the reverse backup, so boot hooks cannot silently reinstall Tahoe.
Both recovery modes park unchanged GTK4 links added by the installer.
Session recovery also parks an unchanged bar file it created and stops
Tahoe when it added the launcher and that launcher is still unmodified.
Other new files and packages remain in place.

Omarchy replaces its current theme directory when themes change. If the
previous wallpaper came from there, the installer saves a copy in the
backup. Keep that backup while the desktop is using its copy. Other local
wallpapers need to remain available for session recovery.
See [AGENTS.md](AGENTS.md) for details and limitations.

## Desktop controls

| Action | How to use it |
|---|---|
| Add or place a widget | Right-click the desktop and choose **Edit Widgets**. Drag from the gallery and release over the placement guide. |
| Move several widgets | Ctrl-click or Shift-click to select, then drag any selected widget. |
| Group or ungroup | Press Ctrl+G or Ctrl+Shift+G with the desktop focused. The selection bar and right-click menu also have these actions. |
| Lock | Right-click a widget or group, or use **Settings → Desktop & Notch → Lock widget layout** for the whole desktop. You can still use the controls inside a locked widget. |
| Change display | Choose **Desktop display** in the same settings page. If a display disconnects, widgets move to an available screen. The gallery lists hidden items when space runs out. |
| Set weather | Right-click the weather widget and choose **Edit Location**. Search for a city, select a result and apply it, or enter coordinates. IP location is optional. |
| Move the bar | Drag the bar to an edge. The workspace list compacts on a short vertical bar. |
| Keep the dock visible | Choose **Settings → Dock → Always**. Super+D maximizes without covering it. True fullscreen can cover it. |
| Preview a file | Super+Y in Finder, Space on a selected desktop file, or Ctrl+Y on a Spotlight file result. |
| Browse windows | Super+Up opens the overview. Choose app groups to see related windows together. |

Weather searches and forecast coordinates go to Open-Meteo. Enabling
automatic location sends an IP lookup to ipwho.is. Clear the location in
Weather settings to stop updates. The installer ships no saved location,
notes, notification history, clipboard data or personal widget layout.

## Window overview

Open Overview with **Super+Up**. Type to filter, navigate with the arrow
keys and press Enter to focus a window. **Ctrl+G** switches between
windows and app groups. Drag a window or group onto a desktop tile, or
use **Ctrl+Enter** and choose a destination. **Ctrl+Z** undoes the last
move while Overview is open. Esc cancels an action, clears the filter
or closes Overview.

Window previews use isolated window captures and stop when Overview
closes. No previews are written to disk. Use **Settings → Desktop & Notch
→ Window overview** to disable previews or live updates. Apps without a
usable preview show an icon.

## Appearance

The installer starts with dark Tahoe. Use `omarchy theme set tahoe-light`
for the light palette and lakeside wallpaper, or `omarchy theme set tahoe`
to return. Light mode uses WhiteSur-Light if installed and Adwaita otherwise.
The hook temporarily moves the installer's dark GTK4 links to
`~/.local/state/tahoe/gtk4-dark/` and restores them in dark Tahoe. Existing
custom GTK3 CSS and non-Tahoe GTK4 overrides can still affect individual
apps. Reopen those apps after switching.

## Check the desktop

```bash
tahoe-shell status
tahoe-doctor --no-repair
hyprctl configerrors
```

Super+Space opens the command menu, Super+Shift+Space opens Spotlight,
Super+E opens Finder, Super+N opens notifications and Super+Comma opens
settings. Alt+Tab switches windows.

## Refresh the snapshot

```bash
./capture.sh --dry-run
./capture.sh
git status --short
git diff --stat
```

Capture replaces the repository's `home/` and `state.env` after checking a
staged copy. The default wallpaper is the first Tahoe image. Use
`./capture.sh --include-wallpaper` only when you want to distribute the
current image or video and have permission to share it. The media file is
copied as-is, including any embedded metadata. Review new files and the
diff for private data before publishing.

Run `/usr/bin/python3 -B tests/test_snapshot.py` for isolated capture, copy
and restore tests. See [the desktop notes](home/.local/share/tahoe/README.md)
and bundled licences for credits, including WhiteSur by vinceliuice, Inter
by Rasmus Andersson, Cyperx Spaces and the Quickshell components.

## Contributors

[Tahoe for Omarchy](https://github.com/manasharma486/tahoe-omarchy) is maintained by
[MadN](https://github.com/manasharma486). Two AI coding assistants contributed to the implementation.

- [OpenAI Codex](https://github.com/codex) worked on desktop integration, installer recovery, regression tests, release packaging and the screenshot gallery.
- [Anthropic Claude](https://github.com/claude) worked on widget placement, the menu bar, the application launcher, window overview and installer flow.

### Upstream projects

The desktop builds on Omarchy, Hyprland, Quickshell and PCManFM-Qt.
See the [desktop credits](home/.local/share/tahoe/README.md), [shell notices](home/.local/share/tahoe/shell/NOTICE)
and [bundled licences](home/.local/share/tahoe/licenses/) for the work from lickintosh,
WhiteSur, Cyperx Spaces, Inter and other upstream projects. The bundled components
retain their own licences. Tahoe for Omarchy is an independent community project.

## Run the regression tests

Run these from the source tree or the extracted archive as a normal user.
The desktop tests use temporary profiles, headless Sway displays and
synthetic windows. They need Quickshell, Sway, grim, wtype, Lua, Node.js
and the installed Omarchy shell. Tests with unavailable prerequisites may
skip. Check the count in the test report.

```sh
/usr/bin/python3 -B -m unittest discover -s tests
node tests/test_widget_geometry.js
node home/.local/share/tahoe/shell/modules/overview/tests/run.js
```

## Build a portable release

Use a clean capture with the bundled wallpapers. Run the following from
the repository root with Python 3.11 or newer.

```bash
./release.py --check
./release.py
./release.py --verify dist/tahoe-omarchy.tar.gz
```

The archive contains a single `tahoe-omarchy/` directory with the desktop,
installer, documentation, screenshots, bundled licences, tests and a file manifest.
Extract it with `tar -xzf dist/tahoe-omarchy.tar.gz`. From the extracted
directory run `./install.sh --check` before installing. Verification checks
the archive against the current source tree. Review assets, metadata and
the diff for private information before distributing it.
