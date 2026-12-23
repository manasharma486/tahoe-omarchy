# Updating and recovering Tahoe

## Before a change

Keep a copy of any local edits, including settings and plugin changes. Use
the installer from a trusted checkout or unpacked release. Run
`./install.sh --check` to check dependencies and the session, then
`./install.sh --dry-run` to preview changes. In a terminal, `./install.sh`
opens guided setup and recovery. Save the exact backup path it prints.

## After an Omarchy update

Run these checks from the affected session before replacing configuration.

```sh
tahoe-doctor --no-repair
tahoe-shell status
tahoe-shell ipc shell modules
hyprctl configerrors
```

- **Missing menu or dock** — Check the Omarchy bar configuration and enabled
  plugins. The Apple menu and command palette import Omarchy's packaged
  `MenuModel.js`. The installer adjusts those static imports for a custom
  Omarchy path. Check compatibility again if the installation moved.
- **Missing shell features** — Inspect the module states and
  `tahoe-shell log 80`. Check whether the affected module is enabled.
  A disabled or failed module does not imply a broken desktop installation.
- **Shortcuts or startup stopped working** — Compare the active Hyprland Lua
  configuration with the installer preview. Check the Tahoe hooks and
  `tahoe-shell start` autostart entry before merging changes.
- **Incorrect colours** — See [appearance notes](NOTES.md).

Avoid wholesale configuration resets. Logs and screenshots may include
private window titles, paths or notifications. Redact them before sharing.

## Restore a backup

Use a completed backup from this home directory, under `~/.macos-backup/`.
The installer checks its manifest and saved files. Replace the example path
below with the exact backup directory and review the preview first.

```sh
backup="$HOME/.macos-backup/REPLACE_WITH_BACKUP_NAME"
./install.sh --check --restore "$backup"
./install.sh --dry-run --restore "$backup"
```

Choose **one** recovery mode.

- `./install.sh --restore "$backup"` restores overwritten files without
  applying desktop session preferences.
- `./install.sh --restore-session "$backup"` also restores saved theme,
  wallpaper, layout, font, bar, GTK and file association preferences. Use
  an active Omarchy session and a backup containing session preferences.
  Preview with `./install.sh --dry-run --restore-session "$backup"`. Save
  work first because session recovery can restart the shell. If the
  previous external wallpaper is missing, use file recovery instead.
  If your wallpaper came from Omarchy's current theme folder, the installer
  keeps a copy in the private backup. Keep it while the image is in use.

Recovery backs up affected files in turn. It can park unchanged startup
files introduced by the installation and unchanged GTK4 links it created.
Session recovery parks a bar file created by setup if it is unchanged
and stops the Tahoe shell if setup added its still-unmodified launcher.
Other new files and installed packages remain.
