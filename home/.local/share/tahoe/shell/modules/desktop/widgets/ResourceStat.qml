// Derived from lickintosh src/ui/widgets/ResourceStat.qml (GPL-3.0-or-later), modified 2026-12-23 for tahoe-shell.
import QtQuick
import qs.services

Row {
    id: root

    property var look: null
    property string label: ""
    property string value: ""
    property color tint: "#ffffff"
    property real labelWidth: 52

    spacing: 6

    Text {
        width: root.labelWidth
        text: root.label
        color: root.look ? root.look.secondary : Qt.rgba(1, 1, 1, 0.6)
        font.pixelSize: 11
        font.family: Theme.fontFamily
        renderType: Text.NativeRendering
    }

    Text {
        text: root.value
        color: root.tint
        font.pixelSize: 12
        font.weight: Font.Bold
        font.family: Theme.fontFamily
        renderType: Text.NativeRendering
    }
}
