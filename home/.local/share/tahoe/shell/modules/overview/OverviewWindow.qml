// SPDX-License-Identifier: GPL-3.0-or-later
// tahoe-shell overview: the overlay surface. One full-screen layer on the
// monitor the overview was opened on: the veil over the desktop, the workspace
// strip, the toolbar and under them the view (every window, or the windows by
// app). It handles every key, draws the drag ghost and watches Hyprland's
// objects for the controller. All state and every action live in Overview.qml;
// this file shows them and reports what the user does.
import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.components
import qs.components.glass

PanelWindow {
    id: win

    required property var controller

    // The layout unit: 1.0 on a 1600x900 screen; every size is a multiple of it.
    // Before the surface has its size, the screen's stands in for it.
    readonly property real unit: {
        var w = frame.width > 0 ? frame.width : (win.screen ? win.screen.width : 1600)
        var h = frame.height > 0 ? frame.height : (win.screen ? win.screen.height : 900)
        return Math.max(0.72, Math.min(1.3, Math.min(w / 1600, h / 900)))
    }
    readonly property bool picking: win.controller.picking !== null && win.controller.picking !== undefined
    readonly property bool dragging: win.controller.drag !== null && win.controller.drag !== undefined

    function px(n) {
        return Math.round(n * win.unit)
    }

    function fontPx(n) {
        return Math.max(10, Math.round(n * win.unit))
    }

    // What the user calls the workspace a digit key stands for.
    function slotLabel(key) {
        return key === Qt.Key_0 ? "10" : String(key - Qt.Key_0)
    }

    // An arrow key: the grid on screen knows what lies in that direction from
    // the selected card, the controller decides what the key means.
    function arrow(direction) {
        var c = win.controller
        var next = -1
        var view = viewLoader.item
        if (c.zone === "grid" && !win.picking && view && typeof view.gridNeighbor === "function") {
            var n = view.gridNeighbor(c.gridIndex, direction)
            if (typeof n === "number") next = n
        }
        c.navigate(direction, next)
    }

    screen: win.controller.screen
    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "tahoe-overview"
    WlrLayershell.layer: WlrLayer.Overlay
    // Let go of the keyboard the moment closing starts: the controller focuses
    // the chosen window 60 ms later, and Hyprland refuses that while a layer
    // holds the keyboard.
    WlrLayershell.keyboardFocus: win.controller.opened ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    color: "transparent"
    // Click-through while fading out.
    mask: win.controller.opened ? null : noInput

    Region { id: noInput }

    // Names the surface for the BoxGlass items in it; captures nothing.
    GlassBackdrop { element: "overview" }

    Item {
        id: frame
        anchors.fill: parent

        // The veil. At full strength from the first frame and never animated:
        // Hyprland blurs what is behind it and fades the layer itself, and a
        // veil that fades in makes the blur pop.
        Rectangle {
            anchors.fill: parent
            color: win.controller.look.scrim
        }

        // A click on nothing dismisses the overview, or the choice of a desktop.
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            onClicked: {
                if (win.picking) win.controller.cancelPick()
                else win.controller.close()
            }
        }

        // ---- Keys --------------------------------------------------------
        // The only item of the overview that takes the keyboard.
        Item {
            id: keys

            focus: true
            Component.onCompleted: keys.forceActiveFocus()

            Keys.onPressed: function(event) {
                var c = win.controller
                // Closing: the keyboard is already being handed back.
                if (!c.opened) return
                var key = event.key
                var ctrl = (event.modifiers & Qt.ControlModifier) !== 0
                var plain = (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) === 0
                var digit = key >= Qt.Key_0 && key <= Qt.Key_9
                // A held key repeats. That suits moving and typing, not acting.
                var held = event.isAutoRepeat === true
                var ws = null

                if (key === Qt.Key_Escape) {
                    if (!held) c.back()
                } else if (key === Qt.Key_Return || key === Qt.Key_Enter) {
                    // Ctrl+Return starts choosing a desktop for the selection;
                    // once choosing, only a plain Return commits.
                    if (!held) {
                        if (!ctrl) c.activate()
                        else if (!win.picking) c.beginPick("")
                    }
                } else if (key === Qt.Key_Left) {
                    win.arrow("left")
                } else if (key === Qt.Key_Right) {
                    win.arrow("right")
                } else if (key === Qt.Key_Up) {
                    win.arrow("up")
                } else if (key === Qt.Key_Down) {
                    win.arrow("down")
                } else if (key === Qt.Key_Tab) {
                    if (!ctrl) c.cycle(1)
                    else if (!held) c.toggleView()
                } else if (key === Qt.Key_Backtab) {
                    c.cycle(-1)
                } else if (key === Qt.Key_Home) {
                    c.jump(false)
                } else if (key === Qt.Key_End) {
                    c.jump(true)
                } else if (key === Qt.Key_Backspace) {
                    if (ctrl) c.clearQuery()
                    else c.backspace()
                } else if (ctrl && key === Qt.Key_G) {
                    if (!held) c.toggleView()
                } else if (ctrl && key === Qt.Key_U) {
                    c.clearQuery()
                } else if (ctrl && key === Qt.Key_Z) {
                    if (!held) c.undo()
                } else if (digit && plain && win.picking) {
                    // Choosing a desktop: its number moves the windows there.
                    ws = held ? null : c.workspaceBySlot(win.slotLabel(key))
                    if (ws) c.commitPick(ws)
                } else if (digit && ctrl && !win.picking) {
                    // Ctrl+number goes to that desktop of this monitor.
                    ws = held ? null : c.workspaceBySlot(win.slotLabel(key))
                    if (ws) c.activateWorkspace(ws)
                } else if (plain && typeof event.text === "string" && event.text !== "") {
                    // Anything printable goes into the filter.
                    event.accepted = c.typeText(event.text)
                    return
                } else {
                    return
                }
                event.accepted = true
            }
        }

        // ---- Content -----------------------------------------------------
        Item {
            id: content

            // Arrives once the surface exists, leaves when closing starts.
            property bool armed: false
            readonly property bool shown: content.armed && win.controller.opened

            anchors.fill: parent
            transformOrigin: Item.Center
            opacity: 0
            scale: 0.965

            onShownChanged: {
                if (content.shown) {
                    leave.stop()
                    arrive.restart()
                } else {
                    arrive.stop()
                    leave.restart()
                }
            }

            Component.onCompleted: content.armed = true

            ParallelAnimation {
                id: arrive

                NumberAnimation {
                    target: content
                    property: "opacity"
                    to: 1
                    duration: win.controller.look.swift
                    easing.type: Easing.OutCubic
                }

                NumberAnimation {
                    target: content
                    property: "scale"
                    to: 1
                    duration: win.controller.look.enter
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: win.controller.look.spatialCurve
                }
            }

            ParallelAnimation {
                id: leave

                NumberAnimation {
                    target: content
                    property: "opacity"
                    to: 0
                    duration: win.controller.look.exit
                    easing.type: Easing.OutCubic
                }

                NumberAnimation {
                    target: content
                    property: "scale"
                    to: 0.965
                    duration: win.controller.look.exit
                    easing.type: Easing.OutCubic
                }
            }

            WorkspaceStrip {
                id: strip

                controller: win.controller
                unit: win.unit
                z: 1
                anchors.top: parent.top
                anchors.topMargin: win.px(22)
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: win.px(28)
                anchors.rightMargin: win.px(28)
            }

            OverviewToolbar {
                id: toolbar

                controller: win.controller
                unit: win.unit
                z: 1
                anchors.top: strip.bottom
                anchors.topMargin: win.px(14)
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: win.px(44)
                anchors.rightMargin: win.px(44)
            }

            // The view. While a desktop is being chosen it steps back and is
            // inert (a click on it lands on the backdrop and ends the choice);
            // during a drag it only dims, so the strip reads as the place to act.
            Item {
                id: viewArea

                anchors.top: toolbar.bottom
                anchors.topMargin: win.px(14)
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.leftMargin: win.px(44)
                anchors.rightMargin: win.px(44)
                anchors.bottomMargin: win.px(30)
                enabled: !win.picking
                opacity: win.picking ? 0.35 : (win.dragging ? 0.7 : 1)

                Behavior on opacity {
                    NumberAnimation { duration: win.controller.look.swift; easing.type: Easing.OutCubic }
                }

                Component {
                    id: windowsView

                    WindowGrid {
                        controller: win.controller
                        unit: win.unit
                        items: win.controller.visibleWindows
                        pool: win.controller.windows
                        selectedIndex: win.controller.gridIndex
                        focused: win.controller.zone === "grid"
                        spotlight: win.controller.spotlight
                        showDesktop: true
                        emptyTitle: win.controller.filtering ? win.controller.tr("No windows match") : win.controller.tr("No open windows")
                        emptyHint: win.controller.filtering ? win.controller.tr("Press Esc to clear the filter") : win.controller.tr("Windows you open appear here")
                    }
                }

                Component {
                    id: groupsView

                    GroupsView {
                        controller: win.controller
                        unit: win.unit
                    }
                }

                Loader {
                    id: viewLoader

                    // How far below its place the view is while it arrives.
                    property real rise: 0
                    // The first view arrives with the overview itself.
                    property bool primed: false

                    x: 0
                    y: viewLoader.rise
                    width: viewArea.width
                    height: viewArea.height
                    sourceComponent: win.controller.view === "groups" ? groupsView : windowsView

                    onLoaded: {
                        if (!viewLoader.primed) {
                            viewLoader.primed = true
                            return
                        }
                        swap.restart()
                    }
                }

                // One view replacing the other: a short fade and a rise. With
                // the durations at zero it ends at once, fully visible.
                ParallelAnimation {
                    id: swap

                    NumberAnimation {
                        target: viewLoader
                        property: "opacity"
                        from: 0
                        to: 1
                        duration: win.controller.look.page
                        easing.type: Easing.OutCubic
                    }

                    NumberAnimation {
                        target: viewLoader
                        property: "rise"
                        from: win.px(10)
                        to: 0
                        duration: win.controller.look.page
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: win.controller.look.spatialCurve
                    }
                }
            }

            OverviewToast {
                id: toast

                controller: win.controller
                unit: win.unit
                z: 2
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: win.px(26)
            }
        }

        // ---- Drag ghost --------------------------------------------------
        // What is being dragged, beside the pointer. It takes no input: the
        // card that started the drag keeps the pointer, and the workspace
        // tiles find out by themselves that it is over them.
        Item {
            id: ghost

            readonly property var cargo: win.dragging ? win.controller.drag : null
            readonly property bool overTile: win.controller.dropTarget !== 0
            readonly property int cargoCount: ghost.cargo && typeof ghost.cargo.count === "number" ? ghost.cargo.count : 0
            readonly property string cargoName: ghost.cargo && ghost.cargo.name ? String(ghost.cargo.name) : ""
            readonly property string cargoIcon: ghost.cargo && ghost.cargo.icon ? String(ghost.cargo.icon) : ""
            readonly property real reach: win.px(14)
            readonly property real inset: win.px(8)

            enabled: false
            visible: win.dragging
            z: 10
            width: chip.width
            height: chip.height
            // Below and right of the pointer, and never off the screen.
            x: Math.max(ghost.inset, Math.min(frame.width - ghost.width - ghost.inset, win.controller.dragX + ghost.reach))
            y: Math.max(ghost.inset, Math.min(frame.height - ghost.height - ghost.inset, win.controller.dragY + ghost.reach))
            transformOrigin: Item.TopLeft
            opacity: ghost.overTile ? 1 : 0.6
            scale: ghost.overTile ? 1.05 : 1

            Behavior on opacity {
                NumberAnimation { duration: win.controller.look.quick; easing.type: Easing.OutCubic }
            }
            Behavior on scale {
                NumberAnimation { duration: win.controller.look.quick; easing.type: Easing.OutCubic }
            }

            // A soft shadow under the chip.
            Rectangle {
                x: -1
                y: win.px(3)
                width: chip.width + 2
                height: chip.height + 2
                radius: height / 2
                color: win.controller.look.shadow
            }

            Rectangle {
                id: chip

                width: chipRow.width + win.px(24)
                height: win.px(36)
                radius: height / 2
                color: win.controller.look.card
                border.width: 1
                border.color: win.controller.look.cardRim

                Row {
                    id: chipRow

                    anchors.centerIn: parent
                    spacing: win.px(8)

                    Image {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: ghost.cargoIcon !== ""
                        width: win.px(22)
                        height: width
                        source: ghost.cargoIcon
                        sourceSize.width: 64
                        sourceSize.height: 64
                        fillMode: Image.PreserveAspectFit
                        asynchronous: true
                        smooth: true
                    }

                    CFText {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: ghost.cargoName !== ""
                        width: Math.min(implicitWidth, win.px(200))
                        text: ghost.cargoName
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        maximumLineCount: 1
                        color: win.controller.look.text
                        font.pixelSize: win.fontPx(13)
                        font.weight: Font.Medium
                    }

                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: ghost.cargoCount > 1
                        height: win.px(20)
                        width: Math.max(height, countText.implicitWidth + win.px(12))
                        radius: height / 2
                        color: win.controller.look.accent

                        CFText {
                            id: countText

                            anchors.centerIn: parent
                            text: String(ghost.cargoCount)
                            textFormat: Text.PlainText
                            maximumLineCount: 1
                            color: win.controller.look.onAccent
                            font.pixelSize: win.fontPx(11.5)
                            font.weight: Font.DemiBold
                        }
                    }
                }
            }
        }

        // ---- Watchers ----------------------------------------------------
        // What makes the controller event-driven: one Connections per Hyprland
        // object, alive only while the overlay is. A change asks the controller
        // for a new snapshot (it throttles, and ignores them once closing).
        Item {
            id: watchers

            width: 0
            height: 0
            visible: false

            Repeater {
                model: Hyprland.toplevels

                delegate: Item {
                    id: watchedToplevel

                    required property var modelData

                    visible: false
                    width: 0
                    height: 0

                    Connections {
                        target: watchedToplevel.modelData
                        ignoreUnknownSignals: true
                        function onLastIpcObjectChanged() { win.controller.touch() }
                        function onWorkspaceChanged() { win.controller.touch() }
                        function onMonitorChanged() { win.controller.touch() }
                        function onUrgentChanged() { win.controller.touch() }
                        function onWaylandHandleChanged() { win.controller.touch() }
                        function onTitleChanged() { win.controller.touchSoft() }
                    }
                }
            }

            Repeater {
                model: Hyprland.workspaces

                delegate: Item {
                    id: watchedWorkspace

                    required property var modelData

                    visible: false
                    width: 0
                    height: 0

                    Connections {
                        target: watchedWorkspace.modelData
                        ignoreUnknownSignals: true
                        function onLastIpcObjectChanged() { win.controller.touch() }
                        function onActiveChanged() { win.controller.touch() }
                        function onFocusedChanged() { win.controller.touch() }
                        function onUrgentChanged() { win.controller.touch() }
                        function onHasFullscreenChanged() { win.controller.touch() }
                        function onMonitorChanged() { win.controller.touch() }
                        function onIdChanged() { win.controller.touch() }
                        function onNameChanged() { win.controller.touch() }
                    }
                }
            }

            Repeater {
                model: Hyprland.monitors

                delegate: Item {
                    id: watchedMonitor

                    required property var modelData

                    visible: false
                    width: 0
                    height: 0

                    Connections {
                        target: watchedMonitor.modelData
                        ignoreUnknownSignals: true
                        function onLastIpcObjectChanged() { win.controller.touch() }
                        function onActiveWorkspaceChanged() { win.controller.touch() }
                        function onFocusedChanged() { win.controller.touch() }
                        function onXChanged() { win.controller.touch() }
                        function onYChanged() { win.controller.touch() }
                        function onWidthChanged() { win.controller.touch() }
                        function onHeightChanged() { win.controller.touch() }
                        function onScaleChanged() { win.controller.touch() }
                    }
                }
            }
        }
    }
}
