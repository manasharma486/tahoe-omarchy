# Contributing to the Tahoe shell

The Tahoe shell runs alongside Omarchy. Its supervisor is `tahoe-shell`.
Omarchy owns the wallpaper, notification server, lock screen, system tray
and authentication agent. Keep those services single-owner.

## Entry points

- `shell.qml` manages the module list and shell IPC. `core/ModuleSlot.qml`
  loads a feature from `modules/<name>/<file>.qml`. A feature that fails to
  load should report its own error while the other slots continue.
- `settings.qml` and `quicklook.qml` run separately. The command menu and
  Spotlight live in the parent directory.
- Shared services are under `services/`. Use `Theme` for colours and fonts,
  `ShellMotion` for animation timing and `ShellConfig` for preferences.
  Check both Tahoe palettes, reduced motion and small screens.
- Give each layer a distinct `tahoe-` namespace. Coordinate changes to
  layer rules and shortcuts with the Hyprland configuration. Keep
  compositor dispatches separate from untrusted labels and paths.

## Test without modifying a personal desktop

Run repository tests in temporary homes. When testing a visual feature,
use a disposable desktop session with a separate home and runtime
directory. A private preferences directory alone still shares the live
display, IPC services and hardware.

In a test session, run these commands from this directory to exercise a
single module. See `tools/dev` for supported module names.

```sh
tools/dev start desktop
tools/dev status desktop
tools/dev errors desktop
tools/dev stop desktop
```

The helper uses a separate config path and disables automatic QML reloads.
Start the test module again to load edits. For a copy launched through
`tahoe-shell`, set `TAHOE_SHELL_DIR` to its source directory and
`TAHOE_CONFIG_DIR` to a private preferences directory. `TAHOE_ONLY` accepts
a comma-separated list of module names. Keep these overrides consistent
for status, IPC and stop commands.

Never package user state from `shell-config.json`, the `core/` directory
under the preferences directory, runtime files or logs. These can contain
locations, notes, paths and widget layouts. See the
[update and recovery notes](../UPDATE-SAFETY.md) for diagnostics.

## Attribution

This shell includes code derived from lickintosh, licensed under
GPL-3.0-or-later. Retain origin and modification notices when adapting
files. Update [NOTICE](NOTICE) when adding derived work. Preserve the
[GPL text](licenses/LICENSE) and [third-party notices](licenses/THIRD_PARTY_LICENSES/),
including MacShell, OverShifted/LiquidGlass and MacTahoe Liquid KDE.
