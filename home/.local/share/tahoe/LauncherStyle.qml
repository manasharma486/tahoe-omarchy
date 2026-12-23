import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io

// The shared look of the two Tahoe launchers, Spotlight (Search.qml) and the
// command menu (CommandMenu.qml). Each is its own `qs -p` application, so this
// is an ordinary type they both instantiate, not a singleton:
//
//   LauncherStyle { id: style; viewWidth: win.width; viewHeight: win.height }
//
// It only ever reads: the Omarchy theme (light or dark, accent, background)
// and the appearance section of tahoe-shell's settings (reduce motion, glass
// or solid dark, accent override, panel opacity). The same locations and
// overrides as the shell's Theme.qml and ShellConfig.qml.
Scope {
  id: style

  // ---- Inputs: the size of the window the launcher is drawn in.
  property real viewWidth: 1280
  property real viewHeight: 800

  // ---- Locations
  readonly property string home: Quickshell.env("HOME") || ""
  // The explicit override first, then the XDG root, then the default under HOME.
  readonly property string configDir: Quickshell.env("TAHOE_CONFIG_DIR")
      || (Quickshell.env("XDG_CONFIG_HOME") || home + "/.config") + "/tahoe"
  readonly property string omarchyState: Quickshell.env("TAHOE_OMARCHY_STATE")
      || (Quickshell.env("XDG_STATE_HOME") || home + "/.local/state") + "/omarchy"

  FileView {
    id: colorsFile
    path: style.omarchyState + "/current/theme/colors.toml"
    printErrors: false
    blockLoading: true
  }
  // Omarchy swaps the theme directory on a switch and then rewrites this token,
  // so the token is what is watched (the command menu stays running).
  property string generation: ""
  property bool generationSeen: false
  FileView {
    id: generationFile
    path: style.omarchyState + "/current/theme.generation"
    printErrors: false
    watchChanges: true
    onFileChanged: reload()
    onLoaded: {
      var g = text().trim()
      if (g !== style.generation) {
        style.generation = g
        if (style.generationSeen) colorsFile.reload()
      }
      style.generationSeen = true
    }
    onLoadFailed: style.generationSeen = true
  }
  FileView {
    id: configFile
    path: style.configDir + "/shell-config.json"
    printErrors: false
    blockLoading: true
    watchChanges: true
    onFileChanged: reload()
  }

  // Flat key -> string map of colors.toml; empty when it is missing.
  readonly property var omarchy: {
    var out = {}
    try {
      var lines = String(colorsFile.text() || "").split("\n")
      for (var i = 0; i < lines.length; i++) {
        var m = /^\s*([A-Za-z0-9_-]+)\s*=\s*(.*?)\s*$/.exec(lines[i])
        if (!m) continue
        var q = /^"([^"]*)"|^'([^']*)'/.exec(m[2])
        out[m[1]] = q ? (q[1] !== undefined ? q[1] : q[2]) : m[2].replace(/\s+#.*$/, "")
      }
    } catch (e) {}
    return out
  }
  // The appearance section of shell-config.json; empty when missing or half written.
  readonly property var appearance: {
    try {
      var a = JSON.parse(configFile.text()).appearance
      return a && typeof a === "object" ? a : ({})
    } catch (e) { return ({}) }
  }

  // ---- Motion: off when tahoe-shell's Reduce Motion is on or Omarchy has
  // Hyprland's animations switched off. refresh() asks again (on each open).
  property bool animationsOff: false
  Process {
    id: motionCheck
    command: ["omarchy-hyprland-animations-off"]
    onExited: code => style.animationsOff = code === 0
  }
  function refresh() { if (!motionCheck.running) motionCheck.running = true }
  Component.onCompleted: refresh()
  readonly property bool reduceMotion: appearance.reduceMotion === true || animationsOff
  function dur(ms) { return reduceMotion ? 0 : ms }

  // ---- Colour
  function hex(value, fallback) {
    return typeof value === "string" && /^#([0-9a-fA-F]{3}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})$/.test(value) ? value : fallback
  }
  function luma(c) { return 0.299 * c.r + 0.587 * c.g + 0.114 * c.b }
  function alpha(c, a) { return Qt.rgba(c.r, c.g, c.b, a) }
  function mix(a, b, t) { return Qt.rgba(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t, 1) }

  readonly property bool light: omarchy.mode === "light"
  // A dark theme is translucent glass unless the shell is set to solid dark.
  readonly property bool glass: !light && appearance.darkStyle !== "dark"

  readonly property color ink: light ? "#000000" : "#ffffff"
  readonly property color fallbackBase: light ? "#f4f4f6" : "#1e1f27"
  readonly property color themeBase: hex(omarchy.background, fallbackBase)
  // The theme's own background, but only when it agrees with the mode it
  // declares, so the ink below always contrasts with the panel.
  readonly property color base: (luma(themeBase) > 0.5) === light ? themeBase : fallbackBase
  readonly property real panelOpacity: {
    var v = Number(appearance.panelOpacity)
    var wanted = isFinite(v) && v > 0 ? Math.max(0.6, Math.min(1, v)) : 0.85
    return light ? Math.max(0.92, wanted) : glass ? wanted : 0.97
  }
  readonly property color panelTop: alpha(mix(base, ink, light ? 0.0 : 0.10), panelOpacity)
  readonly property color panelBottom: alpha(mix(base, ink, light ? 0.03 : 0.03), Math.min(1, panelOpacity + 0.04))
  readonly property color panelRim: alpha(ink, light ? 0.14 : 0.30)
  readonly property color separator: alpha(ink, light ? 0.10 : 0.14)
  readonly property color shadow: Qt.rgba(0, 0, 0, light ? 0.22 : 0.45)
  // Behind a launcher panel, and behind the window spread.
  readonly property color scrim: Qt.rgba(0, 0, 0, light ? 0.08 : 0.18)
  readonly property color spreadScrim: alpha(base, light ? 0.76 : 0.62)

  readonly property color textPrimary: alpha(ink, light ? 0.88 : 0.96)
  readonly property color textSecondary: alpha(ink, light ? 0.62 : 0.68)
  readonly property color textTertiary: alpha(ink, light ? 0.44 : 0.48)
  readonly property color fillHover: alpha(ink, 0.08)
  readonly property color fillControl: alpha(ink, light ? 0.07 : 0.10)
  readonly property color controlRim: alpha(ink, 0.13)
  readonly property color scrollbar: alpha(ink, 0.40)
  // Window thumbnails in the spread.
  readonly property color tile: mix(base, ink, 0.12)
  readonly property color tileRim: alpha(ink, 0.25)
  readonly property color badge: alpha(base, 0.82)

  // The user's override, else the Omarchy theme's accent, else macOS blue.
  readonly property color accent: hex(appearance.accentOverride, hex(omarchy.accent, light ? "#0088ff" : "#1c7aff"))
  // Text on a selected row: black or white, whichever the accent carries.
  function linear(v) { return v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4) }
  readonly property real accentLuminance: 0.2126 * linear(accent.r) + 0.7152 * linear(accent.g) + 0.0722 * linear(accent.b)
  readonly property color selectedInk: accentLuminance > 0.179 ? "#000000" : "#ffffff"
  readonly property color selectedSecondary: alpha(selectedInk, 0.82)
  readonly property color danger: "#d9453c"
  readonly property color dangerInk: "#ffffff"

  // ---- Type: Inter where it is installed, else the desktop's own sans.
  readonly property var families: Qt.fontFamilies()
  function firstFont(names, fallback) {
    for (var i = 0; i < names.length; i++) if (families.indexOf(names[i]) >= 0) return names[i]
    return fallback
  }
  readonly property string fontFamily: firstFont(["Inter", "Inter Variable", "Adwaita Sans", "Noto Sans"], "sans-serif")
  readonly property string fontDisplay: firstFont(["Inter Display"], fontFamily)
  readonly property string fontSymbols: firstFont(["JetBrainsMono Nerd Font", "Symbols Nerd Font", "Symbols Nerd Font Mono"], "monospace")
  readonly property int fontQuery: compact ? 19 : 23
  readonly property int fontRow: 15
  readonly property int fontNote: 13
  readonly property int fontHint: 12

  // ---- Metrics, from the window alone: no screen size is assumed.
  readonly property bool compact: viewWidth < 520 || viewHeight < 520
  readonly property int margin: compact ? 10 : 20
  readonly property int panelWidth: Math.max(160, Math.min(650, viewWidth - 2 * margin))
  readonly property int headerHeight: compact ? 50 : 62
  readonly property int footerHeight: compact ? 34 : 42
  readonly property int rowHeight: compact ? 38 : 44
  readonly property int radius: compact ? 16 : 24
  readonly property int rowRadius: 10
  // How many rows fit under `chrome` pixels of header, footer and padding.
  function rowsThatFit(chrome, most) {
    return Math.max(1, Math.min(most, Math.floor((viewHeight - 2 * margin - chrome) / rowHeight)))
  }
  // Where a panel that may grow to fullHeight sits: a little above centre.
  function panelY(fullHeight) { return Math.max(margin, Math.round((viewHeight - fullHeight) * 0.36)) }

  // ---- Shared pieces. Each takes the style instance as `theme`.

  // Plain text only: titles, paths and clipboard text are never markup.
  component Label: Text {
    required property QtObject theme
    textFormat: Text.PlainText
    font.family: theme.fontFamily
    font.pixelSize: theme.fontRow
    color: theme.textPrimary
    verticalAlignment: Text.AlignVCenter
    elide: Text.ElideRight
  }

  // The panel itself: shadow, fill and rim. Do not clip it (the shadow lies
  // outside); clip the content placed in it instead.
  component Surface: Item {
    id: surface
    required property QtObject theme
    property real radius: theme.radius
    RectangularShadow {
      anchors.fill: parent
      radius: surface.radius; blur: 46; offset.y: 14
      color: surface.theme.shadow
    }
    Rectangle {
      anchors.fill: parent
      radius: surface.radius
      gradient: Gradient {
        GradientStop { position: 0; color: surface.theme.panelTop }
        GradientStop { position: 1; color: surface.theme.panelBottom }
      }
      border.width: 1
      border.color: surface.theme.panelRim
    }
    // Clicks on the panel are not clicks on the backdrop behind it.
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }
  }

  // A key cap with its meaning, as in the footer of both launchers. Clicking
  // it does what the key does.
  component KeyHint: Item {
    id: hint
    required property QtObject theme
    property string key: ""
    property string label: ""
    property bool showLabel: true
    signal clicked()
    implicitWidth: hintRow.implicitWidth
    implicitHeight: 22
    opacity: enabled ? 1 : 0.4
    Row {
      id: hintRow
      anchors.verticalCenter: parent.verticalCenter
      spacing: 7
      Rectangle {
        height: 21; width: Math.max(23, cap.implicitWidth + 11); radius: 6
        color: hintArea.pressed ? hint.theme.accent : hintArea.containsMouse ? hint.theme.controlRim : hint.theme.fillControl
        border.width: 1
        border.color: hint.theme.controlRim
        Text {
          id: cap
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: hint.key
          font.family: hint.theme.fontFamily
          font.pixelSize: hint.key.length > 2 ? 11 : 13
          color: hintArea.pressed ? hint.theme.selectedInk : hint.theme.textPrimary
        }
      }
      Text {
        visible: hint.showLabel && hint.label !== ""
        height: 21
        verticalAlignment: Text.AlignVCenter
        textFormat: Text.PlainText
        text: hint.label
        font.family: hint.theme.fontFamily
        font.pixelSize: hint.theme.fontHint
        color: hint.theme.textSecondary
      }
    }
    MouseArea {
      id: hintArea
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: hint.clicked()
    }
  }
}
