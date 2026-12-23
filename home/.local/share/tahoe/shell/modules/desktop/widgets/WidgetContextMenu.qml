// Derived from lickintosh src/ui/widgets/WidgetContextMenu.qml (GPL-3.0-or-later), modified 2026-12-23 for tahoe-shell.
import QtQuick
import QtQuick.Controls as Controls
import qs.services

Item {
    id: root
    property var entries: []
    property var subEntries: []
    property real originX: 0
    property real originY: 0
    property real subY: 0
    readonly property bool rightFits: panel.x + panel.width + subPanel.width <= width - 8
    readonly property bool stacked: !rightFits && panel.x < subPanel.width + 8
    readonly property color ink: {
        function linear(v) { return v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4) }
        const c = Theme.accent
        return 0.2126 * linear(c.r) + 0.7152 * linear(c.g) + 0.0722 * linear(c.b) > 0.179 ? "black" : "white"
    }
    signal chosen(string action)
    anchors.fill: parent
    visible: false
    z: 1000

    function openAt(px, py, list) {
        subEntries = []
        entries = list
        originX = px
        originY = py
        panel.reset()
        visible = true
    }
    // Closing destroys submenu delegates immediately. Emit from this stable scope.
    function choose(action) {
        close()
        chosen(action)
    }
    function close() {
        visible = false
        subEntries = []
    }
    function submenu(entry, y) {
        subY = y
        subEntries = entry.children || []
        subPanel.reset()
    }

    component MenuPanel: Rectangle {
        id: menuPanel
        required property var items
        property bool secondary: false
        readonly property bool back: secondary && root.stacked
        function reset() { viewport.cancelFlick(); viewport.contentY = 0 }
        width: Math.min(232, Math.max(1, root.width - 16))
        height: Math.min(Math.max(1, root.height - 16), rows.height + 12 + backButton.height)
        radius: 12
        color: Qt.alpha(Theme.isGlass ? Theme.window : Theme.panel, 0.98)
        border.color: Theme.panelRim

        Rectangle {
            id: backButton
            visible: menuPanel.back
            x: 6; y: 6
            width: parent.width - 12
            height: visible ? 30 : 0
            radius: 6
            color: backMouse.containsMouse ? Theme.fillControl : Theme.fillRow
            Text {
                anchors.centerIn: parent
                text: "‹  Back"
                color: Theme.textPrimary
                font.family: Theme.fontFamily
                font.pixelSize: 13
            }
            MouseArea {
                id: backMouse
                anchors.fill: parent
                hoverEnabled: true
                onClicked: root.subEntries = []
            }
        }

        Flickable {
            id: viewport
            x: 6; y: 6 + backButton.height
            width: parent.width - 12
            height: Math.max(1, parent.height - y - 6)
            contentWidth: width
            contentHeight: rows.height
            boundsBehavior: Flickable.StopAtBounds
            clip: true
            Controls.ScrollBar.vertical: Controls.ScrollBar {
                policy: viewport.contentHeight > viewport.height ? Controls.ScrollBar.AlwaysOn : Controls.ScrollBar.AlwaysOff
            }
            onMovementStarted: if (!menuPanel.secondary) root.subEntries = []

            Column {
                id: rows
                width: viewport.width - (viewport.contentHeight > viewport.height ? 10 : 0)
                Repeater {
                    model: menuPanel.items
                    delegate: Rectangle {
                        id: row
                        required property var modelData
                        readonly property bool branch: !!modelData.children
                        readonly property bool hot: area.containsMouse && !modelData.disabled && !modelData.separator
                        readonly property color foreground: hot ? root.ink : modelData.disabled ? Theme.textSecondary
                            : modelData.danger ? (Theme.isLight ? "#b52221" : "#ff827c") : Theme.textPrimary
                        width: parent.width
                        height: modelData.separator ? 9 : 28
                        radius: 6
                        color: hot ? Theme.accent : "transparent"
                        Behavior on color { ColorAnimation { duration: ShellMotion.fade(0.45) } }
                        Rectangle {
                            anchors.centerIn: parent
                            width: parent.width - 10
                            height: 1
                            visible: !!row.modelData.separator
                            color: Theme.separator
                        }
                        Text {
                            x: 7
                            anchors.verticalCenter: parent.verticalCenter
                            text: row.modelData.checked ? "✓" : ""
                            color: row.foreground
                            font.pixelSize: 12
                        }
                        Text {
                            x: row.modelData.checkable ? 25 : 9
                            width: parent.width - x - (row.branch ? 24 : 8)
                            anchors.verticalCenter: parent.verticalCenter
                            text: row.modelData.label || ""
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            color: row.foreground
                            font.family: Theme.fontFamily
                            font.pixelSize: 13
                        }
                        Text {
                            anchors.right: parent.right
                            anchors.rightMargin: 9
                            anchors.verticalCenter: parent.verticalCenter
                            text: row.branch ? "›" : ""
                            color: row.foreground
                            font.pixelSize: 16
                        }
                        MouseArea {
                            id: area
                            anchors.fill: parent
                            hoverEnabled: true
                            enabled: !row.modelData.separator
                            onEntered: {
                                if (!menuPanel.secondary && !root.stacked && !viewport.moving)
                                    root.submenu(row.modelData, row.mapToItem(root, 0, 0).y)
                            }
                            onClicked: {
                                if (row.modelData.disabled) return
                                if (row.branch) {
                                    root.submenu(row.modelData, row.mapToItem(root, 0, 0).y)
                                    return
                                }
                                root.choose(row.modelData.action)
                            }
                        }
                    }
                }
            }
        }
    }

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        onPressed: root.close()
    }
    MenuPanel {
        id: panel
        items: root.entries
        visible: !root.stacked || !subPanel.visible
        x: Math.max(8, Math.min(root.originX, root.width - width - 8))
        y: Math.max(8, Math.min(root.originY, root.height - height - 8))
    }
    MenuPanel {
        id: subPanel
        secondary: true
        visible: root.subEntries.length > 0
        items: root.subEntries
        x: root.stacked ? panel.x : root.rightFits ? panel.x + panel.width - 2 : panel.x - width + 2
        y: Math.max(8, Math.min(root.stacked ? panel.y : root.subY - 6, root.height - height - 8))
    }
}
