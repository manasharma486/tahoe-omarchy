import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Bluetooth
import Quickshell.Networking
import Quickshell.Services.Mpris
import Quickshell.Services.Pipewire
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Two menu bar glyphs: search, and a macOS-style Control Center.
//
// The Control Center reads the same sources the stock panels do: Quickshell's
// Networking, Bluetooth, Pipewire and Mpris singletons, and Omarchy's own
// commands for the rest (do not disturb, night light, recording, brightness),
// which are only asked while the card is open.
BarWidget {
  id: root
  moduleName: "madn.controls"
  readonly property color barInk: bar ? bar.barForeground : "white"
  readonly property color rollover: Qt.alpha(barInk, 0.18)
  property bool tahoeReduced: false
  FileView {
    path: (Quickshell.env("TAHOE_CONFIG_DIR") || (Quickshell.env("HOME") + "/.config/tahoe")) + "/shell-config.json"
    printErrors: false
    watchChanges: true
    onFileChanged: reload()
    onLoaded: {
      try {
        var appearance = JSON.parse(text()).appearance
        root.tahoeReduced = !!(appearance && appearance.reduceMotion)
      } catch (error) { /* Keep the last value during a partial write. */ }
    }
  }
  readonly property bool reduced: Style.reduceMotion || tahoeReduced
  implicitWidth: vertical ? barSize : 52
  implicitHeight: vertical ? barSize * 2 : barSize

  // open/close/opened is the shape the bar asks of a widget that owns a
  // panel, so `omarchy-shell shell toggle madn.controls` opens the card too.
  property bool expanded: false
  readonly property bool opened: expanded
  function open() { expanded = true }
  function close() { expanded = false }

  readonly property color accent: "#2f7cf6"
  readonly property color tileFill: "#1fffffff"
  readonly property string iconFace: "JetBrainsMono Nerd Font"
  // Inter when it is installed, otherwise the menu bar's own face.
  readonly property string face: Qt.fontFamilies().indexOf("Inter") !== -1 ? "Inter" : "Adwaita Sans"

  Translations { id: strings; directory: Qt.resolvedUrl("../i18n") }

  function percentText(fraction) {
    return strings.t("percent").arg(Commons.I18n.formatNumber(Math.round(fraction * 100)))
  }

  // ---- UPDATE-SAFETY: the Omarchy commands this card runs, by role. They
  //      are looked for on PATH when the widget loads and each time the card
  //      opens. One that an update renamed or removed is listed in `missing`
  //      and its control falls back to a stock tool (nmcli, bluetoothctl,
  //      the shell's own IPC) or is dimmed and takes no clicks, so no tile is
  //      a dead button. Rename here; see ~/.local/share/tahoe/UPDATE-SAFETY.md.
  property var tool: ({
    shell: "omarchy-shell",
    router: "omarchy",
    menu: "omarchy-menu",
    wifi: "omarchy-network-wifi",
    wifiFallback: "nmcli",
    bluetoothFallback: "bluetoothctl",
    bluetooth: "omarchy-bluetooth",
    dnd: "omarchy-toggle-notification-silencing",
    night: "omarchy-toggle-nightlight",
    record: "omarchy-capture-screenrecording",
    brightness: "omarchy-brightness-display",
    sink: "omarchy-audio-output-sink"
  })
  // Everything counts as present until the probe says otherwise.
  property var missing: ({})
  function has(role) { return missing[tool[role]] !== true }
  readonly property bool dndAvailable: has("dnd") || has("shell")
  readonly property bool nightLightAvailable: has("night") && has("router")
  readonly property bool captureAvailable: recording ? has("record") : has("menu")
  function probeTools() { if (!toolProbe.running) toolProbe.running = true }
  Process {
    id: toolProbe
    // A login shell, so PATH is the one bar.run() gives these commands.
    command: ["bash", "-lc", 'for c in "$@"; do command -v "$c" >/dev/null 2>&1 || printf "%s\\n" "$c"; done', "probe"]
      .concat(Object.keys(root.tool).map(function(role) { return root.tool[role] }))
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var gone = ({})
        var names = String(text || "").split("\n")
        for (var i = 0; i < names.length; i++) if (/^[A-Za-z0-9._-]{1,64}$/.test(names[i])) gone[names[i]] = true
        var list = Object.keys(gone).sort().join(" ")
        if (list !== Object.keys(root.missing).sort().join(" ")) {
          if (list !== "") console.debug("madn.controls: optional tools missing: " + list)
          root.missing = gone
        }
      }
    }
  }

  // Close first, so the stock panel does not open underneath this card.
  function openPanel(id) {
    close()
    var fallback = { network: "nmtui", bluetooth: "bluetoothctl", audio: "alsamixer" }
    if (id !== "network" && id !== "bluetooth" && id !== "audio") return
    var command = fallback[id]
    root.bar.run("omarchy-shell shell summon omarchy." + id + " '{}' | grep -qx ok || "
      + "(command -v " + command + " >/dev/null && omarchy-launch-terminal " + command
      + ") || notify-send -a Tahoe 'Panel unavailable' 'Enable the Omarchy " + id + " widget in the bar.'")
  }

  // ---- Wi-Fi, as the network panel finds it.
  readonly property var networkDevices: Networking.devices ? Networking.devices.values : []
  function findDevice(type) {
    var fallback = null
    for (var i = 0; i < networkDevices.length; i++) {
      var device = networkDevices[i]
      if (!device || device.type !== type) continue
      if (device.connected) return device
      if (!fallback) fallback = device
    }
    return fallback
  }
  readonly property var wifiDevice: findDevice(DeviceType.Wifi)
  readonly property var wiredDevice: findDevice(DeviceType.Wired)
  readonly property bool wifiOn: Networking.wifiEnabled
  readonly property string wifiName: {
    var networks = wifiDevice && wifiDevice.networks ? wifiDevice.networks.values : []
    for (var i = 0; i < networks.length; i++)
      if (networks[i] && networks[i].connected) return String(networks[i].name || "")
    return ""
  }
  readonly property string wifiStatus: {
    if (!wifiDevice) return wiredDevice && wiredDevice.connected ? strings.t("ethernet") : strings.t("wifi.unavailable")
    if (!wifiOn) return strings.t("wifi.off")
    if (wifiName !== "") return wifiName
    if (wiredDevice && wiredDevice.connected) return strings.t("ethernet")
    return strings.t("wifi.on")
  }
  function toggleWifi() {
    if (!wifiDevice || (!has("wifi") && !has("wifiFallback"))) return
    if (has("wifi")) Quickshell.execDetached([tool.wifi, wifiOn ? "off" : "on"])
    else Quickshell.execDetached(["nmcli", "radio", "wifi", wifiOn ? "off" : "on"])
  }

  // ---- Bluetooth. Power goes through omarchy-bluetooth, as in the stock
  //      panel, so the choice outlives a reboot.
  readonly property var adapter: Bluetooth.defaultAdapter
  readonly property bool bluetoothOn: !!adapter && adapter.enabled
  readonly property var connectedDevices: {
    var all = Bluetooth.devices ? Bluetooth.devices.values : []
    var found = []
    for (var i = 0; i < all.length; i++) if (all[i] && all[i].connected) found.push(all[i])
    return found
  }
  readonly property string bluetoothStatus: {
    if (!adapter) return strings.t("bluetooth.unavailable")
    if (powerJob.running) return strings.t("bluetooth.changing")
    if (!bluetoothOn) return strings.t("bluetooth.off")
    var count = connectedDevices.length
    if (count === 1) return String(connectedDevices[0].name || connectedDevices[0].deviceName || strings.tn("bluetooth.devices", 1).arg(Commons.I18n.formatNumber(1)))
    if (count > 1) return strings.tn("bluetooth.devices", count).arg(Commons.I18n.formatNumber(count))
    return strings.t("bluetooth.on")
  }
  Process {
    id: powerJob
    onExited: function(exitCode) {
      if (exitCode !== 0) Quickshell.execDetached(["notify-send", strings.t("controlCenter"), strings.t("bluetooth.failed")])
    }
  }
  function toggleBluetooth() {
    if (!adapter || powerJob.running || (!has("bluetooth") && !has("bluetoothFallback"))) return
    var state = bluetoothOn ? "off" : "on"
    powerJob.command = has("bluetooth") ? [tool.bluetooth, state] : ["bluetoothctl", "power", state]
    powerJob.running = true
  }

  // ---- Do not disturb, night light, recording and brightness: asked of
  //      Omarchy's commands when the card opens and every two seconds while
  //      it stays open, so changes made elsewhere show up here.
  property bool dnd: false
  property bool nightLight: false
  property bool recording: false
  // -1 until a display that can be dimmed answers; the slider hides until then.
  property real brightness: -1
  property real brightnessWanted: -1
  // Empty for the focused display, else the built-in panel's name.
  property string brightnessMonitor: ""

  function refreshStatus() {
    if (!statusProc.running) statusProc.running = true
  }
  function applyStatus(text) {
    var lines = String(text || "").split("\n")
    for (var i = 0; i < lines.length; i++) {
      var at = lines[i].indexOf("=")
      if (at < 0) continue
      var key = lines[i].substring(0, at)
      var value = lines[i].substring(at + 1).trim()
      if (key === "dnd") dnd = value === "on"
      else if (key === "night") nightLight = /"enabled"\s*:\s*true/.test(value)
      else if (key === "rec") recording = value === "1"
      else if (key === "brimon") brightnessMonitor = /^[A-Za-z0-9-]{1,32}$/.test(value) ? value : ""
      else if (key === "bri" && !brightnessSlider.dragging && !brightnessProc.running && brightnessWanted < 0) {
        var level = /^[0-9]{1,3}$/.test(value) ? Math.min(100, parseInt(value, 10)) : -1
        brightness = level < 0 ? -1 : level / 100
      }
    }
  }
  function toggleDnd() {
    if (!dndAvailable) return
    dnd = !dnd
    // Without the command, what the command itself asks of the shell.
    root.bar.run(has("dnd") ? tool.dnd : tool.shell + " notifications toggleDnd")
    settle.restart()
  }
  function toggleNightLight() {
    if (!nightLightAvailable) return
    nightLight = !nightLight
    root.bar.run(tool.router + " toggle nightlight")
    settle.restart()
  }
  function capture() {
    if (!captureAvailable) return
    close()
    root.bar.run(recording ? tool.record + " --stop-recording" : tool.menu + " toggle trigger.capture")
  }
  // One brightness command at a time; a drag keeps only its latest position.
  function setBrightness(fraction) {
    var level = Math.max(1, Math.min(100, Math.round(fraction * 100)))
    brightness = level / 100
    brightnessWanted = level
    if (!brightnessProc.running) runBrightness()
  }
  function runBrightness() {
    var level = Math.round(brightnessWanted)
    brightnessWanted = -1
    brightnessProc.command = brightnessMonitor !== ""
      ? [tool.brightness, "--no-osd", "--monitor", brightnessMonitor, level + "%"]
      : [tool.brightness, "--no-osd", level + "%"]
    brightnessProc.running = true
  }

  Process {
    id: statusProc
    // A command that is gone answers nothing: off, not recording, no slider.
    command: ["sh", "-c", "echo \"dnd=$(" + root.tool.shell + " notifications isDnd 2>/dev/null)\"; "
      + "echo \"night=$(" + root.tool.night + " --status 2>/dev/null)\"; "
      + root.tool.record + " --status >/dev/null 2>&1 && echo rec=1 || echo rec=0; "
      // The focused display, or the built-in panel when that one cannot be dimmed.
      + "bri=$(" + root.tool.brightness + " 2>/dev/null); mon=; "
      + "if [ -z \"$bri\" ]; then mon=$(hyprctl monitors -j 2>/dev/null | jq -r '[.[] | select(.name | test(\"^(eDP|LVDS|DSI)-\"))][0].name // empty' 2>/dev/null); "
      + "[ -n \"$mon\" ] && bri=$(" + root.tool.brightness + " --monitor \"$mon\" 2>/dev/null); fi; "
      + "echo \"brimon=$mon\"; echo \"bri=$bri\""]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.applyStatus(text) }
  }
  Process {
    id: brightnessProc
    onExited: if (root.brightnessWanted >= 0) root.runBrightness()
  }
  Timer { interval: 2000; running: root.expanded; repeat: true; triggeredOnStart: true; onTriggered: root.refreshStatus() }
  // The toggles answer a moment after their command starts.
  Timer { id: settle; interval: 700; onTriggered: root.refreshStatus() }

  // ---- Sound: the output's volume lives on the physical sink, which a DSP
  //      sink (a speaker tuning, EasyEffects) fronts; omarchy-audio-output-sink
  //      names it, as it does for the volume keys and the audio panel.
  readonly property var sink: Pipewire.defaultAudioSink
  readonly property var audioNodes: Pipewire.nodes ? Pipewire.nodes.values : []
  property string volumeSinkName: ""
  // Assigned rather than bound: tracking a node changes what Pipewire reports
  // about it, which a binding that also feeds the tracker would chase.
  property var volumeSink: null
  function pickVolumeSink() {
    var picked = sink
    if (sink && volumeSinkName !== "" && volumeSinkName !== String(sink.name)) {
      for (var i = 0; i < audioNodes.length; i++) {
        var node = audioNodes[i]
        if (node && node.isSink && !node.isStream && String(node.name) === volumeSinkName) { picked = node; break }
      }
    }
    if (volumeSink !== picked) volumeSink = picked
  }
  onVolumeSinkNameChanged: Qt.callLater(pickVolumeSink)
  onAudioNodesChanged: Qt.callLater(pickVolumeSink)
  readonly property bool soundAvailable: !!(volumeSink && volumeSink.audio)
  readonly property real volume: soundAvailable ? Math.max(0, Math.min(1, volumeSink.audio.volume)) : 0
  readonly property bool muted: soundAvailable ? volumeSink.audio.muted : false
  readonly property string volumeGlyph: muted || volume <= 0 ? "\u{F0581}" : volume < 0.34 ? "\u{F057F}" : volume < 0.67 ? "\u{F0580}" : "\u{F057E}"

  function resolveVolumeSink() {
    var name = sink ? String(sink.name) : ""
    if (name === "" || name.indexOf("alsa_output.") === 0 || name.indexOf("bluez_output.") === 0) {
      volumeSinkName = name
      return
    }
    if (!sinkProc.running) sinkProc.running = true
  }
  onSinkChanged: { resolveVolumeSink(); Qt.callLater(pickVolumeSink) }
  onExpandedChanged: if (expanded) { resolveVolumeSink(); probeTools() }
  Component.onCompleted: { resolveVolumeSink(); pickVolumeSink(); probeTools() }

  function setVolume(fraction) {
    if (!soundAvailable) return
    if (volumeSink.audio.muted && fraction > 0) volumeSink.audio.muted = false
    volumeSink.audio.volume = Math.max(0, Math.min(1, fraction))
  }
  function toggleMute() {
    if (soundAvailable) volumeSink.audio.muted = !volumeSink.audio.muted
  }

  // A node's volume is only readable and writable while it is tracked.
  PwObjectTracker { objects: root.volumeSink ? [root.volumeSink] : [] }
  Process {
    id: sinkProc
    // Gone, it answers nothing and the volume follows the default sink.
    command: [root.tool.sink]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.volumeSinkName = String(text || "").trim().split("\n")[0].substring(0, 512)
    }
  }

  // ---- Now playing: the player that is playing, else the first one.
  readonly property var players: Mpris.players ? Mpris.players.values : []
  readonly property var player: {
    for (var i = 0; i < players.length; i++)
      if (players[i] && players[i].playbackState === MprisPlaybackState.Playing) return players[i]
    return players.length > 0 ? players[0] : null
  }
  readonly property bool playing: !!player && player.playbackState === MprisPlaybackState.Playing
  // A player with nothing loaded (a browser with no media) is left out.
  readonly property bool hasMedia: !!player && (playing || String(player.trackTitle || "") !== "")
  // Cover art is shown only from a local file, never fetched from the network.
  readonly property string artSource: {
    var url = player ? String(player.trackArtUrl || "") : ""
    return url.indexOf("file:///") === 0 ? url : ""
  }

  // `omarchy-shell madn.controls status` reports what the card shows.
  ShellIpc {
    target: "madn.controls"

    function open(): void { root.open() }
    function close(): void { root.close() }
    function toggle(): void { root.expanded = !root.expanded }
    // The same paths the sliders and tiles take, in percent.
    function setVolume(percent: string): void { root.setVolume(Math.max(0, Math.min(100, Number(percent) || 0)) / 100) }
    function setBrightness(percent: string): void { if (root.brightness >= 0) root.setBrightness((Number(percent) || 0) / 100) }
    function toggleMute(): void { root.toggleMute() }
    function toggleFocus(): void { root.toggleDnd() }
    function toggleNightLight(): void { root.toggleNightLight() }
    function status(): string {
      return JSON.stringify({
        open: root.expanded,
        wifi: { available: !!root.wifiDevice, on: root.wifiOn, status: root.wifiStatus },
        bluetooth: { available: !!root.adapter, on: root.bluetoothOn, connected: root.connectedDevices.length },
        focus: root.dnd,
        nightLight: root.nightLight,
        recording: root.recording,
        brightness: root.brightness < 0 ? null : Math.round(root.brightness * 100),
        volume: root.soundAvailable ? Math.round(root.volume * 100) : null,
        muted: root.muted,
        media: root.hasMedia ? { playing: root.playing } : null,
        // Omarchy commands the card looked for and did not find.
        missing: Object.keys(root.missing).sort()
      })
    }
  }

  // ---- Pieces.
  component Label: Text {
    textFormat: Text.PlainText
    color: "white"
    font.family: root.face
    font.pixelSize: 13
    elide: Text.ElideRight
    maximumLineCount: 1
  }

  component Glyph: Text {
    textFormat: Text.PlainText
    color: "white"
    font.family: root.iconFace
    font.pixelSize: 16
    horizontalAlignment: Text.AlignHCenter
    verticalAlignment: Text.AlignVCenter
  }

  component Tile: Rectangle {
    radius: 16
    color: root.tileFill
  }

  // A round toggle: accent while on, a translucent disc while off.
  component RoundToggle: Rectangle {
    id: toggle
    property bool on: false
    property string glyph: ""
    property color onColor: root.accent
    property bool available: true
    signal toggled()
    width: 34; height: 34; radius: 17
    opacity: available ? 1 : 0.4
    color: on ? onColor : (toggleHit.containsMouse ? "#40ffffff" : "#26ffffff")
    scale: !root.reduced && toggleHit.pressed ? 0.94 : 1
    Behavior on color { ColorAnimation { duration: root.reduced ? 0 : Style.duration(140) } }
    Behavior on scale { NumberAnimation { duration: root.reduced ? 0 : Style.duration(120); easing.type: Easing.OutCubic } }
    Glyph { anchors.centerIn: parent; text: toggle.glyph }
    MouseArea {
      id: toggleHit
      anchors.fill: parent
      enabled: toggle.available
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: toggle.toggled()
    }
  }

  // A toggle with a title and a status line; the text opens the stock panel.
  component ConnectionRow: Item {
    id: row
    property alias on: disc.on
    property alias glyph: disc.glyph
    property alias available: disc.available
    property bool panelAvailable: true
    property string title: ""
    property string status: ""
    signal toggled()
    signal opened()
    height: 34
    RoundToggle { id: disc; onToggled: row.toggled() }
    Rectangle {
      anchors.left: disc.right; anchors.leftMargin: 4
      opacity: row.panelAvailable ? 1 : 0.5
      anchors.right: parent.right
      anchors.top: parent.top; anchors.bottom: parent.bottom
      anchors.topMargin: -3; anchors.bottomMargin: -3
      radius: 8
      color: textHit.containsMouse ? "#1affffff" : "transparent"
      Column {
        anchors.verticalCenter: parent.verticalCenter
        anchors.left: parent.left; anchors.leftMargin: 6
        anchors.right: chevron.left; anchors.rightMargin: 2
        Label { width: parent.width; text: row.title; font.weight: Font.DemiBold }
        Label { width: parent.width; text: row.status; font.pixelSize: 12; color: "#d9ffffff" }
      }
      Glyph {
        id: chevron
        visible: row.panelAvailable
        anchors.right: parent.right; anchors.rightMargin: 2
        anchors.verticalCenter: parent.verticalCenter
        text: Commons.I18n.rightToLeft ? "\u{F0141}" : "\u{F0142}"
        font.pixelSize: 14
        color: "#80ffffff"
      }
      MouseArea { id: textHit; enabled: row.panelAvailable; cursorShape: Qt.PointingHandCursor; anchors.fill: parent; hoverEnabled: true; onClicked: row.opened() }
    }
  }

  // A small square tile that is itself the toggle.
  component SquareToggle: Tile {
    id: square
    property bool on: false
    property string glyph: ""
    property string title: ""
    property color onColor: root.accent
    property bool available: true
    signal toggled()
    opacity: available ? 1 : 0.4
    color: on ? onColor : (squareHit.containsMouse ? "#33ffffff" : root.tileFill)
    scale: !root.reduced && squareHit.pressed ? 0.97 : 1
    Behavior on color { ColorAnimation { duration: root.reduced ? 0 : Style.duration(140) } }
    Behavior on scale { NumberAnimation { duration: root.reduced ? 0 : Style.duration(120); easing.type: Easing.OutCubic } }
    Column {
      anchors.centerIn: parent
      width: parent.width - 8
      spacing: 3
      Glyph { anchors.horizontalCenter: parent.horizontalCenter; text: square.glyph; font.pixelSize: 18 }
      Label { width: parent.width; horizontalAlignment: Text.AlignHCenter; text: square.title; font.pixelSize: 11 }
    }
    MouseArea { id: squareHit; anchors.fill: parent; enabled: square.available; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: square.toggled() }
  }

  // The macOS pill slider: a white fill that ends in the knob.
  component PillSlider: Item {
    id: slider
    property real value: 0
    property real minimum: 0
    property bool dimmed: false
    readonly property bool dragging: dragArea.pressed
    property real held: 0
    readonly property real shown: Math.max(0, Math.min(1, dragging ? held : value))
    readonly property bool mirrored: Commons.I18n.rightToLeft
    signal moved(real value)
    height: 22

    function fractionAt(x) {
      var fraction = Math.max(0, Math.min(1, (x - height / 2) / Math.max(1, width - height)))
      return Math.max(minimum, mirrored ? 1 - fraction : fraction)
    }
    Rectangle { anchors.fill: parent; radius: height / 2; color: "#2effffff" }
    Rectangle {
      x: slider.mirrored ? parent.width - width : 0
      width: slider.height + slider.shown * (slider.width - slider.height)
      height: parent.height
      radius: height / 2
      color: "white"
      opacity: slider.dimmed ? 0.45 : 1
      Behavior on opacity { NumberAnimation { duration: root.reduced ? 0 : Style.duration(140) } }
    }
    Rectangle {
      x: (slider.mirrored ? 1 - slider.shown : slider.shown) * (slider.width - slider.height)
      width: slider.height; height: slider.height; radius: height / 2
      color: "white"
      border.width: 1
      border.color: "#33000000"
    }
    MouseArea {
      id: dragArea
      anchors.fill: parent
      preventStealing: true
      onPressed: function(mouse) { slider.held = slider.fractionAt(mouse.x); slider.moved(slider.held) }
      onPositionChanged: function(mouse) { if (pressed) { slider.held = slider.fractionAt(mouse.x); slider.moved(slider.held) } }
      onWheel: function(wheel) {
        if (wheel.angleDelta.y === 0) return
        slider.moved(Math.max(slider.minimum, Math.min(1, slider.value + (wheel.angleDelta.y > 0 ? 0.05 : -0.05))))
      }
    }
  }

  component MediaButton: Rectangle {
    id: media
    property string glyph: ""
    property bool available: true
    signal triggered()
    width: 30; height: 30; radius: 15
    opacity: available ? 1 : 0.35
    color: mediaHit.containsMouse && available ? "#33ffffff" : "transparent"
    scale: !root.reduced && mediaHit.pressed ? 0.94 : 1
    Behavior on scale { NumberAnimation { duration: root.reduced ? 0 : Style.duration(120); easing.type: Easing.OutCubic } }
    Glyph { anchors.centerIn: parent; text: media.glyph; font.pixelSize: 18 }
    MouseArea { id: mediaHit; anchors.fill: parent; enabled: media.available; hoverEnabled: true; onClicked: media.triggered() }
  }

  // ---- The two bar glyphs.
  Grid {
    columns: root.vertical ? 1 : 2
    anchors.centerIn: parent
    Repeater {
      model: [
        { glyph: "\u{F002}", size: 13, tip: "search" },
        { glyph: "\u{F0521}", size: 17, tip: "controlCenter" }
      ]
      delegate: Item {
        id: barGlyph
        required property var modelData
        required property int index
        width: root.vertical ? root.barSize : 26
        height: root.barSize
        Rectangle {
          anchors.centerIn: parent
          width: Math.min(26, parent.width); height: Math.min(24, parent.height); radius: 5
          color: glyphHit.containsMouse || (barGlyph.index === 1 && root.expanded) ? root.rollover : "transparent"
        }
        Glyph { anchors.fill: parent; color: root.barInk; text: barGlyph.modelData.glyph; font.pixelSize: barGlyph.modelData.size }
        MouseArea {
          id: glyphHit
          anchors.fill: parent
          hoverEnabled: true
          onEntered: if (root.bar && !root.expanded) root.bar.showTooltip(barGlyph, strings.t(barGlyph.modelData.tip))
          onExited: if (root.bar) root.bar.hideTooltip(barGlyph)
          onClicked: {
            if (root.bar) root.bar.hideTooltip(barGlyph)
            if (barGlyph.index === 0) { root.close(); root.bar.run("desktop-search") }
            else root.expanded = !root.expanded
          }
        }
      }
    }
  }

  // ---- Control Center.
  PopupCard {
    id: popup
    anchorItem: root
    owner: root
    bar: root.bar
    open: root.expanded
    padding: 12
    contentWidth: popup.fittedContentWidth(344)
    contentHeight: popup.fittedContentHeight(body.implicitHeight)

    Flickable {
      anchors.fill: parent
      contentHeight: body.implicitHeight
      boundsBehavior: Flickable.StopAtBounds
      clip: true
      interactive: contentHeight > height
      Column {
        id: body
        width: parent.width
        spacing: 10

        Row {
          id: top
          width: parent.width
          spacing: 10
          readonly property real half: (width - spacing) / 2

          Tile {
            width: top.half
            height: 134
            Column {
              anchors.fill: parent
              anchors.margins: 12
              spacing: (height - 2 * 34) / 3
              topPadding: spacing
              ConnectionRow {
                width: parent.width
                glyph: root.wifiOn && root.wifiDevice ? "\u{F05A9}" : "\u{F05AA}"
                on: root.wifiOn && !!root.wifiDevice
                available: !!root.wifiDevice && (root.has("wifi") || root.has("wifiFallback"))
                panelAvailable: !!root.wifiDevice || !!root.wiredDevice
                title: strings.t("wifi")
                status: root.wifiStatus
                onToggled: root.toggleWifi()
                onOpened: root.openPanel("network")
              }
              ConnectionRow {
                width: parent.width
                glyph: root.bluetoothOn ? "\u{F00AF}" : "\u{F00B2}"
                on: root.bluetoothOn
                available: !!root.adapter && !powerJob.running && (root.has("bluetooth") || root.has("bluetoothFallback"))
                panelAvailable: !!root.adapter
                title: strings.t("bluetooth")
                status: root.bluetoothStatus
                onToggled: root.toggleBluetooth()
                onOpened: root.openPanel("bluetooth")
              }
            }
          }

          Column {
            width: top.half
            spacing: 10

            Tile {
              width: parent.width
              height: 62
              opacity: root.dndAvailable ? 1 : 0.4
              color: focusHit.containsMouse ? "#2bffffff" : root.tileFill
              RoundToggle {
                id: focusDisc
                x: 12
                anchors.verticalCenter: parent.verticalCenter
                glyph: "\u{F0F65}"
                on: root.dnd
                onColor: "#5e5ce6"
              }
              Column {
                anchors.left: focusDisc.right; anchors.leftMargin: 10
                anchors.right: parent.right; anchors.rightMargin: 10
                anchors.verticalCenter: parent.verticalCenter
                Label { width: parent.width; text: strings.t("focus"); font.weight: Font.DemiBold }
                Label { width: parent.width; text: strings.t(root.dnd ? "focus.on" : "focus.off"); font.pixelSize: 12; color: "#d9ffffff" }
              }
              MouseArea { id: focusHit; anchors.fill: parent; enabled: root.dndAvailable; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.toggleDnd() }
            }

            Row {
              width: parent.width
              spacing: 10
              SquareToggle {
                width: (parent.width - parent.spacing) / 2
                height: 62
                glyph: "\u{F050E}"
                title: strings.t("nightLight")
                on: root.nightLight
                onColor: "#ff9f0a"
                available: root.nightLightAvailable
                onToggled: root.toggleNightLight()
              }
              SquareToggle {
                width: (parent.width - parent.spacing) / 2
                height: 62
                glyph: root.recording ? "\u{F04DB}" : "\u{F0EC2}"
                title: strings.t(root.recording ? "capture.stop" : "capture")
                on: root.recording
                onColor: "#ff453a"
                available: root.captureAvailable
                onToggled: root.capture()
              }
            }
          }
        }

        // Only where a display that can be dimmed answered.
        Tile {
          visible: root.brightness >= 0
          width: parent.width
          height: 66
          Label { x: 14; y: 10; text: strings.t("display"); font.weight: Font.DemiBold }
          Label {
            anchors.right: parent.right; anchors.rightMargin: 14
            y: 10
            text: root.percentText(Math.max(0, brightnessSlider.dragging ? brightnessSlider.held : root.brightness))
            font.pixelSize: 12; color: "#d9ffffff"
          }
          Glyph { id: sun; x: 12; anchors.verticalCenter: brightnessSlider.verticalCenter; width: 22; text: "\u{F00E0}" }
          PillSlider {
            id: brightnessSlider
            anchors.left: sun.right; anchors.leftMargin: 8
            anchors.right: parent.right; anchors.rightMargin: 14
            y: 34
            minimum: 0.01
            value: Math.max(0, root.brightness)
            onMoved: function(value) { root.setBrightness(value) }
          }
        }

        Tile {
          visible: root.soundAvailable
          width: parent.width
          height: 66
          Label { x: 14; y: 10; text: strings.t("sound"); font.weight: Font.DemiBold }
          Rectangle {
            id: soundMore
            anchors.right: parent.right; anchors.rightMargin: 8
            y: 6
            width: soundMoreRow.width + 12; height: 24; radius: 8
            color: soundMoreHit.containsMouse ? "#1affffff" : "transparent"
            Row {
              id: soundMoreRow
              anchors.centerIn: parent
              spacing: 2
              Label {
                anchors.verticalCenter: parent.verticalCenter
                text: root.muted ? strings.t("sound.muted") : root.percentText(volumeSlider.dragging ? volumeSlider.held : root.volume)
                font.pixelSize: 12; color: "#d9ffffff"
              }
              Glyph { anchors.verticalCenter: parent.verticalCenter; text: Commons.I18n.rightToLeft ? "\u{F0141}" : "\u{F0142}"; font.pixelSize: 14; color: "#80ffffff" }
            }
            MouseArea { id: soundMoreHit; anchors.fill: parent; hoverEnabled: true; onClicked: root.openPanel("audio") }
          }
          Rectangle {
            id: speaker
            x: 10
            anchors.verticalCenter: volumeSlider.verticalCenter
            width: 26; height: 26; radius: 13
            color: root.muted ? root.accent : (speakerHit.containsMouse ? "#33ffffff" : "transparent")
            Glyph { anchors.centerIn: parent; text: root.volumeGlyph }
            MouseArea { id: speakerHit; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.toggleMute() }
          }
          PillSlider {
            id: volumeSlider
            anchors.left: speaker.right; anchors.leftMargin: 6
            anchors.right: parent.right; anchors.rightMargin: 14
            y: 34
            value: root.volume
            dimmed: root.muted
            onMoved: function(value) { root.setVolume(value) }
          }
        }

        Tile {
          visible: root.hasMedia
          width: parent.width
          height: 62
          Rectangle {
            id: art
            x: 10
            anchors.verticalCenter: parent.verticalCenter
            width: 42; height: 42; radius: 9
            color: "#26ffffff"
            clip: true
            Glyph { anchors.centerIn: parent; visible: cover.status !== Image.Ready; text: "\u{F075A}"; font.pixelSize: 20; color: "#d9ffffff" }
            Image {
              id: cover
              anchors.fill: parent
              source: root.artSource
              sourceSize.width: 84; sourceSize.height: 84
              fillMode: Image.PreserveAspectCrop
              asynchronous: true
              visible: status === Image.Ready
            }
          }
          Column {
            anchors.left: art.right; anchors.leftMargin: 10
            anchors.right: transport.left; anchors.rightMargin: 6
            anchors.verticalCenter: parent.verticalCenter
            Label {
              width: parent.width
              text: root.player ? String(root.player.trackTitle || strings.t("media.unknown")).substring(0, 200) : ""
              font.weight: Font.DemiBold
            }
            Label {
              width: parent.width
              text: root.player ? String(root.player.trackArtist || root.player.identity || "").substring(0, 200) : ""
              font.pixelSize: 12; color: "#d9ffffff"
            }
          }
          Row {
            id: transport
            anchors.right: parent.right; anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            layoutDirection: Qt.LeftToRight
            MediaButton { glyph: "\u{F04AE}"; available: !!root.player && root.player.canGoPrevious; onTriggered: root.player.previous() }
            MediaButton { glyph: root.playing ? "\u{F03E4}" : "\u{F040A}"; available: !!root.player && root.player.canTogglePlaying; onTriggered: root.player.togglePlaying() }
            MediaButton { glyph: "\u{F04AD}"; available: !!root.player && root.player.canGoNext; onTriggered: root.player.next() }
          }
        }
      }
    }
  }
}
