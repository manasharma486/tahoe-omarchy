import QtQuick
import Quickshell
import Quickshell.Services.UPower
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// macOS-style battery for the menu bar: the level in the menu bar's
// proportional face beside a drawn battery. It reads UPower's display device,
// as the stock power widget does, and opens that widget's own panel, loaded
// from the Omarchy install and kept out of sight behind this one.
BarWidget {
  id: root
  moduleName: "madn.battery"
  readonly property color barInk: bar ? bar.barForeground : "white"
  readonly property color rollover: Qt.alpha(barInk, 0.18)

  // Stand-ins for `omarchy agent look plugin --set`; -1 and "" follow UPower.
  property int previewPercent: -1
  property string previewMode: ""

  readonly property var device: UPower.displayDevice
  readonly property bool present: previewPercent >= 0 || !!(device && device.isPresent)
  readonly property int percent: {
    if (previewPercent >= 0) return Math.min(100, previewPercent)
    if (!device || !device.isPresent) return 0
    var value = Number(device.percentage) || 0
    // UPower reports 0..1 here; tolerate 0..100.
    return Math.max(0, Math.min(100, Math.round(value <= 1 ? value * 100 : value)))
  }
  readonly property bool onBattery: previewMode !== "" ? previewMode === "battery" : UPower.onBattery
  readonly property bool full: previewMode !== "" ? previewMode === "full"
    : !!device && device.state === UPowerDeviceState.FullyCharged
  readonly property bool charging: present && !onBattery && !full
    && (previewMode !== "" ? previewMode === "charging" : device.state === UPowerDeviceState.Charging)
  readonly property bool low: present && onBattery && percent <= 20
  readonly property bool showPercentage: setting("showPercentage", true) !== false
  // Inter when it is installed, otherwise the menu bar's own face.
  readonly property string face: Qt.fontFamilies().indexOf("Inter") !== -1 ? "Inter" : "Adwaita Sans"

  // A machine without a battery shows nothing and takes no room.
  visible: present
  implicitWidth: present ? (vertical ? barSize : content.implicitWidth + 14) : 0
  implicitHeight: present ? barSize : 0

  readonly property string tooltip: {
    var value = Commons.I18n.formatNumber(percent)
    if (full) return strings.t("tooltip.full")
    if (charging) return strings.t("tooltip.charging").arg(value)
    return strings.t(onBattery ? "tooltip.battery" : "tooltip.plugged").arg(value)
  }

  // ---- Power panel: open/close/opened is the shape the bar asks of a widget
  //      that owns a panel, so `omarchy-shell shell toggle madn.battery` works.
  //
  // UPDATE-SAFETY: panelSource is the one Omarchy internal this widget needs.
  // When an update moves or reshapes that panel the battery still shows; a
  // click then asks the shell for the stock power panel (which answers only
  // while omarchy.power is on the bar) and otherwise says why nothing opened.
  // Fix the path here; see ~/.local/share/tahoe/UPDATE-SAFETY.md.
  property string panelSource: "file://" + (Quickshell.env("OMARCHY_PATH") || "/usr/share/omarchy") + "/shell/plugins/panels/power/Panel.qml"
  readonly property var panel: panelLoader.status === Loader.Ready ? panelLoader.item : null
  function panelCan(method) { return !!panel && typeof panel[method] === "function" }
  readonly property bool opened: panel ? panel.opened === true : false
  function open() { if (!present) return; if (panelCan("open")) panel.open(); else stockFallback() }
  function close() { if (panelCan("close")) panel.close() }
  function togglePanel() {
    if (!present) return
    if (panelCan("toggle")) panel.toggle()
    else stockFallback()
  }
  function stockFallback() {
    console.warn("madn.battery: no usable power panel at " + panelSource + "; asking the shell for omarchy.power")
    if (bar) bar.run("omarchy-shell shell summon omarchy.power '{}' 2>/dev/null | grep -qx ok"
      + " || notify-send -a Tahoe 'Power panel unavailable' 'Omarchy moved its power panel. See ~/.local/share/tahoe/UPDATE-SAFETY.md'")
  }

  function injectPanel() {
    var target = panel
    if (!target) return
    if ("bar" in target) target.bar = root.bar
  }
  onBarChanged: injectPanel()

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  // The stock widget, button and all. Invisible, it takes no clicks, but its
  // button still stands where this widget does, so its panel opens from here.
  Loader {
    id: panelLoader
    anchors.fill: parent
    visible: false
    active: root.present
    source: root.panelSource
    onLoaded: { root.injectPanel(); Qt.callLater(root.injectPanel) }
    onStatusChanged: if (status === Loader.Error) console.warn("madn.battery: " + root.panelSource + " failed to load; the power panel is unavailable until the path is fixed")
  }

  Rectangle {
    anchors.fill: parent
    anchors.topMargin: Math.max(0, (parent.height - 24) / 2)
    anchors.bottomMargin: anchors.topMargin
    radius: 5
    color: root.opened || hit.containsMouse ? root.rollover : "transparent"
  }

  Row {
    id: content
    anchors.centerIn: parent
    spacing: 5
    // Right-to-left languages read the level after the battery.
    layoutDirection: Commons.I18n.rightToLeft ? Qt.RightToLeft : Qt.LeftToRight

    Text {
      visible: !root.vertical && root.showPercentage && (!root.QsWindow.window || !root.QsWindow.window.screen || root.QsWindow.window.screen.width >= 1200)
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: strings.t("percent").arg(Commons.I18n.formatNumber(root.percent))
      color: root.barInk
      font.family: root.face
      font.pixelSize: 14
      font.features: { "tnum": 1 }
    }

    Item {
      id: battery
      // Fitted to the thickness the host gives the vertical bar.
      scale: root.vertical ? Math.min(1, Math.max(0, root.barSize - 6) / width) : 1
      anchors.verticalCenter: parent.verticalCenter
      width: 27
      height: 12

      Rectangle {
        id: shell
        width: 24
        height: 12
        radius: 3.5
        color: "transparent"
        border.width: 1
        border.color: Qt.alpha(root.barInk, 0.72)
      }
      Rectangle {
        x: 2; y: 2
        height: 8
        radius: 1.75
        width: Math.max(2, Math.round(20 * root.percent / 100))
        color: root.low ? "#ff453a" : root.charging ? "#30d158" : root.barInk
      }
      Rectangle {
        x: 25; y: 4
        width: 2; height: 4
        radius: 1
        color: Qt.alpha(root.barInk, 0.72)
      }
      // The bolt while charging: dark under a light halo, so it reads over
      // both the fill and the empty part.
      Text {
        visible: root.charging
        anchors.centerIn: shell
        textFormat: Text.PlainText
        text: "\u{F140B}"
        color: "#1c1c1e"
        style: Text.Outline
        styleColor: "#ccffffff"
        font.family: "JetBrainsMono Nerd Font"
        font.pixelSize: 12
      }
    }
  }

  MouseArea {
    id: hit
    anchors.fill: parent
    hoverEnabled: true
    onEntered: if (root.bar) root.bar.showTooltip(root, root.tooltip)
    onExited: if (root.bar) root.bar.hideTooltip(root)
    onClicked: {
      if (root.bar) root.bar.hideTooltip(root)
      root.togglePanel()
    }
  }
}
