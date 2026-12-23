// Derived from lickintosh src/ui/topbar/notch/dashboard/TintedIcon.qml (GPL-3.0-or-later), modified 2026-12-23 for tahoe-shell.
// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.VectorImage
import QtQuick.Effects

Item {
    id: root

    property url source
    property color tint: "#FFFFFF"
    property real size: 18

    implicitWidth: root.size
    implicitHeight: root.size

    VectorImage {
        anchors.fill: parent
        source: root.source
        preferredRendererType: VectorImage.CurveRenderer
        layer.enabled: true
        layer.effect: MultiEffect {
            brightness: 1.0
            colorization: 1
            colorizationColor: root.tint
        }
    }
}
