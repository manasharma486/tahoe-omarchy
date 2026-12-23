// SPDX-License-Identifier: GPL-3.0-or-later
// Part of tahoe-shell settings (new file, 2026-12-23), in the style of lickintosh src/ui/settings/widgets.
import QtQuick
import QtQuick.Layouts
import qs.components
import qs.services

RowLayout {
    id: root
    property string label: ""
    property string value: ""
    Layout.fillWidth: true
    spacing: 12

    CFText { text: root.label; font.pixelSize: 14; color: Theme.textPrimary }
    Item { Layout.fillWidth: true }
    CFText {
        Layout.maximumWidth: 400
        text: root.value.length > 0 ? root.value : "—"
        font.pixelSize: 14
        gray: true
        elide: Text.ElideMiddle
        horizontalAlignment: Text.AlignRight
    }
}
