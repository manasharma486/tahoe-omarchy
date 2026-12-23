// SPDX-License-Identifier: GPL-3.0-or-later
// Part of tahoe-shell settings (new file, 2026-12-23), in the style of lickintosh src/ui/settings/widgets.
import QtQuick
import QtQuick.Layouts
import qs.components
import qs.services

// Label (and optional description) on the left, any control on the right.
RowLayout {
    id: root
    property string text: ""
    property string description: ""
    default property alias content: _slot.data

    Layout.fillWidth: true
    spacing: 12

    ColumnLayout {
        Layout.fillWidth: true
        spacing: 2
        CFText {
            text: root.text
            font.pixelSize: 14
            color: Theme.textPrimary
            elide: Text.ElideRight
            Layout.fillWidth: true
        }
        CFText {
            text: root.description
            font.pixelSize: 12
            gray: true
            visible: root.description.length > 0
            wrapMode: Text.WordWrap
            Layout.fillWidth: true
        }
    }
    RowLayout {
        id: _slot
        spacing: 8
    }
}
