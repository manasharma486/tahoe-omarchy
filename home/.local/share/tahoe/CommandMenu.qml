import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland

PanelWindow {
  id: win
  visible: false
  color: "transparent"
  WlrLayershell.namespace: "tahoe-command-menu"
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
  exclusionMode: ExclusionMode.Ignore
  anchors { left: true; right: true; top: true; bottom: true }

  // Colours, type, metrics and reduce-motion, shared with Spotlight.
  LauncherStyle { id: launcherStyle; viewWidth: win.width; viewHeight: win.height }
  property var selections: []
  property int previousDepth: 0
  property int wanted: 0
  property bool starting: false
  // Header, footer and the padding above and below the rows.
  readonly property int chrome: launcherStyle.headerHeight + launcherStyle.footerHeight + 16
  readonly property int room: height - 2 * launcherStyle.margin - chrome
  // Rows shrink a little on a short screen so that more of them fit.
  readonly property int rowH: Math.max(launcherStyle.rowHeight - 6, Math.min(launcherStyle.rowHeight, Math.floor(room / 11)))
  readonly property int maxRows: Math.max(launcherStyle.rowsThatFit(chrome, 11), Math.min(11, Math.floor(room / rowH)))
  property bool shown: false
  property point lastPointer: Qt.point(-1, -1)

  IpcHandler {
    target: "commandMenu"
    function open(): void { win.present() }
    function close(): void { win.dismiss() }
    function toggle(): void { if (win.visible) win.dismiss(); else win.present() }
    function quit(): void { Qt.quit() }
  }
  Component.onCompleted: loadStock()
  function present() {
    if (visible) return
    starting = true
    var monitor = Hyprland.focusedMonitor
    var output = monitor && Quickshell.screens.find(s => s.name === monitor.name)
    if (output) screen = output
    launcherStyle.refresh()
    dataModel.altHeld = false
    dataModel.reset()
    selections = []
    previousDepth = 0
    wanted = 0
    lastPointer = Qt.point(-1, -1)
    visible = true
    input.forceActiveFocus()
    settle()
    starting = false
    Qt.callLater(function() {
      if (!win.visible) return
      win.shown = true
      input.forceActiveFocus()
    })
  }
  function dismiss() {
    visible = false
    shown = false
    slide.stop()
    movement.x = 0
    dataModel.altHeld = false
  }
  function choose(index) {
    if (index < 0 || index >= dataModel.rows.length || dataModel.rows[index].disabled) return
    selections[dataModel.depth] = index
    dataModel.activate(index)
  }
  function settle() {
    var rows = dataModel.rows
    if (!rows.length) { results.currentIndex = -1; return }
    var i = Math.min(Math.max(wanted,0),rows.length-1)
    for (var n = 0; n < rows.length && rows[i].disabled; n++) i = (i+1) % rows.length
    results.currentIndex = rows[i].disabled ? -1 : i
    if (i === 0) results.positionViewAtBeginning()
    else results.positionViewAtIndex(i,ListView.Contain)
  }
  function step(delta) {
    var rows = dataModel.rows
    var i = results.currentIndex
    if (!rows.length) return
    for (var n = 0; n < rows.length; n++) {
      i = (i + delta + rows.length) % rows.length
      if (!rows[i].disabled) {
        wanted = i
        results.currentIndex = i
        results.positionViewAtIndex(i,ListView.Contain)
        break
      }
    }
  }

  // UPDATE-SAFETY: MenuData.qml imports Omarchy's MenuModel.js by path. It is
  // created here at run time rather than declared, so when an Omarchy update
  // moves or reshapes that model the palette still starts and lists the
  // built-in rows below, "Omarchy Menu…" first. See UPDATE-SAFETY.md.
  property url stockSource: Qt.resolvedUrl("MenuData.qml")
  property QtObject stockModel: null
  readonly property QtObject dataModel: stockModel && stockModel.usable ? stockModel : fallbackModel
  onDataModelChanged: Qt.callLater(settle)
  function loadStock() {
    var component = Qt.createComponent(stockSource)
    if (component.status === Component.Ready) stockModel = component.createObject(win)
    if (!stockModel) console.warn("tahoe menu: " + stockSource + " failed to load (Omarchy's MenuModel.js moved?); using the built-in list. " + component.errorString())
  }
  QtObject {
    id: fallbackModel
    signal dismissRequested()
    property string query: ""
    property bool altHeld: false
    readonly property bool loading: false
    readonly property int depth: 0
    readonly property string breadcrumb: "Omarchy"
    readonly property var fixed: [
      { icon:"󰍉", label:"Omarchy Menu…", detail:"Omarchy's own menu", action:"omarchy-menu summon root || omarchy menu" },
      { icon:"󰀻", label:"Applications", value:"⇧⌘Space", action:"desktop-search" },
      // The shell's overview where it exists, else the window spread.
      { icon:"󰖲", label:"Show All Windows", value:"⌘↑", action:"r=$(tahoe-shell ipc overview toggle 2>&1) && [[ $r != 'Target not found'* && $r != 'Function not found'* ]] || desktop-search windows" },
      { icon:"󰈈", label:"Quick Look", action:"tahoe-quicklook" },
      { icon:"󰐱", label:"Manage Plugins", action:"omarchy-shell shell summon io.github.6-nine.plugin-manager '{}'" },
      { icon:"󰌾", label:"Lock Screen", action:"omarchy-system-lock || loginctl lock-session" }
    ]
    readonly property var rows: {
      var needle = query.trim().toLowerCase()
      return needle ? fixed.filter(function(row) { return row.label.toLowerCase().includes(needle) }) : fixed
    }
    function reset() { altHeld = false; query = "" }
    function back() { if (query) query = ""; else dismissRequested() }
    function activate(index) {
      var row = rows[index]
      if (!row) return
      dismissRequested()
      Quickshell.execDetached(["env", "-u", "MALLOC_CONF", "bash", "-lc", row.action])
    }
  }
  Connections {
    target: win.dataModel
    ignoreUnknownSignals: true
    function onDismissRequested() { win.dismiss() }
    function onQueryChanged() {
      if (input.text !== win.dataModel.query) input.text = win.dataModel.query
      win.wanted = 0
      Qt.callLater(win.settle)
    }
    function onRowsChanged() { Qt.callLater(win.settle) }
    function onDepthChanged() {
      var depth = win.dataModel.depth
      var forward = depth > win.previousDepth
      win.previousDepth = depth
      win.wanted = forward ? 0 : (win.selections[depth] || 0)
      if (!win.starting && win.visible && !launcherStyle.reduceMotion) {
        slide.stop()
        movement.x = forward ? 48 : -48
        slide.restart()
      }
      Qt.callLater(win.settle)
    }
  }
  // Plain text only: labels, values and breadcrumbs may come from the user's
  // own omarchy-menu.jsonc and are never markup.
  component Label: LauncherStyle.Label { theme: launcherStyle }
  Rectangle {
    anchors.fill: parent
    color: launcherStyle.scrim
    opacity: win.shown ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: win.shown ? launcherStyle.dur(115) : 0 } }
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onClicked: win.dismiss() }
  }
  // Shadow, fill and rim come from the style; it also swallows clicks. It is
  // never clipped (the shadow lies outside), only the rows inside it are.
  LauncherStyle.Surface {
    id: surface
    theme: launcherStyle
    readonly property int headerH: launcherStyle.headerHeight
    readonly property int footerH: launcherStyle.footerHeight
    width: Math.min(620, launcherStyle.panelWidth)
    height: win.chrome + win.rowH * Math.min(win.maxRows,Math.max(2, dataModel.rows.length))
    anchors.horizontalCenter: parent.horizontalCenter
    y: launcherStyle.panelY(win.chrome + win.maxRows * win.rowH)
    scale: win.shown ? 1 : 0.965
    opacity: win.shown ? 1 : 0
    Behavior on scale { NumberAnimation { duration: win.shown ? launcherStyle.dur(155) : 0; easing.type: Easing.OutCubic } }
    Behavior on opacity { NumberAnimation { duration: win.shown ? launcherStyle.dur(110) : 0; easing.type: Easing.OutCubic } }
    Behavior on height { enabled: win.shown && !launcherStyle.reduceMotion; NumberAnimation { duration: launcherStyle.dur(130); easing.type: Easing.OutCubic } }
    Rectangle {
      id: backPlate
      x: 14; y: Math.round((surface.headerH - height) / 2); width: 36; height: 36; radius: 12
      color: dataModel.depth && backHover.containsMouse ? launcherStyle.fillHover : "transparent"
      Label {
        anchors.centerIn: parent
        text: dataModel.depth ? "" : ""
        font.family: launcherStyle.fontSymbols; font.pixelSize: dataModel.depth ? 23 : 20
        color: launcherStyle.textSecondary
      }
      MouseArea {
        id: backHover
        anchors.fill: parent
        hoverEnabled: true
        onClicked: { if (dataModel.depth) dataModel.back(); input.forceActiveFocus() }
      }
    }
    TextInput {
      id: input
      x: 58; width: Math.max(1, parent.width - x - 20); height: surface.headerH
      focus: true; clip: true
      font.family: launcherStyle.fontFamily; font.pixelSize: launcherStyle.fontQuery
      color: launcherStyle.textPrimary; selectionColor: launcherStyle.accent; selectedTextColor: launcherStyle.selectedInk
      verticalAlignment: TextInput.AlignVCenter
      selectByMouse: true
      cursorVisible: activeFocus && (text.length > 0 || !dataModel.depth)
      Label {
        width: parent.width
        anchors.verticalCenter: parent.verticalCenter
        visible: !input.text && !input.preeditText
        text: dataModel.depth ? dataModel.breadcrumb : "Search Omarchy…"
        color: dataModel.depth ? launcherStyle.textPrimary : launcherStyle.textTertiary
        font.pixelSize: dataModel.depth ? launcherStyle.fontQuery - 3 : launcherStyle.fontQuery
        elide: Text.ElideLeft
      }
      onTextChanged: if (dataModel.query !== text) dataModel.query = text
      Keys.onPressed: event => {
        var k = event.key
        if (k === Qt.Key_Space && (event.modifiers & Qt.MetaModifier) && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier))) {
          win.dismiss()
          if (event.modifiers & Qt.ShiftModifier) Quickshell.execDetached(["desktop-search"])
        } else if (k === Qt.Key_Escape) win.dismiss()
        else if (k === Qt.Key_Alt) dataModel.altHeld = true
        else if (k === Qt.Key_Up || k === Qt.Key_Backtab) win.step(-1)
        else if (k === Qt.Key_Down || k === Qt.Key_Tab) win.step(1)
        else if (k === Qt.Key_PageDown || k === Qt.Key_PageUp) {
          win.wanted = Math.max(0,results.currentIndex + (k === Qt.Key_PageUp ? -1 : 1) * win.maxRows)
          win.settle()
        } else if (k === Qt.Key_Return || k === Qt.Key_Enter) win.choose(results.currentIndex)
        else if (k === Qt.Key_Right && cursorPosition === text.length && !selectedText && dataModel.rows[results.currentIndex]?.expandable) win.choose(results.currentIndex)
        else if ((k === Qt.Key_Left || k === Qt.Key_Backspace) && !text && dataModel.depth) dataModel.back()
        else return
        event.accepted = true
      }
      Keys.onReleased: event => { if (event.key === Qt.Key_Alt) dataModel.altHeld = false }
    }
    Rectangle { x: 1; y: surface.headerH - 1; width: parent.width - 2; height: 1; color: launcherStyle.separator }
    Item {
      id: body
      x: 10; y: surface.headerH + 8; width: parent.width - 20; height: Math.max(1,parent.height - win.chrome); clip: true
      ListView {
        id: results
        anchors.fill: parent
        boundsBehavior: Flickable.StopAtBounds
        model: dataModel.rows
        highlightMoveDuration: 0
        transform: Translate { id: movement }
        NumberAnimation { id: slide; target: movement; property: "x"; to: 0; duration: launcherStyle.dur(175); easing.type: Easing.OutCubic }
        delegate: Item {
          id: row
          required property var modelData
          required property int index
          readonly property bool selected: ListView.isCurrentItem && !modelData.disabled
          width: results.width; height: win.rowH
          opacity: modelData.disabled ? 0.45 : 1
          Rectangle {
            anchors.fill: parent; anchors.margins: 1
            radius: launcherStyle.rowRadius
            color: row.selected ? launcherStyle.accent : "transparent"
          }
          Label {
            x: 10; width: 35; height: parent.height
            text: row.modelData.icon || "·"
            font.family: row.modelData.iconFont || launcherStyle.fontSymbols; font.pixelSize: 18
            horizontalAlignment: Text.AlignHCenter
            color: row.selected ? launcherStyle.selectedInk : launcherStyle.textSecondary
          }
          Label {
            id: mainLabel
            x: 51; height: parent.height
            width: Math.max(1,valueLabel.x-x-14)
            font.pixelSize: launcherStyle.fontRow + 1; font.weight: Font.Medium
            color: row.selected ? launcherStyle.selectedInk : launcherStyle.textPrimary
            text: row.modelData.label || ""
          }
          Label {
            id: valueLabel
            anchors.right: arrow.left; anchors.rightMargin: 10
            // Narrower on a narrow panel, so the label stays readable.
            width: Math.min(implicitWidth, parent.width * (parent.width < 380 ? 0.3 : 0.44))
            height: parent.height; font.pixelSize: launcherStyle.fontNote
            color: row.selected ? launcherStyle.selectedSecondary : launcherStyle.textSecondary
            text: row.modelData.value || row.modelData.detail || ""
            elide: Text.ElideLeft
          }
          Label {
            id: arrow
            anchors.right: parent.right; anchors.rightMargin: 19
            width: row.modelData.expandable ? 11 : 0; height: parent.height
            text: row.modelData.expandable ? "" : ""
            font.family: launcherStyle.fontSymbols; font.pixelSize: 15
            color: row.selected ? launcherStyle.selectedInk : launcherStyle.textTertiary
          }
          MouseArea {
            anchors.fill: parent; hoverEnabled: true; enabled: !row.modelData.disabled
            onPositionChanged: mouse => {
              // Mapping a new surface and sliding a row under a stationary
              // pointer both produce move events. Only real motion selects.
              var pt = mapToGlobal(mouse.x, mouse.y)
              var prev = win.lastPointer
              win.lastPointer = pt
              if (prev.x === -1 || (Math.abs(pt.x-prev.x) < 0.5 && Math.abs(pt.y-prev.y) < 0.5)
                  || !win.shown || slide.running || results.moving) return
              win.wanted = row.index
              results.currentIndex = row.index
            }
            onClicked: win.choose(row.index)
          }
        }
      }
      Rectangle {
        width: 3; radius: 2; color: launcherStyle.scrollbar
        anchors.right: parent.right
        visible: results.contentHeight > results.height && results.moving
        height: Math.max(18, results.visibleArea.heightRatio * parent.height)
        y: parent.height * results.visibleArea.yPosition
      }
      Label {
        anchors.centerIn: parent; visible: !results.count
        width: Math.min(implicitWidth, parent.width - 16)
        color: launcherStyle.textSecondary
        text: dataModel.loading ? "Loading commands…" : input.text ? "No matching commands" : "No available commands"
      }
    }
    Rectangle { x: 1; y: parent.height - surface.footerH; width: parent.width-2; height: 1; color: launcherStyle.separator }
    // Each hint does what its key does, then hands the keyboard back.
    Row {
      id: hints
      readonly property bool labels: surface.width > 305
      anchors.horizontalCenter: parent.horizontalCenter
      y: parent.height - surface.footerH + Math.round((surface.footerH - height) / 2)
      height: 22; spacing: surface.width < 470 ? 10 : 23
      LauncherStyle.KeyHint {
        theme: launcherStyle; key: "↑ ↓"; label: "Navigate"; showLabel: hints.labels
        onClicked: { win.step(1); input.forceActiveFocus() }
      }
      LauncherStyle.KeyHint {
        theme: launcherStyle; key: "↵"; label: "Select"; showLabel: hints.labels
        onClicked: { win.choose(results.currentIndex); input.forceActiveFocus() }
      }
      LauncherStyle.KeyHint {
        theme: launcherStyle; key: "←"; label: "Back"; showLabel: hints.labels
        visible: dataModel.depth > 0 && surface.width > 410
        onClicked: { dataModel.back(); input.forceActiveFocus() }
      }
      LauncherStyle.KeyHint {
        theme: launcherStyle; key: "esc"; label: "Close"; showLabel: hints.labels
        onClicked: win.dismiss()
      }
    }
  }
}
