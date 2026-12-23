.pragma library

// Menu definitions for the Tahoe menu bar.
//
// menusFor(appId, name, hasWindow) returns the whole bar for one app:
//   [{ title, items: [item, ...] }, ...] 
//
// Items are built with four helpers:
//   run(label, command, hint)  a fixed shell command; works without a window
//   win(label, command, hint)  the same, but acts on the focused window
//   key(label, chord, hint)    sends a shortcut to the focused window. The hint
//                              is drawn from the chord unless one is given.
//   SEP                        a separator line
//
// Chords are "ctrl+shift+t": modifiers, then one xkb key name (t, 0, equal,
// minus, comma, Return, Left, F5, Page_Down ...). Commands are fixed strings
// from this file only; nothing here is built from window titles or app ids.

var SEP = { sep: true }

function run(label, command, hint) { return { label: label, command: command, hint: hint || "" } }
function win(label, command, hint) { return { label: label, command: command, hint: hint || "", needsWindow: true } }
function key(label, chord, hint) { return { label: label, chord: chord, hint: hint || hintFor(chord), needsWindow: true } }

// ---------------------------------------------------------------- shortcuts

var MOD_SIGNS = [["ctrl", "⌃"], ["alt", "⌥"], ["shift", "⇧"], ["super", "⌘"]]
var KEY_SIGNS = {
  "Return": "↩", "Left": "←", "Right": "→", "Up": "↑", "Down": "↓", "Tab": "⇥",
  "Delete": "⌦", "BackSpace": "⌫", "Escape": "⎋", "Home": "↖", "End": "↘",
  "Page_Up": "⇞", "Page_Down": "⇟", "space": "Space", "comma": ",", "period": ".",
  "equal": "+", "minus": "−", "grave": "`", "slash": "/", "bracketleft": "[", "bracketright": "]"
}

// "ctrl+shift+t" -> { mods: "CTRL SHIFT", key: "T" }, or null when malformed.
function parseChord(chord) {
  var parts = String(chord || "").split("+")
  var name = parts.pop()
  if (!/^[A-Za-z0-9_]+$/.test(name)) return null
  var mods = []
  for (var i = 0; i < parts.length; i++) {
    var mod = parts[i].toLowerCase()
    if (["ctrl", "alt", "shift", "super"].indexOf(mod) < 0) return null
    mods.push(mod.toUpperCase())
  }
  return { mods: mods.join(" "), key: name.length === 1 ? name.toUpperCase() : name }
}

// "ctrl+shift+t" -> "⌃⇧T"
function hintFor(chord) {
  var parsed = parseChord(chord)
  if (!parsed) return ""
  var out = ""
  for (var i = 0; i < MOD_SIGNS.length; i++)
    if (parsed.mods.indexOf(MOD_SIGNS[i][0].toUpperCase()) >= 0) out += MOD_SIGNS[i][1]
  return out + (KEY_SIGNS[parsed.key] || parsed.key)
}

// --------------------------------------------------------------- app naming

var TERMINALS = ["ghostty", "foot", "footclient", "alacritty", "kitty"]
var BROWSERS = ["firefox", "firefox-developer-edition", "librewolf", "zen", "chromium", "google-chrome", "brave-browser", "brave"]
var EDITORS = ["omawrite", "plain", "code", "code-oss", "codium", "vscode"]
var CODE = ["code", "code-oss", "codium", "vscode"]

var NAMES = {
  "pcmanfm-qt": "Finder", "folio": "Files", "ghostty": "Terminal", "foot": "Terminal", "footclient": "Terminal",
  "alacritty": "Terminal", "kitty": "Terminal", "firefox": "Firefox", "chromium": "Chromium",
  "google-chrome": "Chrome", "brave-browser": "Brave", "brave": "Brave", "omawrite": "TextEdit",
  "plain": "Plain", "code": "Code", "code-oss": "Code", "vscode": "Code", "codium": "VSCodium",
  "omaview": "Preview", "omacalc": "Calculator", "omacut": "Omacut", "omasnap": "Screenshot",
  "monologue": "Monologue", "hype": "Hype", "signed": "Signed", "mpv": "mpv", "obsidian": "Obsidian",
  "signal": "Signal", "zoom": "Zoom", "studio": "OBS", "papers": "Preview", "kdenlive": "Kdenlive",
  "pinta": "Pinta", "xournalpp": "Xournal++", "dbeaver": "DBeaver", "localsend": "LocalSend",
  "moonlight": "Moonlight", "diskutility": "Disk Utility", "aether": "Aether", "spotify": "Spotify",
  "discord": "Discord", "steam": "Steam", "gimp": "GIMP", "inkscape": "Inkscape", "typora": "Typora",
  "1password": "1Password", "nautilus": "Files", "imv": "Preview", "btop": "Activity Monitor"
}
var WEB_NAMES = {
  "chatgpt": "ChatGPT", "youtube": "YouTube", "github": "GitHub", "whatsapp": "WhatsApp", "x": "X",
  "grok": "Grok", "monkeytype": "Monkeytype", "hey": "HEY", "basecamp": "Basecamp", "claude": "Claude",
  "google": "Google", "figma": "Figma", "discord": "Discord", "zoom": "Zoom"
}

// The last dot-separated part of an app id, lowercased: com.mitchellh.ghostty -> ghostty.
function shortId(appId) {
  var id = String(appId || "").toLowerCase()
  if (id.indexOf(" ") >= 0 || id.indexOf("/") >= 0) return id
  var parts = id.split(".")
  var last = parts.pop()
  // org.gnome.Papers-previewer and friends keep their last part; "desktop" is never the app.
  return last === "desktop" && parts.length ? parts.pop() : last
}

// Web apps installed from Chromium report chrome-<host>__<path>-<profile>.
function webAppHost(appId) {
  var match = /^(?:chrome|chromium|brave|msedge)-([a-z0-9.-]+)__/i.exec(String(appId || ""))
  return match ? match[1].toLowerCase() : ""
}

function capitalize(text) { return text ? text.charAt(0).toUpperCase() + text.slice(1) : "" }

function kindOf(appId) {
  if (!appId) return "finder"
  if (webAppHost(appId)) return "webapp"
  var id = shortId(appId)
  if (id === "pcmanfm-qt") return "finder"
  if (TERMINALS.indexOf(id) >= 0) return "terminal"
  if (BROWSERS.indexOf(id) >= 0) return "browser"
  if (EDITORS.indexOf(id) >= 0) return "editor"
  return "generic"
}

// The bold name in the bar. entryName is the desktop entry's name, when the
// caller found one; it is display text only.
function prettyName(appId, entryName) {
  if (!appId) return "Finder"
  var host = webAppHost(appId)
  if (host) {
    var labels = host.replace(/^(www|web|app|mail)\./, "").split(".")
    var site = labels.length > 1 ? labels[labels.length - 2] : labels[0]
    return WEB_NAMES[site] || capitalize(site)
  }
  var id = shortId(appId)
  if (NAMES[id]) return NAMES[id]
  var named = String(entryName || "").replace(/\s+/g, " ").trim()
  if (named) return named
  return capitalize(id.replace(/[-_]+/g, " "))
}

// ------------------------------------------------------------ shared pieces

var FULLSCREEN = "hyprctl dispatch 'hl.dsp.window.fullscreen({ mode = \"fullscreen\", action = \"toggle\" })'"
var MAXIMIZE = "hyprctl dispatch 'hl.dsp.window.fullscreen({ mode = \"maximized\", action = \"toggle\" })'"
var MANUAL = "xdg-open https://learn.omacom.io/2/the-omarchy-manual"

// The bold app menu. extra is a list of items shown above the standard ones.
function appMenu(name, extra) {
  var items = (extra && extra.length ? extra.concat([SEP]) : []).concat([
    run("System Settings…", "tahoe-shell settings", "⌘,"),
    run("Omarchy Menu…", "tahoe-menu", "⌘Space"),
    run("Spotlight Search…", "desktop-search", "⇧⌘Space"),
    run("Show All Windows", "tahoe-shell ipc overview toggle || desktop-search windows", "⌘↑"),
    SEP,
    win("Hide " + name, "omarchy-hyprland-window-minimize", "⌘M"),
    win("Quit " + name, "@close", "⌘Q")
  ])
  return { title: name, bold: true, items: items }
}

function windowMenu(extra) {
  var items = [
    win("Minimize", "omarchy-hyprland-window-minimize", "⌘M"),
    win("Zoom", MAXIMIZE, "⌘D"),
    win("Tile Window", "omarchy-hyprland-window-tile", "⌘T"),
    win("Enter Full Screen", FULLSCREEN, "⌘F")
  ]
  if (extra && extra.length) items = items.concat([SEP], extra)
  return { title: "Window", items: items.concat([
    SEP,
    run("Show All Windows", "tahoe-shell ipc overview toggle || desktop-search windows", "⌘↑"),
    win("Close Window", "@close", "⌘W")
  ]) }
}

function helpMenu(extra) {
  var items = [
    run("Keybindings", "omarchy menu keybindings", "⌘/"),
    run("Omarchy Manual", MANUAL)
  ]
  if (extra && extra.length) items = items.concat([SEP], extra)
  return { title: "Help", items: items }
}

function newThings() {
  return [
    run("New Finder Window", "tahoe-files", "⌘E"),
    run("New Terminal Window", "omarchy-launch-terminal", "⌘↩"),
    run("New Text Document", "omarchy-launch-editor", "⇧⌘W")
  ]
}

// Ctrl-based editing shared by GTK, Qt, Electron and browser windows.
function editMenu(extra) {
  var items = [
    key("Undo", "ctrl+z"),
    key("Redo", "ctrl+shift+z"),
    SEP,
    key("Cut", "ctrl+x"),
    key("Copy", "ctrl+c"),
    key("Paste", "ctrl+v"),
    key("Select All", "ctrl+a"),
    SEP,
    key("Find…", "ctrl+f")
  ]
  if (extra && extra.length) items = items.concat(extra)
  return { title: "Edit", items: items.concat([SEP, run("Show Clipboard", "omarchy menu clipboard", "⌃⌘V")]) }
}

function zoomItems() {
  return [
    key("Zoom In", "ctrl+equal"),
    key("Zoom Out", "ctrl+minus"),
    key("Actual Size", "ctrl+0")
  ]
}

// --------------------------------------------------------------- Finder

function finderMenus(name, hasWindow) {
  return [
    appMenu(name, [run("Take Screenshot", "omarchy capture screenshot", "Print")]),
    { title: "File", items: newThings().concat([
      SEP,
      key("New Tab", "ctrl+t"),
      key("New Folder", "ctrl+shift+n"),
      SEP,
      key("Rename", "F2"),
      run("Quick Look…", "tahoe-quicklook", "⌘Y"),
      key("Get Info", "alt+Return"),
      key("Move to Trash", "Delete"),
      SEP,
      key("Close Tab", "ctrl+w"),
      win("Close Window", "@close", "⌘W")
    ]) },
    { title: "Edit", items: [
      key("Cut", "ctrl+x"),
      key("Copy", "ctrl+c"),
      key("Paste", "ctrl+v"),
      key("Select All", "ctrl+a"),
      key("Invert Selection", "ctrl+shift+a"),
      SEP,
      key("Filter…", "ctrl+i"),
      SEP,
      run("Show Clipboard", "omarchy menu clipboard", "⌃⌘V")
    ] },
    { title: "View", items: [
      key("as Icons", "ctrl+shift+1"),
      key("as Thumbnails", "ctrl+shift+2"),
      key("as Compact List", "ctrl+shift+3"),
      key("as Detailed List", "ctrl+shift+4"),
      SEP,
      key("Show Hidden Files", "ctrl+h"),
      key("Edit Location", "ctrl+l"),
      key("Reload", "F5"),
      SEP,
      win("Enter Full Screen", FULLSCREEN, "⌘F")
    ] },
    { title: "Go", items: [
      key("Back", "alt+Left"),
      key("Forward", "alt+Right"),
      key("Enclosing Folder", "alt+Up"),
      SEP,
      run("Home", "tahoe-files", "⇧⌘H"),
      run("Downloads", "tahoe-files --place DOWNLOAD", "⇧⌘D"),
      run("Documents", "tahoe-files --place DOCUMENTS"),
      run("Pictures", "tahoe-files --place PICTURES"),
      SEP,
      run("Trash", "tahoe-files trash:///")
    ] },
    windowMenu([key("Show Next Tab", "ctrl+Tab"), key("Show Previous Tab", "ctrl+shift+Tab")]),
    helpMenu()
  ]
}

// ------------------------------------------------------------- terminals

// Only Ghostty has tabs and splits of its own. The others get what they
// share: clipboard and font size. Kitty takes Shift for its font keys.
function terminalMenus(name, id) {
  var ghostty = id === "ghostty"
  var kitty = id === "kitty"
  var shell = ghostty ? [
    key("New Window", "ctrl+shift+n"),
    key("New Tab", "ctrl+shift+t"),
    SEP,
    key("Split Right", "ctrl+shift+o"),
    key("Split Down", "ctrl+shift+e"),
    SEP,
    key("Close Tab", "ctrl+shift+w")
  ] : [
    run("New Window", "omarchy-launch-terminal", "⌘↩")
  ]
  var view = ghostty ? [
    key("Bigger", "ctrl+equal"),
    key("Smaller", "ctrl+minus"),
    key("Default Font Size", "ctrl+0"),
    SEP,
    key("Command Palette", "ctrl+shift+p"),
    key("Zoom Split", "ctrl+shift+Return")
  ] : kitty ? [
    key("Bigger", "ctrl+shift+equal"),
    key("Smaller", "ctrl+shift+minus"),
    key("Default Font Size", "ctrl+shift+BackSpace")
  ] : [
    key("Bigger", "ctrl+equal"),
    key("Smaller", "ctrl+minus"),
    key("Default Font Size", "ctrl+0")
  ]
  var edit = [
    key("Copy", "ctrl+shift+c"),
    key("Paste", "ctrl+shift+v")
  ]
  if (ghostty) edit = edit.concat([key("Select All", "ctrl+shift+a"), SEP, key("Find…", "ctrl+shift+f")])
  return [
    appMenu(name, ghostty ? [key("Settings…", "ctrl+comma"), key("Reload Configuration", "ctrl+shift+comma")] : []),
    { title: "Shell", items: shell.concat([win("Close Window", "@close", "⌘W")]) },
    { title: "Edit", items: edit.concat([SEP, run("Show Clipboard", "omarchy menu clipboard", "⌃⌘V")]) },
    { title: "View", items: view.concat([SEP, win("Enter Full Screen", FULLSCREEN, "⌘F")]) },
    windowMenu(ghostty ? [key("Show Next Tab", "ctrl+Tab"), key("Show Previous Tab", "ctrl+shift+Tab")] : []),
    helpMenu()
  ]
}

// -------------------------------------------------------------- browsers

function browserMenus(name, id) {
  var firefox = id.indexOf("firefox") === 0 || id === "librewolf" || id === "zen"
  return [
    appMenu(name),
    { title: "File", items: [
      key("New Tab", "ctrl+t"),
      key("New Window", "ctrl+n"),
      firefox ? key("New Private Window", "ctrl+shift+p") : key("New Incognito Window", "ctrl+shift+n"),
      SEP,
      key("Open Location…", "ctrl+l"),
      key("Open File…", "ctrl+o"),
      SEP,
      key("Save Page As…", "ctrl+s"),
      key("Print…", "ctrl+p"),
      SEP,
      key("Close Tab", "ctrl+w"),
      win("Close Window", "@close", "⌘W")
    ] },
    editMenu(),
    { title: "View", items: [
      key("Reload", "ctrl+r"),
      key("Reload Ignoring Cache", "ctrl+shift+r"),
      SEP
    ].concat(zoomItems(), [
      SEP,
      key("Page Source", "ctrl+u"),
      key("Developer Tools", "ctrl+shift+i"),
      SEP,
      win("Enter Full Screen", FULLSCREEN, "⌘F")
    ]) },
    { title: "History", items: [
      key("Back", "alt+Left"),
      key("Forward", "alt+Right"),
      key("Home", "alt+Home"),
      SEP,
      key("Reopen Closed Tab", "ctrl+shift+t"),
      key("Show History", "ctrl+h"),
      key("Downloads", firefox ? "ctrl+shift+y" : "ctrl+j")
    ] },
    { title: "Bookmarks", items: [
      key("Bookmark This Tab…", "ctrl+d"),
      key("Show Bookmarks", "ctrl+shift+o"),
      key("Toggle Bookmarks Bar", "ctrl+shift+b")
    ] },
    windowMenu([key("Show Next Tab", "ctrl+Tab"), key("Show Previous Tab", "ctrl+shift+Tab")]),
    helpMenu()
  ]
}

// Chromium web apps: one page in its own window, so no tabs or bookmarks.
function webAppMenus(name) {
  return [
    appMenu(name),
    { title: "File", items: [
      key("Print…", "ctrl+p"),
      SEP,
      win("Close Window", "@close", "⌘W")
    ] },
    editMenu(),
    { title: "View", items: [
      key("Reload", "ctrl+r"),
      SEP
    ].concat(zoomItems(), [
      SEP,
      win("Enter Full Screen", FULLSCREEN, "⌘F")
    ]) },
    { title: "History", items: [
      key("Back", "alt+Left"),
      key("Forward", "alt+Right")
    ] },
    windowMenu(),
    helpMenu()
  ]
}

// ---------------------------------------------------------- text editors

function editorMenus(name, id) {
  var code = CODE.indexOf(id) >= 0
  var file = [
    key(code ? "New File" : "New", "ctrl+n"),
    code ? key("New Window", "ctrl+shift+n") : run("New Window", "omarchy-launch-editor", "⇧⌘W"),
    SEP,
    key("Open…", "ctrl+o"),
    SEP,
    key("Save", "ctrl+s"),
    key("Save As…", "ctrl+shift+s"),
    SEP
  ]
  if (code) file.push(key("Close Editor", "ctrl+w"))
  file.push(win("Close Window", "@close", "⌘W"))

  var menus = [
    appMenu(name, code ? [key("Settings…", "ctrl+comma")] : []),
    { title: "File", items: file },
    editMenu(code ? [key("Replace…", "ctrl+h"), key("Find in Files…", "ctrl+shift+f")] : []),
    { title: "View", items: (code ? [
      key("Command Palette…", "ctrl+shift+p"),
      key("Toggle Sidebar", "ctrl+b"),
      key("Explorer", "ctrl+shift+e"),
      key("Terminal", "ctrl+grave"),
      SEP
    ] : []).concat(zoomItems(), [
      SEP,
      win("Enter Full Screen", FULLSCREEN, "⌘F")
    ]) }
  ]
  if (code) menus.push({ title: "Go", items: [
    key("Go to File…", "ctrl+p"),
    key("Go to Line…", "ctrl+g"),
    key("Go to Symbol…", "ctrl+shift+o"),
    SEP,
    key("Next Editor", "ctrl+Page_Down"),
    key("Previous Editor", "ctrl+Page_Up")
  ] })
  return menus.concat([windowMenu(), helpMenu()])
}

// --------------------------------------------------------------- fallback

function genericMenus(name) {
  return [
    appMenu(name),
    { title: "File", items: [
      key("New", "ctrl+n"),
      key("Open…", "ctrl+o"),
      SEP,
      key("Save", "ctrl+s"),
      key("Print…", "ctrl+p"),
      SEP,
      win("Close Window", "@close", "⌘W")
    ] },
    editMenu(),
    { title: "View", items: zoomItems().concat([
      SEP,
      win("Enter Full Screen", FULLSCREEN, "⌘F")
    ]) },
    windowMenu(),
    helpMenu()
  ]
}

// The whole bar for one app. name is what prettyName() returned.
function menusFor(appId, name, hasWindow) {
  var id = shortId(appId)
  switch (kindOf(hasWindow ? appId : "")) {
  case "finder": return finderMenus(name, hasWindow)
  case "terminal": return terminalMenus(name, id)
  case "browser": return browserMenus(name, id)
  case "webapp": return webAppMenus(name)
  case "editor": return editorMenus(name, id)
  default: return genericMenus(name)
  }
}
