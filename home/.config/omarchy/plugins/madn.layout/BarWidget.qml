import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "madn.layout"
  readonly property color barInk: bar ? bar.barForeground : "white"
  readonly property color rollover: Qt.alpha(barInk, 0.18)
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  readonly property var monitor: {
    var window = root.QsWindow.window
    return window && window.screen ? Hyprland.monitorFor(window.screen) : Hyprland.focusedMonitor
  }
  readonly property int workspaceId: monitor && monitor.activeWorkspace ? monitor.activeWorkspace.id : -1
  readonly property var modes: ["dwindle", "scrolling", "floating"]
  // Schematic marks keep the layout legible regardless of icon-font version.
  component LayoutMark: Item {
    id: mark
    property color ink: "white"
    required property string mode
    width: 18
    height: 14
    Rectangle {
      visible: mark.mode === "dwindle"
      anchors.fill: parent
      color: "transparent"
      border.color: mark.ink
      border.width: 1
      radius: 3
      Rectangle { x: 8; width: 1; height: parent.height; color: mark.ink }
      Rectangle { x: 9; y: 6; width: 9; height: 1; color: mark.ink }
    }
    Row {
      visible: mark.mode === "scrolling"
      spacing: 2
      Repeater {
        model: 3
        Rectangle {
          required property int index
          width: index === 1 ? 6 : 4
          height: 14
          radius: 1
          color: index === 1 ? "#65ffffff" : "transparent"
          border.color: mark.ink
        }
      }
    }
    Item {
      visible: mark.mode === "floating"
      anchors.fill: parent
      Rectangle {
        width: 12; height: 9; radius: 2; border.color: mark.ink; color: "transparent"
      }
      Rectangle {
        x: 5; y: 4; width: 13; height: 10; radius: 2; border.color: mark.ink; color: mark.ink.hslLightness < 0.5 ? "#eee8edf1" : "#ee394050"
      }
    }
  }
  property string currentMode: "dwindle"
  property string defaultMode: ""
  property bool opened: false
  property int cursor: -1
  property bool pending: false
  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  // UPDATE-SAFETY: Omarchy's layout commands, <layoutCommand>toggle|default|
  // current. They are looked for when the widget loads and when the panel
  // opens; if an update renamed or removed one, the six layout rows dim and
  // take no clicks (the plugin manager row still works) instead of running
  // nothing. Rename here; see ~/.local/share/tahoe/UPDATE-SAFETY.md.
  property string layoutCommand: "omarchy-hyprland-workspace-layout-"
  property bool layoutCommandsMissing: false
  Process {
    id: commandProbe
    // A login shell, so PATH is the one bar.run() gives these commands.
    command: ["bash", "-lc", 'for c in toggle default current; do command -v "$1$c" >/dev/null 2>&1 || exit 1; done', "probe", root.layoutCommand]
    onExited: function(code) {
      if (code !== 0 && !root.layoutCommandsMissing)
        console.warn("madn.layout: " + root.layoutCommand + "{toggle,default,current} not all on PATH; layout rows disabled")
      root.layoutCommandsMissing = code !== 0
    }
  }
  function open() {
    cursor = -1
    refresh()
    opened = true
    if (!commandProbe.running) commandProbe.running = true
    if (!defaultRead.running) defaultRead.running = true
  }
  function close() { opened = false }
  function manage() {
    close()
    if (bar) Qt.callLater(function() {
      if (root.bar) root.bar.run("omarchy-shell shell summon io.github.6-nine.plugin-manager '{}' | grep -qx ok || omarchy-menu summon setup.plugin")
    })
  }
  function activate(n) {
    if (n === 6) { manage(); return }
    if (n < 0 || n > 5 || !bar || workspaceId < 1 || layoutCommandsMissing) return
    var mode = modes[n % 3]
    var command = layoutCommand + (n < 3 ? "toggle " : "default ") + mode
    if (n < 3 && monitor && !monitor.focused) {
      if (!/^[a-zA-Z0-9._-]+$/.test(monitor.name)) return
      command = "hyprctl dispatch " + Util.shellQuote('hl.dsp.focus({ monitor = "' + monitor.name + '" })') + " >/dev/null && " + command
    }
    close()
    bar.run(command)
  }
  function refresh() {
    if (workspaceId < 1) return
    if (modeRead.running) { pending = true; return }
    pending = false
    modeRead.command = [layoutCommand + "current", String(workspaceId)]
    modeRead.running = true
  }
  onWorkspaceIdChanged: Qt.callLater(root.refresh)
  Component.onCompleted: { Qt.callLater(root.refresh); commandProbe.running = true }
  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (event.name === "configreloaded") root.refresh()
    }
  }
  // Omarchy's layout commands call this after applying a change, including Super+L.
  // UPDATE-SAFETY: the target name is theirs. If they stop calling it, the
  // mark only catches up on a workspace switch, a config reload, or opening
  // the panel.
  ShellIpc {
    target: "omarchy.workspaces"
    function refresh(): void { root.broadcast("refresh") }
  }
  Process {
    id: modeRead
    stdout: StdioCollector {
      onStreamFinished: {
        var mode = text.trim()
        if (!root.pending && root.modes.indexOf(mode) >= 0) root.currentMode = mode
      }
    }
    onExited: if (root.pending) Qt.callLater(root.refresh)
  }
  Process {
    id: defaultRead
    command: [root.layoutCommand + "default"]
    stdout: StdioCollector {
      onStreamFinished: root.defaultMode = text.trim()
    }
  }

  Rectangle {
    anchors.fill: button
    anchors.margins: 2
    radius: 6
    color: root.opened || button.tooltipHovered ? root.rollover : "transparent"
  }
  WidgetButton {
    id: button
    bar: root.bar
    anchors.centerIn: parent
    width: implicitWidth
    height: implicitHeight
    hasVisualContent: true
    labelVisible: false
    LayoutMark { anchors.centerIn: parent; mode: root.currentMode; ink: root.barInk }
    fontFamily: "JetBrainsMono Nerd Font"
    fontSize: 17
    foreground: root.barInk
    horizontalMargin: 6
    // A vertical bar gives every widget its own thickness across and takes
    // the length from the widget: a square slot, not one measured off the
    // hidden label.
    fixedWidth: root.vertical ? -1 : 29
    fixedHeight: root.vertical ? root.barSize : -1
    tooltipText: root.opened ? "" : strings.t("tooltip").arg(strings.t(root.currentMode))
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) root.manage()
      else if (root.opened) root.close()
      else root.open()
    }
  }

  component LabelText: Text {
    textFormat: Text.PlainText
    font.family: "Inter"
    font.pixelSize: 14
    color: "white"
    elide: Text.ElideRight
  }

  KeyboardPanel {
    id: panel
    bar: root.bar
    owner: root
    anchorItem: button
    open: root.opened
    gap: 4
    margin: 5
    padding: 6
    contentWidth: fittedContentWidth(252)
    contentHeight: fittedContentHeight(body.implicitHeight)
    focusTarget: catcher

    PanelKeyCatcher {
      id: catcher
      anchors.fill: parent
      function move(step) {
        root.cursor = root.cursor < 0 ? (step < 0 ? 6 : 0) : (root.cursor + step + 7) % 7
      }
      onMoveRequested: function(dx, dy) { move(dy || dx) }
      onTabRequested: function(direction) { move(direction) }
      onActivateRequested: root.activate(root.cursor)
      onCloseRequested: root.close()

      Column {
        id: body
        width: parent.width
        Repeater {
          model: 7
          delegate: Column {
            id: itemRow
            required property int index
            readonly property bool manager: index === 6
            readonly property string mode: root.modes[index % 3]
            readonly property bool selected: !manager && mode === (index < 3 ? root.currentMode : root.defaultMode)
            width: body.width
            Item {
              width: parent.width
              height: itemRow.index === 3 || itemRow.manager ? 11 : 0
              visible: height > 0
              Rectangle { anchors.centerIn: parent; height: 1; width: parent.width - 18; color: "#30ffffff" }
            }
            LabelText {
              visible: itemRow.index === 0 || itemRow.index === 3
              width: parent.width
              height: 24
              leftPadding: 10
              verticalAlignment: Text.AlignVCenter
              font.pixelSize: 12
              font.weight: Font.DemiBold
              color: "#baffffff"
              text: itemRow.index === 0 ? strings.t("workspace").arg(root.workspaceId) : strings.t("default")
            }
            Rectangle {
              width: parent.width
              height: 29
              radius: 6
              opacity: !itemRow.manager && root.layoutCommandsMissing ? 0.4 : 1
              color: root.cursor === itemRow.index ? "#147aeb" : "transparent"
              LabelText {
                anchors.verticalCenter: parent.verticalCenter
                x: 9
                width: 21
                horizontalAlignment: Text.AlignHCenter
                font.family: "JetBrainsMono Nerd Font"
                font.pixelSize: 16
                text: itemRow.manager ? "󰐱" : ""
              }
              LayoutMark {
                visible: !itemRow.manager
                x: 10
                anchors.verticalCenter: parent.verticalCenter
                mode: itemRow.mode
              }
              LabelText {
                anchors.verticalCenter: parent.verticalCenter
                x: 39
                width: parent.width - 70
                text: strings.t(itemRow.manager ? "plugins" : itemRow.mode)
              }
              LabelText {
                visible: itemRow.selected
                anchors.right: parent.right
                anchors.rightMargin: 11
                anchors.verticalCenter: parent.verticalCenter
                text: "✓"
                font.bold: true
              }
              MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                onEntered: root.cursor = itemRow.index
                onPositionChanged: root.cursor = itemRow.index
                onExited: if (root.cursor === itemRow.index) root.cursor = -1
                onClicked: root.activate(itemRow.index)
              }
            }
          }
        }
      }
    }
  }
}
