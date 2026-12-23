import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Io
import "search/SpotlightUnits.js" as Units

// Two views in one overlay, picked by TAHOE_VIEW:
//   windows  a Mission Control style spread of every open window
//   (other)  a Spotlight style search over apps, system actions, sums and unit
//            conversions, the clipboard history, files and the web. Typing ">"
//            lists the system actions; ">clip " or "clip " searches the
//            clipboard history. Ctrl+Y previews a file row in Quick Look.
PanelWindow {
  id: win
  WlrLayershell.namespace: "tahoe-search"
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
  exclusionMode: ExclusionMode.Ignore
  anchors { left: true; right: true; top: true; bottom: true }
  readonly property bool overview: Quickshell.env("TAHOE_VIEW") === "windows"
  color: overview ? launcherStyle.spreadScrim : launcherStyle.scrim

  // Colours, fonts and metrics all come from the style shared with the menu.
  LauncherStyle { id: launcherStyle; viewWidth: win.width; viewHeight: win.height }
  component Label: LauncherStyle.Label { theme: launcherStyle }

  readonly property string helpers: Quickshell.shellDir + "/search/"
  readonly property string home: (Quickshell.env("HOME") || "").replace(/\/+$/, "")
  // Too narrow for the note column and the footer's words.
  readonly property bool narrow: launcherStyle.panelWidth < 360

  // TAHOE_SEARCH_DRYRUN=1 logs what a row would run instead of running it, and
  // keeps the view open. It is for testing a private copy of this file.
  readonly property bool dryRun: Quickshell.env("TAHOE_SEARCH_DRYRUN") === "1"

  function dismiss() { Qt.quit() }
  function setQuery(text) { query.text = text }
  IpcHandler {
    target: "search"
    function close(): void { win.dismiss() }
    function query(text: string): void { win.setQuery(text) }
    // Keys by name, for a dry run only: down, up, enter, quicklook, escape.
    function key(name: string): string {
      if (!win.dryRun) return "dry run only"
      if (name === "down") win.move(1)
      else if (name === "up") win.move(-1)
      else if (name === "enter") win.run(win.rowAt(win.rowIndex))
      else if (name === "quicklook") win.quickLook(win.rowAt(win.rowIndex))
      else if (name === "escape") win.back()
      let row = win.rowAt(win.rowIndex)
      return win.rowIndex + "/" + win.rows.length + " " + (row ? row.kind + ": " + row.title : "") + (win.armed ? " [armed " + win.armed + "]" : "")
    }
  }

  // The pointer picks a tile or a row only once it has really moved. Opening
  // the view, and tiles or rows re-flowing under a resting pointer, report
  // motions that are none.
  property bool pointerSeen: false
  property bool pointerLive: false
  property point pointerAt
  function pointerMoved(item, mouse) {
    let at = item.mapToItem(null, mouse.x, mouse.y)
    if (!pointerSeen) { pointerSeen = true; pointerAt = at; return false }
    if (Math.hypot(at.x - pointerAt.x, at.y - pointerAt.y) < (pointerLive ? 1 : 8)) return false
    pointerLive = true
    pointerAt = at
    return true
  }

  // ---------------------------------------------------------------- windows

  readonly property int labelHeight: 40
  readonly property int tileGap: launcherStyle.compact ? 16 : 30
  // The window before the one in front, so Super+Up then Enter goes back to it.
  property int sel: overview ? 1 : 0
  readonly property var focusOrder: (Quickshell.env("TAHOE_FOCUS_ORDER") || "").split(",").filter(a => a.length > 0)
  function addressOf(ht) { let a = String((ht && ht.address) || "").trim().toLowerCase(); return a && a.indexOf("0x") !== 0 ? "0x" + a : a }

  function ipc(ht) { return (ht && ht.lastIpcObject) || ({}) }
  function appIdOf(ht) { return (ht.wayland && ht.wayland.appId) || ipc(ht).class || "" }
  function isMinimized(ht) { return !!ht.workspace && ht.workspace.name === "special:minimized" }

  // Most recently used first, so the window in front leads and the one before
  // it comes second.
  readonly property var allWindows: {
    if (!overview) return []
    let arr = Hyprland.toplevels.values.filter(t => t && t.address)
    // desktop-search passes the focus order as it stood before this layer took
    // the keyboard. The toplevels' own focus history arrives late and unevenly.
    let rank = t => { let i = win.focusOrder.indexOf(win.addressOf(t)); return i < 0 ? 9999 : i }
    return arr.slice().sort((a, b) => rank(a) - rank(b) || String(a.address).localeCompare(String(b.address)))
  }
  readonly property var shown: {
    let term = query.text.toLowerCase().trim()
    if (!term) return allWindows
    return allWindows.filter(t => ((t.title || "") + " " + appIdOf(t)).toLowerCase().includes(term))
  }

  // Rows of thumbnails at one shared height, as tall as the screen allows.
  readonly property var rects: {
    let items = shown, n = items.length
    if (!n) return []
    // Room for the query pill above and a margin around; less on a small screen.
    let top = launcherStyle.compact ? 64 : 110
    let availW = Math.max(60, width - (launcherStyle.compact ? 40 : 120))
    let availH = Math.max(60 + labelHeight, height - top - (launcherStyle.compact ? 20 : 80))
    let aspects = items.map(t => {
      let s = ipc(t).size
      return s && s[0] > 0 && s[1] > 0 ? Math.max(0.5, Math.min(3, s[0] / s[1])) : 1.6
    })
    let total = aspects.reduce((a, b) => a + b, 0)
    let best = null
    for (let rows = 1; rows <= n; rows++) {
      let rowOf = [], sums = [], counts = [], cum = 0
      for (let r = 0; r < rows; r++) { sums.push(0); counts.push(0) }
      for (let i = 0; i < n; i++) {
        let r = Math.min(rows - 1, Math.floor((cum + aspects[i] / 2) / total * rows))
        rowOf.push(r); sums[r] += aspects[i]; counts[r]++; cum += aspects[i]
      }
      let h = (availH - tileGap * (rows - 1)) / rows - labelHeight
      for (let r = 0; r < rows; r++)
        if (counts[r]) h = Math.min(h, (availW - tileGap * (counts[r] - 1)) / sums[r])
      if (!best || h > best.h) best = { h: h, rows: rows, rowOf: rowOf, sums: sums, counts: counts }
    }
    let h = Math.max(60, Math.min(best.h, availH * 0.66))
    let usedRows = best.counts.filter(c => c > 0).length
    let blockH = usedRows * (h + labelHeight) + (usedRows - 1) * tileGap
    let y0 = Math.max(top, top + (availH - blockH) / 2)
    let out = [], xs = [], rowIndex = [], seen = 0
    for (let r = 0; r < best.rows; r++) {
      rowIndex.push(seen)
      if (best.counts[r]) seen++
      xs.push((width - (best.sums[r] * h + tileGap * (best.counts[r] - 1))) / 2)
    }
    for (let i = 0; i < n; i++) {
      let r = best.rowOf[i], w = aspects[i] * h
      out.push({ x: xs[r], y: y0 + rowIndex[r] * (h + labelHeight + tileGap), w: w, h: h, row: rowIndex[r] })
      xs[r] += w + tileGap
    }
    return out
  }

  function moveSel(dx, dy) {
    let n = rects.length
    if (!n) return
    let cur = Math.max(0, Math.min(n - 1, sel))
    if (dx) { sel = (cur + dx + n) % n; return }
    let c = rects[cur], cx = c.x + c.w / 2, bestI = -1, bestD = 1e9
    for (let i = 0; i < n; i++) {
      if (rects[i].row !== c.row + dy) continue
      let d = Math.abs(rects[i].x + rects[i].w / 2 - cx)
      if (d < bestD) { bestD = d; bestI = i }
    }
    if (bestI >= 0) sel = bestI
  }

  // wlr foreign-toplevel activate() is ignored by Hyprland while this layer
  // holds the keyboard, so the switch goes through Hyprland dispatch by
  // address in a detached helper that outlives this process.
  function switchTo(ht) {
    if (!ht) return
    let address = String(ht.address || "").trim()
    if (address && address.indexOf("0x") !== 0) address = "0x" + address
    win.visible = false
    if (/^0x[0-9a-f]+$/i.test(address)) Quickshell.execDetached([helpers + "focus-window", address])
    else if (ht.wayland) ht.wayland.activate()
    Qt.quit()
  }

  Component.onCompleted: {
    if (overview) Hyprland.refreshToplevels()
    else appsTimer.start()
  }
  // A click on the backdrop closes the view.
  MouseArea { anchors.fill: parent; onClicked: win.dismiss() }

  Item {
    id: spread
    anchors.fill: parent
    visible: win.overview

    Label {
      visible: win.overview && win.shown.length === 0
      anchors.centerIn: parent
      width: Math.min(implicitWidth, Math.max(0, parent.width - 2 * launcherStyle.margin))
      text: query.text ? "No matching windows" : "No open windows"
      color: launcherStyle.textSecondary
      font.pixelSize: launcherStyle.fontQuery
    }

    Repeater {
      model: win.overview ? Hyprland.toplevels : null
      delegate: Item {
        id: tile
        required property var modelData
        readonly property int slot: win.shown.indexOf(modelData)
        readonly property var r: slot >= 0 && slot < win.rects.length ? win.rects[slot] : null
        readonly property bool current: slot >= 0 && slot === win.sel
        readonly property bool minimized: win.isMinimized(modelData)
        visible: r !== null
        x: r ? r.x : 0
        y: r ? r.y : 0
        width: r ? r.w : 0
        height: r ? r.h + win.labelHeight : 0

        Rectangle {
          id: frame
          width: parent.width; height: tile.r ? tile.r.h : 0
          radius: 12
          color: launcherStyle.tile
          Image {
            visible: !preview.hasContent
            anchors.centerIn: parent
            width: Math.min(96, parent.height * 0.5); height: width
            source: icon.source
            sourceSize.width: 128; sourceSize.height: 128
            fillMode: Image.PreserveAspectFit
          }
          ScreencopyView {
            id: preview
            anchors.fill: parent
            anchors.margins: 3
            visible: hasContent
            captureSource: tile.modelData.wayland
            constraintSize: Qt.size(1280, 960)
            live: tile.current
          }
          Rectangle {
            anchors.fill: parent
            radius: parent.radius
            color: hover.pressed ? launcherStyle.fillHover : "transparent"
            border.width: tile.current ? 4 : 1
            border.color: tile.current ? launcherStyle.accent : launcherStyle.tileRim
          }
          Rectangle {
            visible: tile.minimized
            x: 10; y: 10; radius: 9
            width: badge.implicitWidth + 16; height: 22
            color: launcherStyle.badge
            Label {
              id: badge
              anchors.centerIn: parent
              text: "Minimized"
              font.pixelSize: launcherStyle.fontHint
            }
          }
        }

        Row {
          anchors.horizontalCenter: parent.horizontalCenter
          y: frame.height + 9
          spacing: 7
          Image {
            id: icon
            width: 22; height: 22
            readonly property string appId: win.appIdOf(tile.modelData)
            readonly property var entry: appId ? DesktopEntries.heuristicLookup(appId) : null
            source: win.iconSource((entry && entry.icon) || appId)
            sourceSize.width: 128; sourceSize.height: 128
            fillMode: Image.PreserveAspectFit
          }
          Label {
            width: Math.max(0, Math.min(implicitWidth, tile.width - 30))
            height: 22
            text: tile.modelData.title || icon.appId
            color: tile.current ? launcherStyle.textPrimary : launcherStyle.textSecondary
            font.pixelSize: launcherStyle.fontRow - 1
            font.weight: tile.current ? Font.DemiBold : Font.Normal
          }
        }

        MouseArea {
          id: hover
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          // Not on the first motion: that would replace the window Enter is
          // about to switch to.
          onPositionChanged: mouse => { if (win.pointerMoved(hover, mouse) && tile.slot >= 0) win.sel = tile.slot }
          onClicked: win.switchTo(tile.modelData)
        }
      }
    }
  }

  // ---------------------------------------------------------------- spotlight

  // An icon name, or an absolute path, which may hold any character at all.
  function iconSource(key) {
    if (!key) return Quickshell.iconPath("application-x-executable", true)
    if (key.startsWith("/")) {
      try { return "file://" + key.split("/").map(encodeURIComponent).join("/") }
      catch (e) { return Quickshell.iconPath("application-x-executable", true) }
    }
    return Quickshell.iconPath(key, true) || Quickshell.iconPath("application-x-executable", true)
  }
  // A folder as shown beside a file name, with the home folder as "~".
  function tilde(path) {
    if (home && path === home) return "~"
    return home && path.startsWith(home + "/") ? "~" + path.slice(home.length) : path
  }

  // 0 name prefix, 1 word start, 2 inside the name, then the entry's other
  // fields. -1 is no match.
  function appScore(e, term) {
    let name = (e.name || "").toLowerCase()
    if (name.startsWith(term)) return 0
    let words = " " + name.replace(/[-_./()]+/g, " ")
    if (words.includes(" " + term)) return 1
    if (name.includes(term)) return 2
    let generic = (e.genericName || "").toLowerCase()
    let keys = (e.keywords || []).map(k => String(k).toLowerCase())
    if (generic.startsWith(term) || (" " + generic).includes(" " + term) || keys.some(k => k.startsWith(term))) return 3
    if (generic.includes(term) || keys.some(k => k.includes(term))) return 4
    if ((e.comment || "").toLowerCase().includes(term)) return 5
    let all = name + " " + generic + " " + keys.join(" ")
    let parts = term.split(/\s+/).filter(p => p)
    if (parts.length > 1 && parts.every(p => all.includes(p))) return 6
    return -1
  }

  // A small arithmetic parser, so nothing typed is ever evaluated as code.
  function calculate(text) {
    let s = text.trim()
    if (!/\d|\bpi\b/i.test(s) || !/[-+*\/%^(]/.test(s) || s.length > 120) return null
    let tokens = s.toLowerCase().match(/\d+\.?\d*(?:e[-+]?\d+)?|\.\d+|[a-z]+|[-+*\/%^(),]|\S/g)
    if (!tokens) return null
    let pos = 0
    const fns = { sqrt: Math.sqrt, abs: Math.abs, sin: Math.sin, cos: Math.cos, tan: Math.tan, ln: Math.log,
                  log: Math.log10, round: Math.round, floor: Math.floor, ceil: Math.ceil, exp: Math.exp }
    const consts = { pi: Math.PI, e: Math.E }
    function fail() { throw new Error("syntax") }
    function sum() {
      let v = product()
      while (tokens[pos] === "+" || tokens[pos] === "-") { let op = tokens[pos++], r = product(); v = op === "+" ? v + r : v - r }
      return v
    }
    function product() {
      let v = unary()
      while (tokens[pos] === "*" || tokens[pos] === "/" || tokens[pos] === "%") {
        let op = tokens[pos++], r = unary()
        v = op === "*" ? v * r : op === "/" ? v / r : v % r
      }
      return v
    }
    function unary() {
      if (tokens[pos] === "-") { pos++; return -unary() }
      if (tokens[pos] === "+") { pos++; return unary() }
      return power()
    }
    function power() {
      let base = atom()
      if (tokens[pos] === "^") { pos++; return Math.pow(base, unary()) }
      return base
    }
    function atom() {
      let t = tokens[pos++]
      if (t === undefined) fail()
      if (t === "(") { let v = sum(); if (tokens[pos++] !== ")") fail(); return v }
      if (/^[\d.]/.test(t)) { let v = Number(t); if (isNaN(v)) fail(); return v }
      if (fns.hasOwnProperty(t)) { if (tokens[pos++] !== "(") fail(); let v = sum(); if (tokens[pos++] !== ")") fail(); return fns[t](v) }
      if (consts.hasOwnProperty(t)) return consts[t]
      fail()
    }
    try {
      let v = sum()
      if (pos !== tokens.length || !isFinite(v)) return null
      return String(Number(v.toPrecision(12)))
    } catch (e) { return null }
  }

  // Files: a debounced search in a helper process, the query passed as argv.
  // fileHits are the results for fileQuery, and are shown under no other query.
  property var fileHits: []
  property string fileQuery: ""
  // What the search in flight was asked. A newer query waits for it to end
  // instead of replacing it, so its output is never taken for the newer one's.
  property string fileAsked: ""
  property bool fileBusy: false
  function fileTerm() { return mode.name ? "" : query.text.toLowerCase().trim() }
  function searchFiles() {
    let term = fileTerm()
    if (term.length < 2 || fileBusy) return
    fileAsked = term
    fileBusy = true
    fileGuard.restart()
    fileProc.exec([helpers + "find-files", term])
  }
  // A search that never reports back (the helper failed to start) must not
  // leave file results switched off for the rest of the session.
  Timer { id: fileGuard; interval: 4000; onTriggered: win.fileBusy = false }
  function rankFiles(text, term) {
    let scored = []
    for (let line of text.split("\n", 400)) {
      if (!line.startsWith("/") || line.length > 4096) continue
      let dir = line.endsWith("/")
      let path = dir ? line.slice(0, -1) : line
      if (!path) continue
      let base = path.slice(path.lastIndexOf("/") + 1), lower = base.toLowerCase()
      let score = lower.startsWith(term) ? 0 : (" " + lower.replace(/[-_.]+/g, " ")).includes(" " + term) ? 1 : 2
      let depth = path.split("/").length
      scored.push({ path: path, base: base, dir: dir, key: score * 1000 + depth * 10 + Math.min(9, base.length / 12),
                    shown: tilde(path.slice(0, path.length - base.length - 1) || "/") })
    }
    scored.sort((a, b) => a.key - b.key || a.path.localeCompare(b.path))
    return scored.slice(0, 6)
  }
  Process {
    id: fileProc
    stdout: StdioCollector {
      onStreamFinished: {
        win.fileBusy = false
        fileGuard.stop()
        if (win.fileAsked !== win.fileTerm()) { fileTimer.restart(); return }
        win.fileHits = win.rankFiles(text, win.fileAsked)
        win.fileQuery = win.fileAsked
      }
    }
  }
  Timer { id: fileTimer; interval: 160; onTriggered: win.searchFiles() }

  // The entry list arrives one entry at a time; take it once it settles
  // instead of rebuilding the rows for each.
  property var apps: []
  Connections {
    target: DesktopEntries.applications
    enabled: !win.overview
    function onValuesChanged() { appsTimer.restart() }
  }
  Timer {
    id: appsTimer
    interval: 20
    onTriggered: win.apps = DesktopEntries.applications.values.filter(e => !e.noDisplay)
  }

  // ------------------------------------------------------- extra sources
  // Everything here is read once, after the window is on screen, by
  // search/spotlight-sources. A source that fails to load is simply absent.

  property bool sourcesStarted: false
  function loadSources() {
    if (overview || sourcesStarted) return
    sourcesStarted = true
    homeProc.exec([helpers + "spotlight-sources", "home"])
    clipProc.exec([helpers + "spotlight-sources", "clipboard"])
    actionProc.exec([helpers + "spotlight-sources", "actions"])
  }
  onBackingWindowVisibleChanged: if (backingWindowVisible) sourcesTimer.start()
  Timer { id: sourcesTimer; interval: 15; onTriggered: win.loadSources() }
  // In case the window never reports itself visible, and so the empty view
  // does not wait for ever on its suggestions.
  Timer { interval: 400; running: !win.overview; onTriggered: { win.loadSources(); win.homeReady = true } }

  // Dock pins and recently used files, for the view with nothing typed.
  property bool homeReady: false
  property var pinned: []
  property var recents: []
  Process {
    id: homeProc
    stdout: StdioCollector {
      onStreamFinished: {
        let pins = [], files = []
        for (let line of text.split("\n", 400)) {
          if (line.length > 4096) continue
          if (line.startsWith("pin ")) { if (pins.length < 64) pins.push(line.slice(4)) }
          else if (line.startsWith("file /") && files.length < 8) {
            let path = line.slice(5), base = path.slice(path.lastIndexOf("/") + 1)
            if (base) files.push({ path: path, base: base, shown: win.tilde(path.slice(0, path.length - base.length - 1) || "/") })
          }
        }
        win.pinned = pins
        win.recents = files
        win.homeReady = true
      }
    }
  }
  function fileIcon(path) {
    if (/\.(png|jpe?g|webp|gif|bmp)$/i.test(path)) return path
    if (/\.pdf$/i.test(path)) return "application-pdf"
    if (/\.(mp4|mkv|webm|mov)$/i.test(path)) return "video-x-generic"
    return "text-x-generic"
  }

  // Clipboard history, as recorded by the Omarchy shell's clipboard plugin.
  property var clips: []
  Process {
    id: clipProc
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          let parsed = JSON.parse(text)
          if (!Array.isArray(parsed)) return
          win.clips = parsed.filter(c => c && (c.y === "t" || c.y === "i")).map(c => c.y === "t"
            ? { image: false, index: c.i, key: String(c.k), lower: String(c.t).toLowerCase(), title: win.clipTitle(String(c.t)) }
            : { image: true, path: String(c.p), mime: String(c.m), lower: "image screenshot " + String(c.w).toLowerCase(), title: c.w ? "Image from " + c.w : "Image" })
        } catch (e) {}
      }
    }
  }
  // Copied files arrive as file:// lines; show their names instead.
  function clipTitle(text) {
    let lines = text.split(/\r?\n/).filter(l => l.trim())
    if (lines.length && lines.every(l => l.startsWith("file:///"))) {
      let name = lines[0].slice(lines[0].lastIndexOf("/") + 1)
      try { name = decodeURIComponent(name) } catch (e) {}
      return lines.length > 1 ? name + " and " + (lines.length - 1) + " more" : name
    }
    return text.replace(/\s+/g, " ").trim().slice(0, 160)
  }
  function clipRows(term, limit, imagesToo) {
    let out = []
    for (let c of clips) {
      if (c.image && !imagesToo) continue
      if (term && !c.lower.includes(term)) continue
      out.push({ kind: "clip", title: c.title, note: c.image ? "Clipboard image" : "Clipboard", icon: c.image ? c.path : "edit-paste", clip: c })
      if (out.length >= limit) break
    }
    return out
  }

  // System actions. spotlight-sources reports which of them have their command
  // installed, and the current state of the three that toggle.
  property var usable: ({})
  Process {
    id: actionProc
    stdout: StdioCollector {
      onStreamFinished: {
        let found = {}
        for (let line of text.split("\n")) if (line) found[line] = true
        win.usable = found
      }
    }
  }
  // confirm: the action needs Enter twice; the word completes "Press Enter
  // again to ...". wait: start after this overlay has left the screen.
  readonly property var actions: {
    let on = usable, list = []
    function add(id, title, icon, keys, cmd, more) { if (on[id]) list.push(Object.assign({ id: id, title: title, icon: icon, keys: keys, cmd: cmd }, more || {})) }
    add("lock", "Lock Screen", "system-lock-screen", ["lock"], ["omarchy", "system", "lock"])
    add("sleep", "Sleep", "system-suspend", ["suspend", "standby"], ["systemctl", "suspend"])
    add("restart", "Restart", "system-reboot", ["reboot"], ["omarchy", "system", "reboot"], { confirm: "restart" })
    add("shutdown", "Shut Down", "system-shutdown", ["shutdown", "power off", "poweroff", "turn off"], ["omarchy", "system", "shutdown"], { confirm: "shut down" })
    add("logout", "Log Out", "system-log-out", ["logout", "sign out", "exit session"], ["omarchy", "system", "logout"], { confirm: "log out" })
    add("shot-area", "Screenshot Area", "applets-screenshooter", ["screenshot", "capture", "region", "snip"], ["omarchy", "capture", "screenshot", "region"], { wait: true })
    add("shot-full", "Screenshot Full Screen", "applets-screenshooter", ["screenshot", "capture", "fullscreen"], ["omarchy", "capture", "screenshot", "fullscreen"], { wait: true })
    if (on["state:recording"]) add("record", "Stop Screen Recording", "media-playback-stop", ["record", "screenrecord", "screen recording"], ["omarchy", "capture", "screenrecording", "--stop-recording"])
    else add("record", "Start Screen Recording", "media-record", ["record", "screenrecord", "capture video"], ["omarchy", "capture", "screenrecording"], { wait: true })
    add("nightlight", on["state:nightlight"] ? "Turn Night Light Off" : "Turn Night Light On", "redshift", ["nightlight", "night shift", "toggle night light"], ["omarchy", "toggle", "nightlight"])
    add("dnd", on["state:dnd"] ? "Turn Do Not Disturb Off" : "Turn Do Not Disturb On", "notifications-disabled", ["dnd", "silence notifications", "focus", "toggle do not disturb"], ["omarchy", "toggle", "notification", "silencing"])
    add("trash", "Empty Trash", "user-trash-full", ["trash", "bin", "rubbish"], ["gio", "trash", "--empty"], { confirm: "empty the Trash" })
    add("picker", "Colour Picker", "color-picker", ["color picker", "colour", "eyedropper", "hex"], ["hyprpicker", "-a"], { wait: true })
    // These open another overlay, so they wait for this one to be gone: the
    // window spread is this same file, and desktop-search would only close it.
    add("quicklook", "Quick Look", "view-preview", ["quick look", "preview", "peek"], ["tahoe-quicklook"], { wait: true })
    add("overview", "Show All Windows", "view-grid", ["mission control", "overview", "expose", "windows"], [helpers + "spotlight-sources", "overview", "toggle"], { wait: true })
    add("groups", "Window Groups", "view-group", ["window groups", "groups", "app windows"], [helpers + "spotlight-sources", "overview", "groups"], { wait: true })
    add("windows", "Search Windows", "edit-find", ["find window", "filter windows", "switch window"], ["desktop-search", "windows"], { wait: true })
    add("settings", "System Settings", "preferences-system", ["preferences", "settings", "control panel"], ["tahoe-shell", "settings"])
    add("weather", "Weather Location", "weather-few-clouds", ["weather", "city", "forecast", "location"], ["tahoe-shell", "settings", "WeatherPage"])
    add("notifcenter", "Notification Centre", "preferences-system-notifications", ["notification center", "notifications"], ["tahoe-shell", "ipc", "notifcenter", "toggle"])
    add("widgets", "Edit Widgets", "preferences-desktop", ["widgets", "widget gallery", "desktop widgets"], ["tahoe-shell", "ipc", "desktop", "gallery"])
    if (clips.length) list.push({ id: "clipmode", title: "Clipboard History", icon: "edit-paste", keys: ["clip", "paste", "copied"], fill: ">clip " })
    return list
  }
  // The same scale as appScore: 0 title prefix, 1 a word or an alias starts
  // with the term, 2 inside the title, 4 inside an alias.
  function actionScore(a, term) {
    let name = a.title.toLowerCase()
    if (name.startsWith(term)) return 0
    if ((" " + name).includes(" " + term) || a.keys.some(k => k.startsWith(term))) return 1
    if (name.includes(term)) return 2
    if (a.keys.some(k => k.includes(term))) return 4
    return -1
  }
  function actionRow(a) {
    return { kind: "action", title: a.title, note: a.fill ? "Search copied text and images" : "System", icon: a.icon, action: a }
  }
  // The action waiting for its second Enter. Typing, or moving the selection,
  // lets go of it.
  property string armed: ""

  // "": the ordinary search. "actions": ">" was typed. "clip": ">clip " or
  // "clip " was typed. arg is what follows the prefix.
  readonly property var mode: {
    let text = query.text.replace(/^\s+/, "")
    let m = /^(?:>\s*clip(?:board)?(?:\s+|$)|clip\s+)(.*)$/i.exec(text)
    if (m) return { name: "clip", arg: m[1].trim() }
    if (text.startsWith(">")) return { name: "actions", arg: text.slice(1).trim() }
    return { name: "", arg: text.trim() }
  }

  readonly property var rows: {
    if (overview) return []
    let raw = mode.arg, term = raw.toLowerCase(), apps = win.apps
    let out = []
    if (mode.name === "clip") {
      out = clipRows(term, 60, true)
      if (!out.length) out.push({ kind: "none", title: clips.length ? "No matching clipboard entries" : "No clipboard history", note: "", icon: "edit-paste" })
      return out
    }
    if (mode.name === "actions") {
      let found = []
      for (let a of actions) { let s = term ? actionScore(a, term) : 0; if (s >= 0) found.push({ s: s, a: a }) }
      if (term) found.sort((a, b) => a.s - b.s)
      out = found.map(m => actionRow(m.a))
      if (!out.length) out.push({ kind: "none", title: "No matching action", note: "", icon: "preferences-system" })
      return out
    }
    if (!term) {
      if (!homeReady) return []
      apps = apps.slice()
      apps.sort((a, b) => a.name.localeCompare(b.name))
      let used = {}
      for (let id of pinned) {
        if (out.length >= 5) break
        let e = apps.find(a => a.id === id) || apps.find(a => String(a.id).toLowerCase() === id.toLowerCase())
        if (!e || used[e.id]) continue
        used[e.id] = true
        out.push({ kind: "app", title: e.name, note: "Suggested", icon: e.icon, entry: e })
      }
      for (let f of recents.slice(0, 8))
        out.push({ kind: "file", title: f.base, note: "Recent · " + f.shown, icon: fileIcon(f.path), path: f.path })
      for (let e of apps.slice(0, 80))
        if (!used[e.id]) out.push({ kind: "app", title: e.name, note: "", icon: e.icon, entry: e })
      return out
    }
    let unit = Units.convert(raw, false)
    let sum = unit.ok ? null : calculate(raw)
    if (unit.ok) out.push({ kind: "calc", title: unit.display, note: "Enter to copy " + unit.value, icon: "accessories-calculator", value: unit.value })
    else if (sum !== null) out.push({ kind: "calc", title: sum, note: "Enter to copy", icon: "accessories-calculator", value: sum })
    // Apps and system actions share one ranking; an app wins a tie.
    let scored = []
    for (let e of apps) { let s = appScore(e, term); if (s >= 0) scored.push({ s: s, e: e, name: e.name }) }
    if (term.length >= 2)
      for (let a of actions) { let s = actionScore(a, term); if (s >= 0) scored.push({ s: s, a: a, name: a.title }) }
    scored.sort((a, b) => a.s - b.s || (a.a ? 1 : 0) - (b.a ? 1 : 0) || a.name.localeCompare(b.name))
    let appCount = 0, actionCount = 0
    for (let m of scored) {
      if (m.a) { if (actionCount++ < 4) out.push(actionRow(m.a)) }
      else if (appCount++ < 6)
        out.push({ kind: "app", title: m.e.name, note: m.s >= 3 && m.e.genericName ? m.e.genericName : "Application", icon: m.e.icon, entry: m.e })
    }
    if (term.length >= 3) for (let c of clipRows(term, 3, false)) out.push(c)
    if (fileQuery === term)
      for (let f of fileHits)
        out.push({ kind: "file", title: f.base, note: f.shown, icon: f.dir ? "folder" : "text-x-generic", path: f.path })
    out.push({ kind: "web", title: "Search the web for “" + raw + "”", note: "DuckDuckGo", icon: "web-browser", text: raw })
    return out
  }

  // The highlighted row. It is kept here, not in the list: a ListView returns
  // to its first row each time the rows are rebuilt, and sources arrive late.
  property int rowIndex: 0
  function rowAt(i) { let r = rows; return i >= 0 && i < r.length ? r[i] : null }
  readonly property var highlighted: rowAt(rowIndex)
  function move(by) { rowIndex = Math.max(0, Math.min(rows.length - 1, rowIndex + by)) }
  onRowIndexChanged: { armed = ""; list.positionViewAtIndex(rowIndex, ListView.Contain) }
  onRowsChanged: {
    if (rowIndex >= rows.length) rowIndex = Math.max(0, rows.length - 1)
    let row = rowAt(rowIndex)
    if (armed && !(row && row.kind === "action" && row.action.id === armed)) armed = ""
  }
  // What a row is, to tell whether the row that was clicked is still there.
  function rowKey(r) {
    if (!r) return ""
    return [r.kind, r.title, r.path || r.text || r.value || "", r.action ? r.action.id : "",
            r.entry ? r.entry.id : "", r.clip ? r.clip.key || r.clip.path : ""].join("\n")
  }
  function activate(i, key) {
    let row = rowAt(i)
    if (!row || rowKey(row) !== key) return
    rowIndex = i
    run(row)
  }

  function launch(argv) {
    if (dryRun) console.log("DRYRUN " + JSON.stringify(argv))
    else Quickshell.execDetached(argv)
  }
  function back() {
    if (armed) armed = ""
    else dismiss()
  }
  function leave() {
    if (dryRun) return
    win.visible = false
    Qt.quit()
  }
  function run(row) {
    if (!row || row.kind === "none") return
    if (row.kind === "action") {
      let a = row.action
      if (a.fill) { query.text = a.fill; return }
      if (a.confirm && armed !== a.id) { armed = a.id; return }
      armed = ""
      // A short pause lets this overlay leave the screen before a capture.
      launch(a.wait ? ["sh", "-c", "sleep 0.3; exec \"$@\"", "sh"].concat(a.cmd) : a.cmd)
    }
    else if (row.kind === "app") { if (dryRun) console.log("DRYRUN app " + row.entry.id); else row.entry.execute() }
    else if (row.kind === "calc") launch(["wl-copy", "--", row.value])
    else if (row.kind === "clip") launch(row.clip.image ? [helpers + "spotlight-sources", "clip-copy", "image", row.clip.mime, row.clip.path]
                                                         : [helpers + "spotlight-sources", "clip-copy", "text", String(row.clip.index), row.clip.key])
    else if (row.kind === "file") launch(["xdg-open", row.path])
    else if (row.kind === "web") launch(["xdg-open", "https://duckduckgo.com/?q=" + encodeURIComponent(row.text)])
    leave()
  }

  // Quick Look previews a file or a folder, and nothing else. The path is one
  // argument of its own; this overlay leaves so the two never overlap.
  function canQuickLook(row) {
    return !!row && row.kind === "file" && typeof row.path === "string" && row.path.startsWith("/") && row.path.indexOf("\n") < 0
  }
  function quickLook(row) {
    if (!canQuickLook(row)) return
    launch(["tahoe-quicklook", "--", row.path])
    leave()
  }
  function enterLabel(row) {
    if (row && (row.kind === "calc" || row.kind === "clip")) return "Copy"
    return row && row.kind === "action" && !row.action.fill ? "Run" : "Open"
  }

  // ---------------------------------------------------------------- query bar

  LauncherStyle.Surface {
    id: panel
    theme: launcherStyle
    // The header of the Spotlight panel, or the whole pill above the windows.
    readonly property int head: win.overview ? (launcherStyle.compact ? 40 : 44) : launcherStyle.headerHeight
    readonly property int chrome: head + 6 + launcherStyle.footerHeight
    readonly property int maxRows: launcherStyle.rowsThatFit(chrome, 8)
    readonly property int shownRows: Math.min(maxRows, win.rows.length)
    readonly property int inset: win.overview || launcherStyle.compact ? 16 : 22
    anchors.horizontalCenter: parent.horizontalCenter
    y: win.overview ? (launcherStyle.compact ? launcherStyle.margin : 46) : launcherStyle.panelY(chrome + maxRows * launcherStyle.rowHeight)
    width: win.overview ? Math.max(0, Math.min(Math.max(260, Math.min(520, query.contentWidth + 110)), win.width - 2 * launcherStyle.margin))
                        : launcherStyle.panelWidth
    height: win.overview || !shownRows ? head
          : Math.min(chrome + shownRows * launcherStyle.rowHeight, Math.max(head, win.height - y - launcherStyle.margin))
    radius: win.overview ? height / 2 : launcherStyle.radius
    opacity: win.overview && !query.text ? 0.75 : 1
    Behavior on height {
      enabled: !win.overview
      NumberAnimation { duration: launcherStyle.dur(110); easing.type: Easing.OutCubic }
    }

    // The panel's shadow lies outside it, so the clipping is done in here.
    Item {
      anchors.fill: parent
      clip: true

      Label {
        x: panel.inset
        height: panel.head
        text: "\uf002"
        color: launcherStyle.textSecondary
        font.family: launcherStyle.fontSymbols
        font.pixelSize: win.overview ? 16 : launcherStyle.fontQuery - 1
        elide: Text.ElideNone
      }
      TextInput {
        id: query
        x: panel.inset + (win.overview ? 28 : launcherStyle.fontQuery + 18)
        width: Math.max(0, parent.width - x - 20)
        height: panel.head
        focus: true
        font.family: launcherStyle.fontFamily; font.pixelSize: win.overview ? 16 : launcherStyle.fontQuery
        color: launcherStyle.textPrimary
        selectionColor: launcherStyle.accent; selectedTextColor: launcherStyle.selectedInk
        clip: true
        verticalAlignment: TextInput.AlignVCenter
        Label {
          visible: !query.text
          width: parent.width; height: parent.height
          text: win.overview ? "Type to filter windows" : "Spotlight Search"
          color: launcherStyle.textTertiary
          font.pixelSize: query.font.pixelSize
        }
        onTextChanged: {
          if (win.overview) { win.sel = 0; return }
          win.armed = ""
          win.rowIndex = 0
          // Files found for the old text never show under the new one.
          if (win.fileHits.length) win.fileHits = []
          win.fileQuery = ""
          fileTimer.restart()
        }
        Keys.onPressed: event => {
          // Quick Look, by the key's meaning and not its place on the keyboard.
          // Taken on any row, so a "y" is never typed by it (nor a redo done).
          if (event.key === Qt.Key_Y && (event.modifiers & (Qt.ControlModifier | Qt.MetaModifier)) && !(event.modifiers & Qt.AltModifier)) {
            event.accepted = true
            if (!win.overview) win.quickLook(win.rowAt(win.rowIndex))
            return
          }
          // An exclusive overlay can receive these before global shortcuts do.
          if (event.key !== Qt.Key_Space || !(event.modifiers & Qt.MetaModifier) || (event.modifiers & (Qt.ControlModifier | Qt.AltModifier))) return
          event.accepted = true
          if (!(event.modifiers & Qt.ShiftModifier)) Quickshell.execDetached(["tahoe-menu", "open"])
          win.dismiss()
        }
        Keys.onEscapePressed: win.overview ? win.dismiss() : win.back()
        Keys.onDownPressed: win.overview ? win.moveSel(0, 1) : win.move(1)
        Keys.onUpPressed: win.overview ? win.moveSel(0, -1) : win.move(-1)
        Keys.onRightPressed: e => { if (win.overview) win.moveSel(1, 0); else e.accepted = false }
        Keys.onLeftPressed: e => { if (win.overview) win.moveSel(-1, 0); else e.accepted = false }
        Keys.onTabPressed: win.overview ? win.moveSel(1, 0) : win.move(1)
        Keys.onBacktabPressed: win.overview ? win.moveSel(-1, 0) : win.move(-1)
        // Whatever row is highlighted now, not one from before the rows changed.
        onAccepted: win.overview ? win.switchTo(win.shown[Math.min(win.sel, win.shown.length - 1)]) : win.run(win.rowAt(win.rowIndex))
      }

      ListView {
        id: list
        visible: !win.overview
        x: 8; y: panel.head; width: Math.max(0, parent.width - 16); height: panel.shownRows * launcherStyle.rowHeight
        clip: true
        model: win.rows
        boundsBehavior: Flickable.StopAtBounds
        highlightFollowsCurrentItem: false
        // New rows start the list at its top again; go back to the highlight.
        onModelChanged: positionViewAtIndex(win.rowIndex, ListView.Contain)
        delegate: Rectangle {
          id: row
          required property int index
          required property var modelData
          readonly property bool current: win.rowIndex === index
          readonly property bool armed: current && modelData.kind === "action" && win.armed !== "" && win.armed === modelData.action.id
          width: list.width; height: launcherStyle.rowHeight; radius: launcherStyle.rowRadius
          color: armed ? launcherStyle.danger : current ? launcherStyle.accent : "transparent"
          Image {
            id: rowIcon
            x: 10; y: 6; width: launcherStyle.rowHeight - 12; height: width
            asynchronous: String(row.modelData.icon || "").startsWith("/")
            source: win.iconSource(row.modelData.icon)
            visible: status === Image.Ready
            sourceSize.width: 128; sourceSize.height: 128
            fillMode: Image.PreserveAspectFit
          }
          // A missing theme icon or a dangling desktop-file path still has a glyph.
          Label {
            visible: !rowIcon.visible
            anchors.centerIn: rowIcon
            text: ({ file: "▤", web: "↗", calc: "=", clip: "▣", action: "⚙", app: "◆" })[row.modelData.kind] || ""
            color: row.armed ? launcherStyle.dangerInk : row.current ? launcherStyle.selectedInk : launcherStyle.textSecondary
            font.pixelSize: launcherStyle.fontQuery
          }
          // Hidden on a narrow panel, where the title needs the whole row.
          Label {
            id: note
            visible: width > 0
            anchors.right: parent.right; anchors.rightMargin: 14
            width: win.narrow ? 0 : Math.min(implicitWidth, parent.width * 0.42)
            height: parent.height
            horizontalAlignment: Text.AlignRight
            text: row.armed ? "Press Enter again to " + row.modelData.action.confirm : row.modelData.note || ""
            elide: Text.ElideMiddle
            color: row.armed ? launcherStyle.dangerInk : row.current ? launcherStyle.selectedSecondary : launcherStyle.textSecondary
            font.pixelSize: launcherStyle.fontNote
          }
          Label {
            x: rowIcon.x + rowIcon.width + 12
            width: Math.max(0, parent.width - x - (note.visible ? note.width + 28 : 14))
            height: parent.height
            text: row.armed && win.narrow ? "Enter again to " + row.modelData.action.confirm
                                          : (row.modelData.kind === "calc" ? "= " : "") + row.modelData.title
            color: row.armed ? launcherStyle.dangerInk : row.current ? launcherStyle.selectedInk : launcherStyle.textPrimary
          }
          MouseArea {
            id: rowArea
            anchors.fill: parent
            hoverEnabled: true
            onPositionChanged: mouse => { if (win.pointerMoved(rowArea, mouse)) win.rowIndex = row.index }
            // Only if this row is still the one at its place in the list.
            onClicked: win.activate(row.index, win.rowKey(row.modelData))
          }
        }
      }

      // What the keys do to the highlighted row; each hint is also a button.
      Item {
        visible: !win.overview && win.rows.length > 0
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: launcherStyle.footerHeight
        Rectangle { width: parent.width; height: 1; color: launcherStyle.separator }
        Row {
          anchors.right: parent.right; anchors.rightMargin: 14
          anchors.verticalCenter: parent.verticalCenter
          spacing: 16
          LauncherStyle.KeyHint {
            theme: launcherStyle
            key: "↵"; label: win.enterLabel(win.highlighted); showLabel: !win.narrow
            enabled: !!win.highlighted && win.highlighted.kind !== "none"
            onClicked: { query.forceActiveFocus(); win.run(win.rowAt(win.rowIndex)) }
          }
          LauncherStyle.KeyHint {
            theme: launcherStyle
            visible: win.canQuickLook(win.highlighted)
            key: "⌃Y"; label: "Quick Look"; showLabel: !win.narrow
            onClicked: { query.forceActiveFocus(); win.quickLook(win.rowAt(win.rowIndex)) }
          }
          LauncherStyle.KeyHint {
            theme: launcherStyle
            key: "esc"; label: "Close"; showLabel: !win.narrow
            onClicked: { query.forceActiveFocus(); win.back() }
          }
        }
      }
    }
  }
}
