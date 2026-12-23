// SPDX-License-Identifier: GPL-3.0-or-later
// Derived from lickintosh src/ui/topbar/statusarea/notifcenter/NotifIcon.qml (GPL-3.0-or-later), modified 2026-12-23 for tahoe-shell.
// Changes: icon comes from Omarchy's stored appIcon/app strings; a bell stands in when nothing resolves.
import QtQuick
import Quickshell
import qs.components
import qs.services

Item {
    id: root

    property string icon:    ""
    property string appName: ""
    property int    size: 32

    readonly property string resolvedSource: {
        try {
            if (root.icon !== "") {
                if (root.icon.startsWith("file://") || root.icon.startsWith("image://")) return root.icon
                if (root.icon.startsWith("/")) return "file://" + root.icon
                var byIconName = IconResolver.byName(root.icon)
                if (byIconName) return byIconName
                var byId = IconResolver.forAppId(root.icon)
                if (byId) return byId
            }
            var byApp = IconResolver.forAppId(root.appName)
            if (byApp) return byApp
        } catch (e) {
        }
        return ""
    }

    readonly property bool usable: root.resolvedSource !== "" && _img.status !== Image.Error

    width:  root.size
    height: root.size

    Rectangle {
        anchors.fill: parent
        radius: root.size * 0.28
        color: Theme.fillControl
        visible: !root.usable

        CFVI {
            anchors.centerIn: parent
            icon: "notch/bell.svg"
            size: Math.round(root.size * 0.55)
            color: Theme.textSecondary
        }
    }

    Image {
        id: _img
        anchors.fill: parent
        visible: root.usable
        source: root.resolvedSource
        sourceSize.width: root.size * 2
        sourceSize.height: root.size * 2
        fillMode: Image.PreserveAspectFit
        smooth: true
        mipmap: true
        asynchronous: true
    }
}
