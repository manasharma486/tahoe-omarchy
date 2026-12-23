# Tahoe for Omarchy

Tahoe adds a top menu bar, dock, floating windows and Finder to Omarchy.
A separate Quickshell process handles the notch, desktop widgets, window
switcher, Overview and Notification Centre.

## Install or update

From the project checkout or unpacked release, open a terminal in your
Omarchy session as your normal user. Check compatibility first.

```sh
./install.sh --check
./install.sh --dry-run
./install.sh
```

The last command opens the interactive terminal installer. Use
`./install.sh --plain` for numbered prompts. Review the proposed changes
before installing. A session install can change
appearance, file associations and window layout, then restart both shells.
Keep the printed backup path. See [recovery instructions](UPDATE-SAFETY.md)
before attempting to undo an installation.

Switch palettes with `omarchy theme set tahoe-light` for Tahoe Light or
`omarchy theme set tahoe` for dark Tahoe. Reopen apps that kept old colours.
See [appearance and Finder notes](NOTES.md) for details.

## Shortcuts

| Shortcut | Action |
|---|---|
| Super+Space | Search the Omarchy command menu |
| Super+Shift+Space | Search apps, files and actions with Spotlight |
| Super+E | Open Finder |
| Super+Y | Toggle Quick Look for the selected local file or folder |
| Super+Up | Open Overview to browse windows, app groups and workspaces |
| Alt+Tab or Alt+Shift+Tab | Cycle windows, then release Alt to switch |
| Super+D | Toggle maximization. The dock stays visible in Always mode |
| Super+N | Toggle Notification Centre |
| Super+Comma | Open System Settings |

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

When Overview is disabled, Super+Up opens the Spotlight window list.

For Quick Look, select a desktop item while the desktop has focus or select
one item in Finder. Finder keyboard selection requires AT-SPI accessibility
and Python GObject bindings. If selection detection fails, Super+Y previews
your home folder. Right-click a local item and choose **Quick Look** to
pass its path directly.

In Spotlight, try `12 km in mi`, `70 f to c` or `>` for available actions.
With Omarchy clipboard history enabled, `clip ` followed by text searches
previous copies. Clipboard matches may also appear in ordinary searches.

## Desktop widgets and files

- Right-click the desktop and choose **Edit Widgets…** to open the gallery.
  Drag a widget to place it. Right-click a widget for available sizes.
- Ctrl-click or Shift-click unlocked widgets to select several. Drag the
  selection together or right-click a selected widget and choose **Group
  Selected** to keep them together. With the desktop focused, Ctrl+G groups
  selected widgets and Ctrl+Shift+G ungroups them.
- Right-click to **Lock Widget** or **Lock Group**. **Lock All Widgets**
  protects the desktop layout from additions, moves, resizing and removal.
  Unlock the layout before changing individual locks. Controls inside the
  widgets remain usable.
- Choose **Use Stacks** from the desktop menu to group icons by kind or
  modification date. This changes the view and leaves the files in place.

## Weather

Open **System Settings → Weather**. Search for a city, select a result and
click **Apply**, or enter latitude and longitude. Open-Meteo receives city
searches and forecast coordinates. Optional automatic location uses
`ipwho.is` to estimate your location from your IP address. Choose **Clear**
to remove the location and stop automatic forecast updates.

## Sources

- Tahoe Spaces is adapted from Cyperx Spaces 2.2.0. Its licence is in the plugin directory.
- The Apple menu and command menu import Omarchy's packaged `MenuModel.js` at runtime.
- WhiteSur icons by vinceliuice, commit 73d8040da51a9ed74e47c7366e7e9ff437601a5c. See `licenses/`.
- WhiteSur cursors by vinceliuice, commit e190baf618ed95ee217d2fd45589bd309b37672b. See `licenses/`.
- WhiteSur GTK theme by vinceliuice, commit d5782652d412137e26fb8ff55b55a5572e4c6995, prebuilt WhiteSur-Dark release, MIT.
- Inter 4.1 by Rasmus Andersson, SIL OFL 1.1.
- Dock adapted from the Omarchy 4.6.1 dock.
- `search/SpotlightUnits.js` is from lickintosh, GPL-3.0-or-later, header added 2026-12-23. See `licenses/lickintosh-GPL-3.0-LICENSE`.
- Tahoe wallpapers in the theme from https://github.com/LAYTAT/macOS-Wallpapers, resized to 3840x2160.

The [Tahoe shell](shell/DEV.md) includes work derived from lickintosh
(GPL-3.0-or-later). See [NOTICE](shell/NOTICE) and the licences it lists.
