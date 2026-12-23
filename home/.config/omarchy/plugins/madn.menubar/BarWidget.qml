import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Ui
import qs.Commons
import "Menus.js" as Menus

// The application section of the Tahoe menu bar shows the focused app’s
// name, and that app's menus. What each app gets is laid out in Menus.js.
BarWidget {
  id: root
  moduleName: "madn.menubar"
  readonly property color barInk: bar ? bar.barForeground : "white"
  readonly property color rollover: Qt.alpha(barInk, 0.18)
  implicitWidth: menuRow.implicitWidth
  implicitHeight: barSize

  readonly property string uiFont: {
    var installed = Qt.fontFamilies()
    var wanted = ["Inter", "Inter Variable", "Adwaita Sans"]
    for (var i = 0; i < wanted.length; i++)
      if (installed.indexOf(wanted[i]) >= 0) return wanted[i]
    return "sans-serif"
  }
  readonly property color ink: "white"
  readonly property color dimInk: "#99ffffff"
  readonly property color offInk: "#59ffffff"

  // The focused window, held still while a menu is open so the menu keeps
  // describing the window it was opened for.
  readonly property var front: ToplevelManager.activeToplevel
  readonly property string frontAppId: front && front.appId ? front.appId : ""
  property var target: null
  property string targetAppId: ""
  readonly property bool hasWindow: !!target
  onFrontChanged: follow()
  onFrontAppIdChanged: follow()
  Component.onCompleted: follow()
  function follow() {
    if (opened >= 0) return
    target = front
    targetAppId = frontAppId
  }

  readonly property string app: {
    var entry = targetAppId ? DesktopEntries.heuristicLookup(targetAppId) : null
    return Menus.prettyName(targetAppId, entry ? entry.name : "")
  }
  // A registrar is optional. With no registrar present this costs a single
  // startup probe, with no polling, per-focus process or global environment edits.
  readonly property var helper: ["/usr/bin/python3", "-I", decodeURIComponent(String(Qt.resolvedUrl("appmenu.py")).replace(/^(qs|file):\/\//, ""))]
  readonly property int targetPid: {
    if (!target) return 0
    for (var top of Hyprland.toplevels.values)
      if (top.wayland === target && top.lastIpcObject) return Number(top.lastIpcObject.pid || 0)
    return 0
  }
  property var nativeMenu: null
  property bool registered: false
  Process {
    running: true
    command: root.helper
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.registered = text.trim() === "true"
    }
  }
  onRegisteredChanged: if (registered) lookup.restart()
  onTargetPidChanged: {
    nativeMenu = null
    if (registered) lookup.restart()
  }
  Timer {
    id: lookup
    interval: 160
    onTriggered: {
      if (root.targetPid <= 0 || root.opened >= 0) return
      if (reader.running) { restart(); return }
      reader.pidWanted = root.targetPid
      reader.running = true
    }
  }
  Process {
    id: reader
    property int pidWanted: 0
    command: root.helper.concat([String(pidWanted)])
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (root.opened >= 0 || reader.pidWanted !== root.targetPid) return
        try { root.nativeMenu = JSON.parse(text) } catch (e) { root.nativeMenu = null }
      }
    }
  }

  // Keep room for the central notch and leading workspace controls. Collapse
  // remaining menus into a navigable overflow instead of hiding their actions.
  readonly property real screenWidth: root.QsWindow.window && root.QsWindow.window.screen ? root.QsWindow.window.screen.width : 1440
  readonly property real budget: Math.max(46, screenWidth / 2 - (bar && bar.position === "top" ? 320 : 212))
  readonly property real nameLimit: Math.max(36, Math.min(145, budget * 0.42))
  readonly property var menus: {
    var all = Menus.menusFor(targetAppId, app, hasWindow)
    if (nativeMenu && nativeMenu.menus.length) all = [all[0]].concat(nativeMenu.menus)
    var result = [], used = 0
    for (var i = 0; i < all.length; i++) {
      var w = Math.min(i ? 105 : nameLimit, labelMetrics.advanceWidth(all[i].title) * (i ? 1 : 1.12)) + 16
      if (vertical || used + w + (i === all.length - 1 ? 0 : 34) > budget) {
        var extra = all.slice(i).map(function(menu) { return { label: menu.title, children: menu.items, hint: "›" } })
        result.push({ title: vertical ? "☰" : "…", items: extra })
        break
      }
      result.push(all[i])
      used += w
    }
    return result
  }

  property int opened: -1
  property var anchorButton: root
  // The open menu's items; kept while the card fades out.
  property var openItems: []
  property var trail: []
  onOpenedChanged: {
    trail = []
    if (opened >= 0 && opened < menus.length) openItems = menus[opened].items
    else if (opened < 0) { follow(); if (registered) lookup.restart() }
  }
  function close() { opened = -1 }

  function usable(item) { return !item.disabled && !item.sep && (!item.needsWindow || root.hasWindow) }

  // Hyprland's address for a window, as 0x…, or "" when it has none.
  function addressOf(toplevel) {
    if (!toplevel) return ""
    var known = Hyprland.toplevels.values
    for (var i = 0; i < known.length; i++) {
      if (known[i].wayland !== toplevel) continue
      var address = String(known[i].address || "").trim().toLowerCase()
      if (address.indexOf("0x") !== 0) address = "0x" + address
      return /^0x[0-9a-f]+$/.test(address) ? address : ""
    }
    return ""
  }

  // A shortcut on its way to a window: pressed once the card has let go of
  // the keyboard, released a moment later. Press and release go separately
  // because a one-shot send_shortcut can leave the key repeating.
  property var keyJob: null
  function sendKey(state) {
    var job = root.keyJob
    if (!job) return
    Hyprland.dispatch("hl.dsp.send_key_state({ mods = \"" + job.mods + "\", key = \"" + job.key
      + "\", state = \"" + state + "\"" + (job.address ? ", window = \"address:" + job.address + "\"" : "") + " })")
  }
  Timer { id: keyDown; interval: 90; onTriggered: { root.sendKey("down"); keyUp.start() } }
  Timer { id: keyUp; interval: 45; onTriggered: { root.sendKey("up"); root.keyJob = null } }

  function execute(item) {
    if (!usable(item)) return
    if (item.back) {
      openItems = trail[trail.length - 1]
      trail = trail.slice(0, -1)
      return
    }
    if (item.children) {
      trail = trail.concat([openItems])
      openItems = [{ label: "‹  " + item.label, back: true }, { sep: true }].concat(item.children)
      return
    }
    if (item.native !== undefined) {
      // Never interpret menu text as a command. The helper checks ownership again.
      if (nativeMenu && targetPid > 0)
        Quickshell.execDetached(helper.concat([String(targetPid), nativeMenu.service, nativeMenu.path, String(item.native)]))
      close()
      return
    }
    var window = root.target
    close()
    if (item.chord) {
      var chord = Menus.parseChord(item.chord)
      if (!chord || !window || keyDown.running || keyUp.running) return
      root.keyJob = { mods: chord.mods, key: chord.key, address: addressOf(window) }
      keyDown.start()
      return
    }
    var cmd = item.command
    if (cmd === "@close") { if (window) window.close() }
    else root.bar.run(cmd)
  }

  Row {
    id: menuRow
    height: root.height
    Repeater {
      model: root.menus
      delegate: Rectangle {
        id: entry
        required property int index
        required property var modelData
        width: root.vertical ? root.barSize : label.width + 14
        height: menuRow.height
        radius: 5
        color: root.opened === index || hit.containsMouse ? root.rollover : "transparent"
        Text {
          id: label
          anchors.centerIn: parent
          visible: !root.vertical
          width: Math.min(implicitWidth, entry.modelData.bold ? root.nameLimit : 105)
          style: Text.Raised
          styleColor: root.barInk.hslLightness < 0.5 ? "#66ffffff" : "#66000000"
          elide: Text.ElideRight
          textFormat: Text.PlainText
          text: entry.modelData.title
          font.family: root.uiFont
          font.pixelSize: 14
          font.bold: !!entry.modelData.bold
          color: root.barInk
        }
        // On a vertical bar the menus fold into one mark. It is drawn to the
        // bar's own thickness: the font's ☰ comes out small and off-centre.
        Column {
          visible: root.vertical
          anchors.centerIn: parent
          spacing: Math.max(2, Math.round(root.barSize / 9))
          Repeater {
            model: 3
            Rectangle {
              width: Math.round(root.barSize * 0.54)
              height: Math.max(1, Math.round(root.barSize / 13))
              radius: height / 2
              color: root.barInk
            }
          }
        }
        MouseArea {
          id: hit
          anchors.fill: parent
          hoverEnabled: true
          acceptedButtons: Qt.LeftButton | Qt.RightButton
          onClicked: mouse => {
            if (mouse.button === Qt.RightButton) {
              root.close()
              root.bar.run("omarchy-shell shell summon io.github.6-nine.plugin-manager '{}' | grep -qx ok || omarchy-menu summon setup.plugin")
              return
            }
            root.anchorButton = entry
            root.opened = root.opened === entry.index ? -1 : entry.index
          }
          // With a menu open, the pointer carries it along the bar. It takes
          // a pointer that is moving: opening the card can report a single
          // motion at the bar's corner where no pointer is.
          property int moves: 0
          onExited: moves = 0
          onPositionChanged: {
            if (root.opened < 0 || root.opened === entry.index || ++moves < 2) return
            root.anchorButton = entry
            root.opened = entry.index
          }
        }
      }
    }
  }

  FontMetrics { id: labelMetrics; font.family: root.uiFont; font.pixelSize: 14 }
  FontMetrics { id: hintMetrics; font.family: root.uiFont; font.pixelSize: 13 }

  PopupCard {
    id: popup
    anchorItem: root.anchorButton
    bar: root.bar
    owner: root
    open: root.opened >= 0
    padding: 6
    margin: 4
    // Wide enough for the longest label beside its shortcut.
    contentWidth: {
      var widest = 190
      for (var i = 0; i < root.openItems.length; i++) {
        var item = root.openItems[i]
        if (item.sep) continue
        // 10 either side, 12 between the label and its shortcut, and room to breathe.
        var hint = item.hint ? hintMetrics.advanceWidth(item.hint) + 16 : 0
        widest = Math.max(widest, labelMetrics.advanceWidth(item.label) + hint + 34)
      }
      return fittedContentWidth(Math.ceil(widest) + 2 * padding + 8)
    }
    contentHeight: fittedContentHeight(list.implicitHeight)
    Flickable {
      anchors.fill: parent
      clip: true
      contentHeight: list.implicitHeight
      boundsBehavior: Flickable.StopAtBounds
      onContentHeightChanged: contentY = 0
      Column {
        id: list
        width: parent.width
        Repeater {
          model: root.openItems
          delegate: Rectangle {
            id: row
            required property var modelData
            readonly property bool line: !!modelData.sep
            readonly property bool live: root.usable(modelData)
            readonly property bool lit: live && hover.containsMouse
            height: line ? 11 : 29; width: list.width; radius: 6
            color: lit ? "#147aeb" : "transparent"
            Rectangle { visible: row.line; anchors.centerIn: parent; width: parent.width - 20; height: 1; color: "#30ffffff" }
            Text {
              visible: !row.line
              anchors.verticalCenter: parent.verticalCenter
              anchors.left: parent.left; anchors.leftMargin: 10
              anchors.right: hint.left; anchors.rightMargin: 12
              elide: Text.ElideRight
              color: row.live ? root.ink : root.offInk
              textFormat: Text.PlainText
              text: row.modelData.label || ""
              font.family: root.uiFont; font.pixelSize: 14
            }
            Text {
              id: hint
              visible: !row.line
              anchors.verticalCenter: parent.verticalCenter
              anchors.right: parent.right; anchors.rightMargin: 10
              color: !row.live ? root.offInk : row.lit ? root.ink : root.dimInk
              textFormat: Text.PlainText
              text: row.modelData.hint || ""
              font.family: root.uiFont; font.pixelSize: 13
            }
            MouseArea { id: hover; anchors.fill: parent; enabled: !row.line; hoverEnabled: true; onClicked: root.execute(row.modelData) }
          }
        }
      }
  }
  }
}
