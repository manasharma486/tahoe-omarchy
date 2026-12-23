import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// macOS-style date and time for the menu bar. The calendar it opens is the
// stock clock's own Panel.qml, loaded from the Omarchy install and anchored
// here, so it stays the shell's calendar rather than a copy of it.
BarWidget {
  id: root
  moduleName: "madn.clock"
  readonly property color barInk: bar ? bar.barForeground : "white"
  readonly property color rollover: Qt.alpha(barInk, 0.18)
  readonly property bool compact: root.QsWindow.window && root.QsWindow.window.screen ? root.QsWindow.window.screen.width < 1200 : false
  implicitWidth: vertical ? barSize : label.implicitWidth + 16
  // Stacked on a vertical bar, it is as long as the two lines it draws.
  implicitHeight: vertical ? Math.max(barSize, Math.ceil(label.implicitHeight) + 10) : barSize

  readonly property string format: setting("format", "ddd d MMM  h:mm AP")
  readonly property bool showsSeconds: /s/.test(format.replace(/'[^']*'/g, ""))
  // Inter when it is installed, otherwise the menu bar's own face.
  readonly property string face: Qt.fontFamilies().indexOf("Inter") !== -1 ? "Inter" : "Adwaita Sans"
  property date now: new Date()
  // Day and month names follow the Omarchy language, live.
  readonly property string displayText: now.toLocaleString(Qt.locale(Commons.I18n.formatLocale), format)

  function tick() {
    now = new Date()
    var step = showsSeconds ? 1000 : 60000
    ticker.interval = step - (Date.now() % step) + 5
    ticker.restart()
  }
  function refresh() { tick(); if (panel && panel.refresh) panel.refresh() }
  function resync() { tick(); if (panel && panel.resync) panel.resync() }
  onShowsSecondsChanged: tick()
  Component.onCompleted: tick()
  Timer { id: ticker; onTriggered: root.tick() }

  // ---- Calendar: open/close/opened is the shape the bar asks of a widget
  //      that owns a panel, so `omarchy-shell shell toggle madn.clock` works.
  //
  // UPDATE-SAFETY: panelSource is the one Omarchy internal this widget needs.
  // When an update moves or reshapes that panel the date and time still
  // show; a click then asks the shell for the stock clock (which answers
  // only while omarchy.clock is on the bar) and otherwise says why nothing
  // opened. Fix the path here; see ~/.local/share/tahoe/UPDATE-SAFETY.md.
  property string panelSource: "file://" + (Quickshell.env("OMARCHY_PATH") || "/usr/share/omarchy") + "/shell/plugins/panels/clock/Panel.qml"
  readonly property var panel: panelLoader.status === Loader.Ready ? panelLoader.item : null
  function panelCan(method) { return !!panel && typeof panel[method] === "function" }
  readonly property bool opened: panel ? panel.opened === true : false
  readonly property bool popoutSwitchClosing: panel ? panel.popoutSwitchClosing === true : false
  readonly property real openPanelIndicatorWidth: label.implicitWidth
  function open() { if (panelCan("open")) panel.open(); else stockFallback() }
  function close() { if (panelCan("close")) panel.close() }
  function closeForPopoutSwitch() { if (panelCan("closeForPopoutSwitch")) panel.closeForPopoutSwitch() }
  function togglePanel() {
    if (!panelCan("toggle")) { stockFallback(); return }
    tick()
    panel.toggle()
  }
  function stockFallback() {
    console.warn("madn.clock: no usable calendar panel at " + panelSource + "; asking the shell for omarchy.clock")
    if (bar) bar.run("omarchy-shell shell summon omarchy.clock '{}' 2>/dev/null | grep -qx ok"
      + " || notify-send -a Tahoe 'Calendar unavailable' 'Omarchy moved its clock panel. See ~/.local/share/tahoe/UPDATE-SAFETY.md'")
  }

  function injectPanel() {
    var target = panel
    if (!target) return
    // Its settings (week start, and so on) are kept in this widget's entry.
    if ("moduleName" in target) target.moduleName = root.moduleName
    if ("bar" in target) target.bar = root.bar
    if ("settings" in target) target.settings = root.settings
    if ("anchorItem" in target) target.anchorItem = root
    if ("hostWidget" in target) target.hostWidget = root
  }
  onBarChanged: injectPanel()
  onSettingsChanged: injectPanel()

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  Loader {
    id: panelLoader
    visible: false
    source: root.panelSource
    onLoaded: { root.injectPanel(); Qt.callLater(root.injectPanel) }
    onStatusChanged: if (status === Loader.Error) console.warn("madn.clock: " + root.panelSource + " failed to load; the calendar is unavailable until the path is fixed")
  }

  Rectangle {
    anchors.fill: parent
    anchors.topMargin: root.vertical ? 0 : Math.max(0, (parent.height - 24) / 2)
    anchors.bottomMargin: anchors.topMargin
    radius: 5
    color: root.opened || hit.containsMouse ? root.rollover : "transparent"
  }

  Text {
    id: label
    anchors.centerIn: parent
    textFormat: Text.PlainText
    text: root.vertical ? Qt.formatTime(root.now, "HH\nmm") : root.compact ? Qt.formatTime(root.now, "HH:mm") : root.displayText
    horizontalAlignment: Text.AlignHCenter
    style: Text.Raised
    styleColor: root.barInk.hslLightness < 0.5 ? "#66ffffff" : "#66000000"
    color: root.barInk
    font.family: root.face
    // Two digits across whatever thickness the host gives the vertical bar.
    font.pixelSize: root.vertical ? Math.max(9, Math.min(14, Math.round(root.barSize * 0.5))) : 14
    font.weight: root.vertical ? Font.DemiBold : Font.Normal
    font.features: { "tnum": 1 }
  }

  MouseArea {
    id: hit
    anchors.fill: parent
    hoverEnabled: true
    acceptedButtons: Qt.LeftButton | Qt.MiddleButton
    onEntered: if (root.bar) root.bar.showTooltip(root, root.vertical || root.compact ? root.displayText : strings.t("tooltip"))
    onExited: if (root.bar) root.bar.hideTooltip(root)
    onClicked: function(mouse) {
      if (root.bar) root.bar.hideTooltip(root)
      if (mouse.button === Qt.MiddleButton) { if (root.bar) root.bar.run("omarchy-menu-timezone") }
      else root.togglePanel()
    }
  }
}
