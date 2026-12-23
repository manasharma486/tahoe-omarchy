import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Ui
import qs.Commons

BarWidget {
  id: root
  moduleName: "madn.apple"
  readonly property color barInk: bar ? bar.barForeground : "white"
  readonly property color rollover: Qt.alpha(barInk, 0.18)
  readonly property bool opened: panel.shown
  implicitWidth: vertical ? barSize : 30
  implicitHeight: barSize
  readonly property string family: Qt.fontFamilies().indexOf("Inter") >= 0 ? "Inter" : "Adwaita Sans"
  // Omarchy's menu tree comes from MenuSource.qml, the only file here that
  // imports an Omarchy internal (MenuModel.js). It is loaded rather than
  // declared, so when an Omarchy update moves or reshapes that model the
  // widget still loads and the menu shows its fixed rows, "Omarchy Menu…"
  // among them. See ~/.local/share/tahoe/UPDATE-SAFETY.md.
  property url stockSource: Qt.resolvedUrl("MenuSource.qml")
  readonly property var stock: stockLoader.status === Loader.Ready ? stockLoader.item : null
  readonly property bool degraded: !stock || !stock.usable || !stock.defaults.length
  Loader {
    id: stockLoader
    source: root.stockSource
    onStatusChanged: if (status === Loader.Error)
      console.warn("madn.apple: " + root.stockSource + " failed to load (Omarchy's MenuModel.js moved?); showing the fixed menu only")
  }
  property var trail: []
  property bool altHeld: false
  property bool onRight: false
  readonly property string query: search.text.trim()
  readonly property string branch: trail.length ? trail[trail.length - 1] : ""
  readonly property var mainRows: rows("root", query)
  readonly property var subRows: branch ? rows(branch, "") : []
  readonly property var current: onRight ? secondary : primary

  function refresh() { if (stock) stock.refresh() }
  function rows(parentId, query) {
    var out = stock ? stock.rows(parentId, query, altHeld) : []
    if (parentId !== "root") return out
    var shortcuts = [
      {label:"System Settings…", icon:"", action:"tahoe-shell settings", hint:"⌘,"},
      {label:"About This Computer", icon:"", action:"omarchy-launch-about"},
      {label:"Workspace Layout…", icon:"󱂬", action:"omarchy-shell shell summon madn.layout '{}'"},
      {label:"Manage Plugins…", icon:"󰐱", action:"omarchy-shell shell summon io.github.6-nine.plugin-manager '{}' | grep -qx ok || omarchy-menu summon setup.plugin"},
      // Without the tree above this row is the way into Omarchy's menu, so it
      // tries the router as well as the command.
      {label:"Omarchy Menu…", icon:"󰍉", action: degraded ? "omarchy-menu summon root || omarchy menu" : "omarchy-menu summon root"},
      {label:"Lock Screen", icon:"", action:"omarchy-system-lock", hint:"⌃⌘L"}
    ]
    if (query) return out.concat(shortcuts.filter(function(s) { return s.label.toLowerCase().includes(query.toLowerCase()) }))
    if (out.length) out[0].divider = true
    shortcuts[2].divider = true
    shortcuts[5].divider = true
    return shortcuts.slice(0,2).concat(out, shortcuts.slice(2))
  }
  function expandable(row) {
    return row && !row.provider && (row.kind === "menu" || row.kind === "link")
  }
  function activate(row, right) {
    hoverDelay.stop()
    if (!row || row.disabled) return
    if (expandable(row)) {
      trail = right ? trail.concat([row.target]) : [row.target]
      onRight = true
      secondary.reset()
      return
    }
    close()
    // Runtime providers (apps, fonts, kernels, languages etc.) belong to the shell.
    if (row.provider === "apps") Quickshell.execDetached(["desktop-search"])
    else if (row.provider) Quickshell.execDetached(["omarchy-menu","summon",row.target])
    else if (row.action && bar) bar.run(row.action)
  }
  function back() {
    hoverDelay.stop()
    if (branch) {
      trail = trail.slice(0,-1)
      onRight = !!branch
      secondary.reset()
    } else if (search.text) search.clear()
    else close()
  }
  function close() {
    hoverDelay.stop()
    panel.shown = false
    if (bar && bar.activePopout === root && typeof bar.releasePopout === "function") bar.releasePopout(root)
  }
  function open() {
    if (panel.shown) return
    if (bar && typeof bar.requestPopout === "function") bar.requestPopout(root)
    trail = []
    onRight = false
    altHeld = false
    search.clear()
    primary.reset()
    refresh()
    panel.shown = true
    Qt.callLater(function(){ search.forceActiveFocus() })
  }

  Rectangle {
    anchors.fill: parent
    color: hit.containsMouse || panel.shown ? root.rollover : "transparent"
    radius: 6
    Text {
      anchors.centerIn: parent
      text: "\uf179"
      font.family: "JetBrainsMono Nerd Font"
      font.pixelSize: 17
      color: root.barInk
    }
    MouseArea {
      id: hit
      anchors.fill: parent
      hoverEnabled: true
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      onClicked: mouse => {
        if (mouse.button === Qt.RightButton) root.bar.run("xdg-terminal-exec")
        else if (root.opened) root.close()
        else root.open()
      }
    }
  }
  Timer {
    id: hoverDelay
    interval: 210
    property string targetId: ""
    onTriggered: {
      root.trail = targetId ? [targetId] : []
      secondary.reset()
    }
  }
  // A bar widget knows its output already. Anchor directly to that screen
  // instead of having the keyboard launcher infer the focused monitor.
  PanelWindow {
    id: panel
    readonly property string edge: root.bar ? root.bar.position : "top"
    readonly property int topMargin: edge === "top" ? root.barSize + 5 : 6
    readonly property int bottomMargin: edge === "bottom" ? root.barSize + 5 : 6
    property bool shown: false
    visible: shown
    screen: root.QsWindow.window ? root.QsWindow.window.screen : null
    color: "transparent"
    anchors { top: true; right: true; bottom: true; left: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
    onClosed: root.close()
    WlrLayershell.namespace: "madn-apple-menu"
    MouseArea {
      anchors.fill: parent
      acceptedButtons: Qt.AllButtons
      onClicked: root.close()
    }
    MenuCard {
      id: primary
      x: panel.edge === "right" ? panel.width - width - root.barSize - 6 : panel.edge === "left" ? root.barSize + 6 : 6
      y: panel.edge === "bottom" ? panel.height - height - panel.bottomMargin : panel.topMargin
      entries: root.mainRows
      TextInput {
        id: search
        x: 17; y: 8; width: parent.width - 34; height: 30
        focus: true
        clip: true
        verticalAlignment: TextInput.AlignVCenter
        font.family: root.family; font.pixelSize: 14
        color: "white"; selectionColor: "#167aec"
        Text {
          visible: !search.text.length
          anchors.verticalCenter: parent.verticalCenter
          text: "Search Omarchy…"
          color: "#bfffffff"
          font: search.font
        }
        onTextChanged: {
          hoverDelay.stop()
          root.trail = []
          root.onRight = false
          primary.reset()
        }
        Keys.onPressed: event => {
          var k = event.key
          hoverDelay.stop()
          if (k === Qt.Key_Alt) root.altHeld = true
          else if (k === Qt.Key_Escape) root.close()
          else if (k === Qt.Key_Up || k === Qt.Key_Down) root.current.move(k === Qt.Key_Up ? -1 : 1)
          else if (k === Qt.Key_Return || k === Qt.Key_Enter || (k === Qt.Key_Right && (!text || cursorPosition === text.length))) {
            var row = root.current.entries[root.current.cursor]
            if (k !== Qt.Key_Right || root.expandable(row)) root.activate(row, root.onRight)
          } else if ((k === Qt.Key_Left && (root.branch || !text)) || (k === Qt.Key_Backspace && !text)) root.back()
          else return
          event.accepted = true
        }
        Keys.onReleased: event => { if (event.key === Qt.Key_Alt) root.altHeld = false }
      }
    }
    MenuCard {
      id: secondary
      rightSide: true
      visible: !!root.branch
      x: panel.edge === "right" ? primary.x - width - 3 : primary.x + primary.width + 3
      y: Math.max(panel.topMargin, Math.min(panel.height - height - panel.bottomMargin, primary.y + primary.rowOffset))
      entries: root.subRows
      Text {
        x: 15; y: 8; width: parent.width - 30; height: 30
        verticalAlignment: Text.AlignVCenter
        font.family: root.family; font.pixelSize: 14; font.weight: Font.DemiBold
        color: "white"; elide: Text.ElideRight
        textFormat: Text.PlainText
        text: "‹   " + (root.stock ? root.stock.pathFor(root.branch) : "")
        MouseArea { anchors.fill: parent; onClicked: root.back() }
      }
      HoverHandler { onHoveredChanged: if (hovered) hoverDelay.stop() }
    }
  }

  component MenuCard: Rectangle {
    id: card
    property bool rightSide: false
    required property var entries
    property alias cursor: view.currentIndex
    readonly property real rowOffset: view.currentItem ? view.currentItem.y - view.contentY : 0
    width: Math.min(rightSide ? 320 : 272, Math.max(145, Math.floor((panel.width - 16 - (root.vertical ? root.barSize : 0))/2)))
    height: Math.min(Math.max(90, panel.height - root.barSize - 12), Math.max(34, view.contentHeight) + 52)
    radius: 15
    color: "#db23232c"
    border.color: "#50ffffff"
    opacity: panel.shown && visible ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: Style.duration(105); easing.type: Easing.OutCubic } }
    function reset() {
      view.currentIndex = entries.length ? 0 : -1
      if (entries.length && entries[0].disabled) move(1)
      view.positionViewAtBeginning()
    }
    function move(direction) {
      for (var i = 0; i < entries.length; i++) {
        view.currentIndex = (view.currentIndex + direction + entries.length) % entries.length
        if (!entries[view.currentIndex].disabled) break
      }
      if (!rightSide) root.trail = []
    }
    Rectangle { x: 12; y: 41; width: parent.width - 24; height: 1; color: "#35ffffff" }
    Text {
      anchors.horizontalCenter: parent.horizontalCenter
      y: 53; color: "#bfffffff"; font.family: root.family; font.pixelSize: 14
      visible: !card.entries.length
      text: "No matches"
    }
    ListView {
      id: view
      anchors.fill: parent
      anchors.margins: 6
      anchors.topMargin: 46
      clip: true
      boundsBehavior: Flickable.StopAtBounds
      highlightMoveDuration: 0
      model: card.entries
      delegate: Item {
        id: row
        required property var modelData
        required property int index
        width: view.width
        height: bg.height + (modelData.divider ? 9 : 0)
        Rectangle { visible: !!row.modelData.divider; x: 9; y: 4; width: parent.width - 18; height: 1; color: "#30ffffff" }
        Rectangle {
          id: bg
          anchors.bottom: parent.bottom
          width: parent.width; height: row.modelData.detail ? 45 : 29; radius: 7
          opacity: row.modelData.disabled ? 0.48 : 1
          color: view.currentIndex === row.index && !row.modelData.disabled && (root.onRight === card.rightSide || (!card.rightSide && root.branch)) ? "#167aec" : "transparent"
          Text {
            x: 6; width: 23; anchors.verticalCenter: parent.verticalCenter
            horizontalAlignment: Text.AlignHCenter
            font.family: row.modelData.iconFont || "JetBrainsMono Nerd Font"
            textFormat: Text.PlainText; font.pixelSize: 15; color: "white"; text: row.modelData.icon || ""
          }
          Column {
            x: 35; width: suffix.x - x - 5; anchors.verticalCenter: parent.verticalCenter
            Text {
              width: parent.width; elide: Text.ElideRight; textFormat: Text.PlainText
              font.family: root.family; font.pixelSize: 14; color: "white"
              text: row.modelData.label
            }
            Text {
              visible: !!text; width: parent.width; elide: Text.ElideRight; textFormat: Text.PlainText
              font.family: root.family; font.pixelSize: 11; color: "#cfffffff"
              text: row.modelData.detail || ""
            }
          }
          Text {
            id: suffix
            anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter
            font.family: root.family; font.pixelSize: row.modelData.hint ? 12 : 19; color: "#dbffffff"
            textFormat: Text.PlainText
            text: root.expandable(row.modelData) ? "›" : row.modelData.hint || ""
          }
          MouseArea {
            anchors.fill: parent; hoverEnabled: true
            onPositionChanged: {
              if (row.modelData.disabled) return
              if (card.cursor === row.index && root.onRight === card.rightSide && (!root.expandable(row.modelData) || card.rightSide || root.branch === row.modelData.target)) return
              card.cursor = row.index
              root.onRight = card.rightSide
              hoverDelay.stop()
              if (!card.rightSide) {
                hoverDelay.targetId = root.expandable(row.modelData) ? row.modelData.target : ""
                hoverDelay.start()
              }
            }
            onClicked: root.activate(row.modelData, card.rightSide)
          }
        }
      }
    }
  }
}
