// SPDX-License-Identifier: GPL-3.0-or-later
// Derived from lickintosh src/ui/topbar/statusarea/notifcenter/NotifCenter.qml (GPL-3.0-or-later), modified 2026-12-23 for tahoe-shell.
// Changes: the data is Omarchy's stored notifications (NotifService reader)
// filtered by NotifCenterState. Hidden entries can be restored while Omarchy
// retains them. The weather card shares the desktop location and editor.
// the top offset is the monitor's reserved area instead of a fixed 48 px;
// Escape closes; opened over IPC (target "notifcenter").
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Io
import qs.components.glass
import qs.modules.desktop.widgets
import qs.components
import qs.services

Scope {
    id: root

    property bool opened: false

    readonly property int panelWidth:   340
    readonly property int panelMarginR: 10
    readonly property int panelGap:     8

    // The output the panel is on: the one with focus when open() was called.
    // Set once per opening, never bound to the focus, so an open panel stays
    // where it is when the pointer moves to another monitor.
    property var targetScreen: null

    function _pickScreen() {
        var all = Quickshell.screens
        if (!all || all.length === 0) return null
        var m = null
        try { m = Hyprland.focusedMonitor } catch (e) { m = null }
        var name = m && m.name ? String(m.name) : ""
        if (name !== "") {
            for (var i = 0; i < all.length; i++)
                if (all[i] && all[i].name === name) return all[i]
        }
        // No focused monitor, or one that is not (or no longer) an output.
        return all[0] || null
    }

    function _screenConnected(s) {
        if (!s) return false
        var all = Quickshell.screens
        if (!all) return false
        for (var i = 0; i < all.length; i++)
            if (all[i] && all[i].name === s.name) return true
        return false
    }

    function open() {
        try { Hyprland.refreshMonitors() } catch (e) {}
        // Before `opened`, so the window is created on the right output. Also
        // moves a window that is still playing its exit animation.
        var s = root._pickScreen()
        if (!s) {
            console.warn("NotifCenter: no screen to open on")
            return
        }
        // An "open" for a panel that is already open leaves it where it is.
        if (!root.opened) root.targetScreen = s
        NotifService.reload()
        NotifService.refreshDnd()
        root.opened = true
    }
    function close() { root.opened = false }
    function toggle() { if (root.opened) root.close(); else root.open() }

    onOpenedChanged: NotifService.centerOpened = root.opened
    Component.onDestruction: NotifService.centerOpened = false

    IpcHandler {
        target: "notifcenter"
        function toggle(): void { root.toggle() }
        function open(): void { root.open() }
        function close(): void { root.close() }
        function isOpen(): bool { return root.opened }
        // Empties the panel (local marker) and closes the toasts on screen.
        function clearAll(): void { NotifCenterState.clearAll() }
        function restoreHidden(): void { NotifCenterState.restoreHidden() }
        function count(): int { return NotifCenterState.count }
    }

    Connections {
        target: NotifCenterState
        function onActivated() { root.close() }
    }

    // The panel's output was unplugged: close, and drop the window at once
    // rather than let it play its exit animation on another output.
    Connections {
        target: Quickshell
        function onScreensChanged() {
            if (root._screenConnected(root.targetScreen)) return
            // Also when closed: a later exit animation has no output to run on.
            root.targetScreen = null
            if (!root.opened) return
            console.warn("NotifCenter: the panel's screen is gone, closing")
            root.close()
        }
    }

    Presence {
        id: presence
        wanted: root.opened
        exitDuration: ShellMotion.enter()
    }

    Loader {
        active: presence.present && root.targetScreen !== null
        sourceComponent: Component {
            PanelWindow {
                id: ncWin

                // The output chosen by root.open(), see root.targetScreen.
                screen: root.targetScreen

                // [left, top, right, bottom] kept free by the Omarchy bar and
                // dock on this monitor, as Hyprland reports it.
                readonly property var reserved: {
                    var m = null
                    try { m = Hyprland.monitorFor(ncWin.screen) } catch (e) { m = null }
                    var r = m && m.lastIpcObject ? m.lastIpcObject.reserved : null
                    if (!r || r.length < 4) return [0, 0, 0, 0]
                    return [Number(r[0]) || 0, Number(r[1]) || 0, Number(r[2]) || 0, Number(r[3]) || 0]
                }

                WlrLayershell.namespace:     "tahoe-notifcenter"
                WlrLayershell.keyboardFocus: root.opened ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
                WlrLayershell.layer:         WlrLayer.Overlay
                color:         "transparent"
                exclusiveZone: -1
                anchors { top: true; right: true; bottom: true; left: true }

                property real nowMs: Date.now()
                Timer {
                    interval: 30000
                    running: true
                    repeat: true
                    onTriggered: ncWin.nowMs = Date.now()
                }

                // Click outside closes.
                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.AllButtons
                    onClicked: root.close()
                }

                Item {
                    id: panel
                    width:  root.panelWidth
                    anchors.top:          parent.top
                    anchors.right:        parent.right
                    anchors.bottom:       parent.bottom
                    anchors.topMargin:    ncWin.reserved[1] + root.panelGap
                    anchors.bottomMargin: ncWin.reserved[3] + root.panelGap
                    anchors.rightMargin:  ncWin.reserved[2] + root.panelMarginR

                    focus: true
                    Keys.onEscapePressed: root.close()

                    property bool vis: false
                    Component.onCompleted: { panel.vis = root.opened; panel.forceActiveFocus() }
                    Connections {
                        target: root
                        function onOpenedChanged() { panel.vis = root.opened }
                    }

                    transform: Translate {
                        x: panel.vis ? 0 : root.panelWidth + root.panelMarginR
                        Behavior on x {
                            NumberAnimation {
                                duration: ShellMotion.enter()
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: ShellMotion.spatialCurve
                            }
                        }
                    }
                    opacity: panel.vis ? 1 : 0
                    Behavior on opacity {
                        NumberAnimation { duration: ShellMotion.enter(); easing.type: Easing.BezierSpline; easing.bezierCurve: ShellMotion.effectsCurve }
                    }

                    Flickable {
                        id: flick
                        anchors.top: parent.top
                        anchors.left: parent.left
                        anchors.right: parent.right
                        height: Math.min(parent.height, _col.implicitHeight)
                        contentWidth:  width
                        contentHeight: _col.implicitHeight
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds

                        // Clicks between the cards stay in the panel.
                        MouseArea {
                            width: flick.width
                            height: flick.contentHeight
                            acceptedButtons: Qt.AllButtons
                            onPressed: panel.forceActiveFocus()
                        }

                        ColumnLayout {
                            id: _col
                            width: flick.width
                            spacing: 8

                            // ---- Date and Do Not Disturb -----------------------
                            BoxGlass {
                                id: _header
                                Layout.fillWidth: true
                                Layout.preferredHeight: _headerCol.implicitHeight + 26
                                radius: 20
                                color: Theme.card

                                readonly property date today: new Date(ncWin.nowMs)

                                ColumnLayout {
                                    id: _headerCol
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.leftMargin: 16
                                    anchors.rightMargin: 14
                                    anchors.topMargin: 13
                                    spacing: 10

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 0

                                        Text {
                                            text: Qt.locale().toString(_header.today, "dddd")
                                            font.pixelSize: 12
                                            font.weight: Font.Bold
                                            font.family: Theme.fontFamily
                                            font.capitalization: Font.AllUppercase
                                            color: Theme.accent
                                        }

                                        Text {
                                            Layout.fillWidth: true
                                            text: Qt.locale().toString(_header.today, "d MMMM")
                                            font.pixelSize: 26
                                            font.weight: Font.DemiBold
                                            font.family: Theme.fontDisplay
                                            color: Theme.textPrimary
                                            elide: Text.ElideRight
                                        }
                                    }

                                    Rectangle {
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 1
                                        color: Theme.separator
                                    }

                                    Item {
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 24

                                        RowLayout {
                                            anchors.fill: parent
                                            spacing: 9

                                            Rectangle {
                                                Layout.preferredWidth: 24
                                                Layout.preferredHeight: 24
                                                radius: 12
                                                color: NotifService.dndEnabled ? Theme.accent : Theme.fillControl

                                                CFVI {
                                                    anchors.centerIn: parent
                                                    icon: "dnd.svg"
                                                    size: 13
                                                    color: NotifService.dndEnabled ? Theme.onAccent : Theme.textPrimary
                                                }
                                            }

                                            Text {
                                                Layout.fillWidth: true
                                                text: I18n.tr("Do Not Disturb")
                                                font.pixelSize: 13
                                                font.weight: Font.Medium
                                                font.family: Theme.fontFamily
                                                color: Theme.textPrimary
                                                elide: Text.ElideRight
                                            }

                                            CFSwitch {
                                                id: _dndSwitch
                                                switchHeight: 20
                                                switchWidth: 50
                                                padding: 0
                                                focusPolicy: Qt.NoFocus
                                                checked: NotifService.dndEnabled
                                                // The service is the truth; a click must not leave a local value behind.
                                                Connections {
                                                    target: NotifService
                                                    function onDndEnabledChanged() { _dndSwitch.checked = NotifService.dndEnabled }
                                                }
                                            }
                                        }

                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: NotifService.toggleDnd()
                                        }
                                    }
                                }
                            }

                            // ---- Title, count, Clear All -----------------------
                            BoxGlass {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 36
                                radius: 18
                                color: Theme.card

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 16
                                    anchors.rightMargin: 7
                                    spacing: 8

                                    Text {
                                        Layout.fillWidth: true
                                        text: I18n.tr("Notification Center")
                                        font.pixelSize: 13
                                        font.weight: Font.Bold
                                        font.family: Theme.fontFamily
                                        color: Theme.textPrimary
                                        elide: Text.ElideRight
                                    }

                                    Rectangle {
                                        Layout.preferredWidth: _clearLabel.implicitWidth + 20
                                        Layout.preferredHeight: 22
                                        radius: 11
                                        visible: NotifCenterState.count > 0
                                        color: _clearMa.containsMouse ? Theme.fillControl : Theme.fillSubtle

                                        Text {
                                            id: _clearLabel
                                            anchors.centerIn: parent
                                            text: I18n.tr("Hide all here")
                                            font.pixelSize: 11
                                            font.weight: Font.Medium
                                            font.family: Theme.fontFamily
                                            color: Theme.textPrimary
                                        }

                                        MouseArea {
                                            id: _clearMa
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: _clearAnim.start()
                                        }
                                    }
                                }
                            }

                            // ---- Notifications ---------------------------------
                            ColumnLayout {
                                id: _notifsBlock
                                Layout.fillWidth: true
                                spacing: 8

                                SequentialAnimation {
                                    id: _clearAnim
                                    NumberAnimation { target: _notifsBlock; property: "opacity"; to: 0; duration: ShellMotion.fade(); easing.type: Easing.BezierSpline; easing.bezierCurve: ShellMotion.effectsCurve }
                                    ScriptAction { script: NotifCenterState.clearAll() }
                                    PauseAnimation { duration: 20 }
                                    NumberAnimation { target: _notifsBlock; property: "opacity"; to: 1; duration: ShellMotion.effects() }
                                }

                                Repeater {
                                    model: NotifCenterState.systemGroups
                                    delegate: NotifStack {
                                        required property var modelData
                                        Layout.fillWidth: true
                                        appName: modelData.appName
                                        items:   modelData.items
                                        nowMs:   ncWin.nowMs
                                    }
                                }

                                Repeater {
                                    model: NotifCenterState.appGroups
                                    delegate: NotifStack {
                                        required property var modelData
                                        Layout.fillWidth: true
                                        appName: modelData.appName
                                        items:   modelData.items
                                        nowMs:   ncWin.nowMs
                                    }
                                }

                                BoxGlass {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 54
                                    radius: 16
                                    color: Theme.card
                                    visible: NotifCenterState.count === 0

                                    Text {
                                        anchors.centerIn: parent
                                        text: I18n.tr("No Notifications")
                                        font.pixelSize: 12
                                        font.family: Theme.fontFamily
                                        color: Theme.textSecondary
                                    }
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 32
                                radius: 16
                                visible: NotifCenterState.hiddenCount > 0
                                color: _restoreMouse.containsMouse ? Theme.fillControl : Theme.card
                                Text {
                                    anchors.centerIn: parent
                                    textFormat: Text.PlainText
                                    text: I18n.tr("Restore hidden notifications") + "  (" + NotifCenterState.hiddenCount + ")"
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 12
                                    color: Theme.textPrimary
                                }
                                MouseArea {
                                    id: _restoreMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: NotifCenterState.restoreHidden()
                                }
                            }

                            Repeater {
                                model: WidgetState.notifCenter.filter(w => w.type === "weather").slice(0, 1)
                                WidgetView {
                                    required property var modelData
                                    widgetData: Object.assign({}, modelData, { size: "m", theme: Theme.isLight ? "light" : "glass" })
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: WidgetState.sizeOf("m").h
                                }
                            }

                            // ---- Calendar --------------------------------------
                            CalendarCard {
                                Layout.fillWidth: true
                                today: _header.today
                            }
                        }
                    }
                }

                GlassBackdrop { element: "notifcenter" }
            }
        }
    }
}
