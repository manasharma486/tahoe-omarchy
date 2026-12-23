import QtQuick
import Quickshell

// tahoe-shell stand-in for lickintosh's GlassBackdrop (written 2026-12-23; the
// name and the property names follow lickintosh src/components/glass/GlassBackdrop.qml,
// GPL-3.0-or-later).
//
// lickintosh's version captured the wallpaper and the windows behind a panel
// and fed them to a refraction shader. This one captures nothing. It only
// tells the BoxGlass items of its window which surface they belong to
// (`element`, see Theme.glassElements), so Theme.surfaceFor() can give that
// surface its own opacity. The blur is Hyprland's.
//
// The other properties exist so ported code that sets them still loads.
Item {
    id: root

    property string element: ""

    readonly property var win: QsWindow.window
    readonly property bool flat: true
    readonly property bool ready: true
    readonly property bool captureSettled: true
    readonly property bool glassReady: true
    readonly property bool revealed: true
    readonly property bool instantReveal: true

    // Accepted and ignored.
    property bool captureWindows: false
    property bool gateEnabled: false
    property int gateTimeout: 0
    property bool showDesktopWidgets: false
    property int captureInterval: 0

    width: 0
    height: 0
    visible: false

    onWinChanged: if (win) GlassRegistry.register(win, root)
    Component.onCompleted: if (win) GlassRegistry.register(win, root)
    Component.onDestruction: GlassRegistry.unregister(root)
}
