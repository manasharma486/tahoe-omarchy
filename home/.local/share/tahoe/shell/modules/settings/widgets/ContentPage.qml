// SPDX-License-Identifier: GPL-3.0-or-later
// Derived from lickintosh src/ui/settings/widgets/ContentPage.qml (GPL-3.0-or-later), modified 2026-12-23 for tahoe-shell.
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import qs.services

ScrollView {
    id: root

    default property alias content: _col.data
    property string pageTitle: ""

    clip: true
    contentHeight: _col.implicitHeight + 56
    background: Item {}
    readonly property int inset: width < 560 ? 8 : 24
    contentWidth: Math.max(440, width)
    ScrollBar.horizontal.policy: ScrollBar.AsNeeded

    ScrollBar.vertical: ScrollBar {
        id: _vbar
        parent: root
        x: root.width - width
        width: 4
        policy: ScrollBar.AsNeeded

        contentItem: Rectangle {
            implicitWidth: 4
            radius: 2
            color: Theme.scrollbar
            opacity: _vbar.pressed ? 0.9 : (_vbar.hovered ? 0.7 : 0.0)
            Behavior on opacity { NumberAnimation { duration: ShellConfig.options.appearance.reduceMotion ? 0 : 150 } }
        }
        background: Item {}
    }

    ColumnLayout {
        id: _col
        width: root.contentWidth - 2 * root.inset
        x: root.inset
        y: 20
        spacing: 20
    }
}
