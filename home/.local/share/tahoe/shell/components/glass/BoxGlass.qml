import QtQuick
import Quickshell
import qs.services

// Derived from lickintosh src/components/glass/BoxGlass.qml (GPL-3.0-or-later), modified 2026-12-23 for tahoe-shell.
// Only the flat path is left: a translucent fill (Theme.surfaceFor) under the
// box colour. The blur behind it is Hyprland's, through the layer rules in
// ~/.config/hypr/tahoe.lua. The refracting shader path (GlassSurface/TahoeGlass
// fed by a screen capture) was removed.
//
// An item inside `property bool themed: false` keeps lickintosh's fixed look:
// its own colour plus a lit rim (GlassRim).
Item {
    id: box

    property color color: "#10000000"
    property bool highlightEnabled: true
    property bool transparent: false

    property color light: '#40ffffff'
    property vector2d   lightDir: Qt.vector2d(1, 1)
    property real  rimSize: 0.01
    property real  rimStrength: 1.0

    property var negLight: ""
    property var highlight: ""
    property var shadowOpacity: ""

    property real radius: 50

    property int animationSpeed: 16
    property int animationSpeed2: 16

    // The GlassBackdrop of this window, if it declared one: it names the surface.
    readonly property Item registered: GlassRegistry.lookup(QsWindow.window)
    readonly property string element: registered ? registered.element : ""
    // Accepted so ported code that assigns it still loads; never used.
    property Item backdrop: null
    readonly property bool glassed: false
    readonly property bool flat: Theme.themed(box)
    readonly property bool plainBackground: box.color.a >= 0.45
        && Math.max(box.color.r, box.color.g, box.color.b) - Math.min(box.color.r, box.color.g, box.color.b) < 0.12
        && Theme.luma(box.color) < 0.4

    Behavior on color { PropertyAnimation { duration: box.animationSpeed; easing.type: Easing.InSine } }

    Rectangle {
        anchors.fill: parent
        radius: Math.min(box.radius, Math.min(width, height) / 2)
        color: Theme.surfaceFor(box.element)
        visible: box.flat
    }

    Rectangle {
        anchors.fill: parent
        radius: Math.min(box.radius, Math.min(width, height) / 2)
        color: box.transparent || box.plainBackground ? "transparent" : Theme.boxColor(box, box.color)
        visible: box.flat
    }

    Loader {
        anchors.fill: parent
        active: !box.flat

        sourceComponent: GlassRim {
            baseColor: box.transparent ? "transparent" : Theme.boxColor(box, box.color)
            radius: box.radius
            glowColor: box.highlightEnabled ? Theme.boxRim(box, box.light) : "#00000000"
            lightDir: box.lightDir
            glowEdgeBand: box.rimSize
        }
    }
}
