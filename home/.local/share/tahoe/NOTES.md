# Appearance and Finder

## Theme changes

The Tahoe GTK hook runs `gtk-apply` for dark Tahoe and Tahoe Light. It
selects WhiteSur icons and cursors, Inter fonts and a matching colour
scheme. Dark mode uses WhiteSur-Dark. Light mode uses WhiteSur-Light when
installed and otherwise falls back to Adwaita.

GTK4 reads CSS overrides even after a theme change. The hook temporarily
parks the installer's WhiteSur-Dark links under
`~/.local/state/tahoe/gtk4-dark/` in light mode. It restores them in dark
mode when their destinations are free. Local overrides can still affect
individual apps. Check those files before changing any links.

The hook can also set the icon theme in an existing Qt engine configuration.
The Omarchy lock screen and login screen are separate from Tahoe's shell.

## Finder

`tahoe-files` launches PCManFM-Qt with the `tahoe` profile. It creates
a private palette and stylesheet for the current mode in a runtime or
cache directory. Reopen Finder after switching themes. A running PCManFM-Qt
process can retain old settings until it exits.

If **Applications** reports a missing menu, check the installed XDG
`menus/` directories for an applications menu. The launcher checks the
session's prefix, LXQt, KDE Frameworks 6 and the unprefixed menu. It sets
a working prefix for Finder only. No system menu edits are required.

Quick Look supports local paths. For example, run
`tahoe-quicklook -- "$HOME"` to preview your home directory. Optional PDF
and media previews use Poppler and FFmpeg.

## Installed assets

These are the standard installation paths.

| What | Where | Upstream | Licence |
|---|---|---|---|
| Inter 4.1 (static `Inter`, `Inter Display`, plus `Inter Variable`) | `~/.local/share/fonts/Inter/` | https://github.com/rsms/inter release v4.1 | SIL OFL 1.1, `LICENSE.txt` beside the fonts |
| WhiteSur-Dark GTK theme | `~/.themes/WhiteSur-Dark/` | https://github.com/vinceliuice/WhiteSur-gtk-theme commit `d5782652d412137e26fb8ff55b55a5572e4c6995`, prebuilt `release/WhiteSur-Dark.tar.xz` | MIT, `COPYING` in the theme directory |
| WhiteSur icons | `~/.local/share/icons/WhiteSur/` | https://github.com/vinceliuice/WhiteSur-icon-theme commit `73d8040da51a9ed74e47c7366e7e9ff437601a5c` | see `licenses/` |
| WhiteSur cursors | `~/.local/share/icons/WhiteSur-cursors/` | https://github.com/vinceliuice/WhiteSur-cursors commit `e190baf618ed95ee217d2fd45589bd309b37672b` | see `licenses/` |
