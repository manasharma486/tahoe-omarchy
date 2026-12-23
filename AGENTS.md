# Working on the Tahoe desktop

This repository is a portable snapshot for Omarchy with Hyprland and
Quickshell. The live desktop lives under the user's home directory. Editing
the snapshot does not update the live desktop. Capture replaces the
snapshot, so preserve any repository-only edits before capturing.

## Applying the desktop

1. Read `README.md` and `state.env`. Compare `omarchy version` with
   `CAPTURED_OMARCHY`. Confirm `hyprctl version` works in the intended
   session. Inspect the current user's configuration before replacing it.
2. Run `./install.sh --check` and `./install.sh --dry-run` with the intended options. Review changed
   files and implications with the user if an overwrite is outside the
   authorization they gave. Run as the normal user. The package manager
   handles its own privilege prompt.
3. Run `./install.sh` with the selected options. Record the printed backup
   path. If running outside a session, use `--files-only` and state clearly
   that live activation and checks remain pending.
4. Check the running desktop. Report what passed, what failed and anything
   you could not exercise. A fixture test alone cannot prove that a new
   Omarchy installation works.

Keep `/usr/share/omarchy/` read-only. Avoid `omarchy refresh hyprland`,
`omarchy refresh shell` and `omarchy reinstall configs`. They replace
user configuration. Reapply the snapshot after reviewing the preview if
an update removed the Tahoe integration.

## What the installer changes

The entry points delegate to `snapshot.py` using system Python 3. The
installer stages a copy, expands Finder and launcher home paths, merges
the Tahoe autostart entry and copies verified files with rsync. It keeps
existing regular GTK4 overrides, replaces GTK4 symlinks with backed-up
links to WhiteSur and preserves existing Tahoe preferences. The top bar
uses the eight `madn.*` plugins across the menu bar and dock plus the
plugin manager. Existing enabled HEY and Voxtype entries are retained
when their corresponding plugins are installed.

The installer reads `$HOME` and `$OMARCHY_PATH` at runtime. Capture generates
a neutral Omarchy Lua entry point and blank input, display and bindings
overrides. Installation preserves target keyboard shortcuts, displays,
input and terminal profiles. It injects Tahoe's hooks around the existing
Omarchy toggles if needed. Custom entry points missing the Omarchy Lua
anchors require manual integration. Merging an existing Lua entry point
or autostart file requires `luac` from the Arch `lua` package. The installer
parses proposed changes without executing the files. A top-level return
at the end of a custom file may require manual integration.
`--scale` and `--keyboard` only seed
missing files. The dock uses the target's installed desktop IDs and
preserves available third-party widgets. The `madn.*` identifiers are
stable plugin IDs and remain the same across user accounts. Null dock,
bar layout and plugin list sections in shell.json use defaults. Fix any
invalid non-null sections reported by the preflight before installing.

Use `./install.sh --check --json` with the intended flags for diagnostics.
It reports active monitor scale, keyboard layout, missing packages, the
available wallpaper filenames and compatibility errors without creating a
backup or touching the desktop. The installer requires Python 3.11+,
rsync and the Lua-based Omarchy desktop. Optional PCManFM-Qt selection
support uses python-gobject and at-spi2-core.

A session installation configures the Finder MIME association, floating
workspaces and a visible top bar. Unless `--no-theme` was supplied, it
applies the selected Tahoe variant, wallpaper, GTK appearance and button
layout. The terminal font and cursor size remain local preferences. It then reloads Hyprland and restarts
Omarchy and Tahoe. Startup and post-update hooks invoke `tahoe-doctor`.

## Verification and troubleshooting

```bash
hyprctl configerrors
hyprctl plugin list
hyprctl getoption plugin:hyprbars:bar_height
hyprctl getoption decoration:rounding
omarchy bar position
omarchy plugin list | grep '^madn'
omarchy hyprland workspace layout default
tahoe-shell status
tahoe-doctor --no-repair
```

Expect no Hyprland errors, hyprbars, 30 px title bars, rounding 12, a top
bar, all eight enabled Tahoe plugins and floating workspaces. Tahoe IPC
should respond and all enabled modules should be loaded. Check desktop,
notch, switcher, notification centre and overview separately. Verify the
bar, dock and window buttons visually, then test the shortcuts in README.

- For missing widgets or a failed module, inspect `tahoe-shell log 100`,
  `~/.local/state/tahoe/doctor.log` and the Omarchy shell user journal.
  Compare imports with the installed shell's API. Use `tahoe-shell restart`
  to apply new Quickshell code. Running `tahoe-doctor` without
  `--no-repair` can restore autostart and restart the shell.
- If the bar is hidden, check the `bar-off` flag. On this Omarchy version,
  `omarchy toggle bar off` disables hiding. Check the target version first.
- For a missing title bar, confirm the title bar package, floating layout
  and the two `hypr.tahoe` calls in `~/.config/hypr/hyprland.lua`.
- For Finder or Spotlight, check `tahoe-files`, `desktop-search` and the
  PCManFM-Qt profile under `~/.config/pcmanfm-qt/tahoe/`. The GTK hook
  runs `~/.local/share/tahoe/gtk-apply` for the active Tahoe variant only.
  Light Tahoe uses WhiteSur-Light or Adwaita and parks installer-owned
  GTK4 links until dark Tahoe returns. Keep personal GTK3 CSS out of capture.

## Recovery

Use the exact private backup directory printed by the installer. Review
`manifest.json` and its `added` list. The installer saves pre-existing
files and links under `files/` before copying. Recovery checks the format,
original home, inventory, file checksums, permissions and symlink targets.
This detects accidental changes. Only use your own trusted backups.
Directories from manual captures or older releases are rejected.

```bash
./install.sh --restore "$backup" --dry-run
./install.sh --restore "$backup"
```

Omarchy's bootstrap and theme scripts use fixed paths under `$HOME`.
Keep those integrations in place when testing alternate XDG directories.
For a temporary home, set `XDG_CONFIG_HOME`, `XDG_DATA_HOME` and
`XDG_STATE_HOME` inside it or unset them. The backup records app paths
relative to the installation home. File recovery uses that inventory
regardless of the caller's XDG variables. Session recovery also reapplies
the saved XDG roots to its own subprocesses. Session backups record the
actual paths behind in-home terminal directory links. External targets
are skipped with a warning. Use `--restore "$backup" --check` to detect
blocked destinations without writing files.

The file restore takes another backup and runs no session commands. To
also restore session preferences, choose the following instead, while
logged into Hyprland. It requires a backup made during a session install.

```bash
./install.sh --restore-session "$backup" --dry-run
./install.sh --restore-session "$backup"
```

Session recovery restores the previous theme, wallpaper path, monospace
font, GTK preferences, workspace default, bar visibility and directory
association, then reloads Hyprland, restarts Omarchy and checks the settings.
It needs the previous theme, fonts, apps and any external wallpaper.
The installer backs up a wallpaper under Omarchy's temporary current
theme directory before a theme swap. Keep this backup when using
`--wallpaper keep` or recovery if the selected image points inside it.
File recovery remains available if an external wallpaper is missing. An absent default file association may require
manual review if desktop fallback rules have changed.

Recovery moves unchanged, newly introduced doctor hooks, Hyprland entry
point and autostart file into the reverse backup. Both recovery modes
also park unchanged WhiteSur GTK4 links created by this install. Edited
startup files and links with a different target stay in
place. Review the inventory and any warnings about edited startup files
before logging back in. Session recovery also parks a previously absent
bar config if unchanged and stops Tahoe when its unchanged launcher
was introduced by this installation. Newly installed packages and other
new files remain. Use `tahoe-shell stop` to stop it manually. Application
side effects of Omarchy theme hooks are outside the file snapshot.

## Updating the repository

- `./capture.sh --dry-run` validates a temporary copy. `./capture.sh`
  replaces `home/` and `state.env`. The live wallpaper requires explicit
  `--include-wallpaper`. A missing or unsupported selection falls back
  to the bundled first Tahoe image.
- `PATHS` and `LAUNCHERS` in `snapshot.py` define the inputs. Review any
  new path for personal data before adding it. The shell source under
  `.local/share/tahoe/`, launchers, plugin source, desktop entries,
  GTK/Qt assets and hooks travel together. The installer expands
  `@TAHOE_HOME@` templates. The bar and shell settings use portable
  defaults. Never package live notes, alarms, location settings,
  notification history, GTK bookmarks, credentials or generated caches.
- Keep source hardware, custom bindings, global Qt settings, terminal profiles,
  shell dotfiles and machine package inventories out of the distribution.
  Use plain `./capture.sh` for a portable snapshot with bundled scenery.
- Run `/usr/bin/python3 -B tests/test_snapshot.py`, inspect the preview,
  review tracked and untracked files and check for private data before
  sharing. The credential check in capture is a heuristic. Commit or push
  only when requested.


## Release checks

Run `./release.py --check` after a default capture. Then run `./release.py`
and `./release.py --verify dist/tahoe-omarchy.tar.gz`. The release builder
uses an explicit allowlist and a deterministic tar stream. It validates
the generated portable templates, rejects unexpected files under `home/`
and checks relative symlinks before building. The top-level release files
include the installer, TUI, scripts, docs, licences and test sources.
Personal extras, package inventories, backups and Git history stay out.
`MANIFEST.json` records content hashes, executable modes and link targets.
Verify against a trusted copy of the same source revision. Secret detection
is heuristic and does not cover metadata embedded in media.
