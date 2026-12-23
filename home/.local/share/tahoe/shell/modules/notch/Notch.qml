// Derived from lickintosh src/ui/topbar/TopBar.qml (notch host, lines 122-232) and
// src/shell.qml (lines 69-104) (GPL-3.0-or-later), modified 2026-12-23 for tahoe-shell.
// SPDX-License-Identifier: GPL-3.0-or-later
//
// In lickintosh the notch is drawn inside the top-bar window. Here it has its
// own layer surface per screen (namespace "tahoe-notch"), laid over Omarchy's
// bar: top-centre, no exclusive zone, input only on the pill itself.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.services

Scope {
    id: root

    readonly property var cfg: ShellConfig.options.notch
    readonly property bool shown: root.cfg.visible !== false
    // "all" (lickintosh's behaviour), "focused", "primary", or an output name.
    readonly property string screenMode: root.cfg.screen || "all"
    readonly property bool showNotifications: root.cfg.showNotifications !== false

    readonly property string focusedName: Hyprland.focusedMonitor ? Hyprland.focusedMonitor.name : ""

    readonly property var targetScreens: {
        const all = Quickshell.screens
        if (!root.shown || all.length === 0) return []
        if (root.screenMode === "all") return all
        const want = root.screenMode === "focused" ? root.focusedName
                   : root.screenMode === "primary" ? all[0].name
                   : root.screenMode
        const hit = all.filter(s => s.name === want)
        return hit.length > 0 ? hit : [all[0]]
    }

    function _targetHas(name) {
        for (var i = 0; i < root.targetScreens.length; i++)
            if (root.targetScreens[i].name === name) return true
        return false
    }

    // For actions that do not come from the pointer (IPC, keybind).
    function _claimFocusedScreen() {
        NotchCtl.activeScreen = root._targetHas(root.focusedName) ? root.focusedName
                              : root.targetScreens.length > 0 ? root.targetScreens[0].name : ""
    }

    function _iconFor(entry) {
        const i = entry.appIcon || ""
        if (i === "") return ""
        if (i.startsWith("/")) return "file://" + i
        if (i.indexOf("://") !== -1) return i
        return Quickshell.iconPath(i, true)
    }

    // Omarchy shows its own toast; the notch only peeks for a few seconds.
    Connections {
        target: NotifService
        function onIncoming(entry) {
            if (!root.shown || !root.showNotifications || NotifService.dndEnabled || !entry) return
            NotchState.notifyIncoming(NotifService.appLabel(entry), entry.summary || "", root._iconFor(entry))
        }
    }

    Component.onCompleted: {
        ScreenRecordState.watch(true)
        Hyprland.refreshMonitors()
    }
    Component.onDestruction: {
        ScreenRecordState.watch(false)
        NotchState.close()
    }

    // One grab for every screen's notch (Hyprland keeps a single grab).
    HyprlandFocusGrab {
        active: NotchState.expanded && root.shown
        windows: notches.instances
        onCleared: NotchState.close()
    }

    IpcHandler {
        target: "notch"

        function toggle(): void {
            if (!NotchState.expanded) root._claimFocusedScreen()
            NotchState.toggleExpanded()
        }
        function expand(): void {
            if (NotchState.expanded) return
            root._claimFocusedScreen()
            NotchState.toggleExpanded()
        }
        function collapse(): void {
            NotchState.close()
            NotchState.setHovered(false)
        }
        function peek(): void {
            root._claimFocusedScreen()
            NotchState.setHovered(true)
        }
        // media timer timer-done stopwatch alarm notification bluetooth camera mic recording focus gamemode none
        function demo(activity: string): string {
            const err = NotchCtl.demo(activity)
            return err === "" ? "ok" : err
        }
        function timer(seconds: int): void {
            if (seconds > 0) TimerState.start(seconds * 1000)
            else TimerState.cancel()
        }
        function stopwatch(): void { StopwatchState.toggle() }
        function status(): string {
            return JSON.stringify({
                state: NotchState.visualState,
                kind: NotchCtl.kind,
                urgent: NotchState.hasUrgentActivity,
                screens: root.targetScreens.map(s => s.name),
                activeScreen: NotchCtl.activeScreen,
                recording: ScreenRecordState.active,
                dnd: NotifService.dndEnabled
            })
        }
    }

    Variants {
        id: notches
        model: root.targetScreens

        PanelWindow {
            id: win
            required property var modelData
            screen: modelData

            readonly property string screenName: modelData ? modelData.name : ""
            readonly property var hyprMonitor: Hyprland.monitorFor(win.screen)
            // Hyprland's hasFullscreen is also true for a maximized window, which
            // keeps the bar; the toplevel protocol tells real fullscreen apart.
            readonly property bool fullscreen: {
                if (!win.hyprMonitor || !win.hyprMonitor.activeWorkspace
                    || win.hyprMonitor.activeWorkspace.hasFullscreen !== true) return false
                const tl = ToplevelManager.toplevels.values
                for (var i = 0; i < tl.length; i++) {
                    if (!tl[i].fullscreen) continue
                    const sc = tl[i].screens
                    if (!sc || sc.length === 0) return true
                    for (var j = 0; j < sc.length; j++) if (sc[j] === win.screen) return true
                }
                return false
            }

            // Height of Omarchy's bar = what the monitor reserves at the top.
            readonly property int barHeight: {
                if (root.cfg.barHeight > 0) return root.cfg.barHeight
                const o = win.hyprMonitor ? win.hyprMonitor.lastIpcObject : null
                const r = o && o.reserved ? Number(o.reserved[1]) : 0
                return r >= 16 && r <= 64 ? r : 24
            }

            // The expanded panel and a hover peek belong to one screen; an
            // urgent peek (notification, bluetooth, alarm) shows on all.
            readonly property bool mine: NotchCtl.activeScreen === "" || NotchCtl.activeScreen === win.screenName
            readonly property string localState: {
                const s = NotchState.visualState
                if (s === "expanded") return win.mine ? s : (NotchState.hasUrgentActivity ? "peek" : "idle")
                if (s === "peek") return (win.mine || NotchState.hasUrgentActivity) ? s : "idle"
                return s
            }
            readonly property bool isPeek:      win.localState === "peek"
            readonly property bool isExpanded:  win.localState === "expanded"
            readonly property bool isDashboard: win.isExpanded && !NotchState.hasUrgentActivity

            readonly property real maxWidth: Math.min(1200, (win.screen ? win.screen.width : 1200) - 16)
            readonly property real idleHeight: Math.max(16, win.barHeight - 4)
            readonly property real pillY: (win.barHeight - win.idleHeight) / 2

            readonly property real targetWidth: win.isDashboard ? win.maxWidth
                                              : win.isExpanded  ? Math.min(440, win.maxWidth)
                                              : win.isPeek      ? 260
                                              : NotchCtl.kind === "media" ? 148
                                                                           : 120
            readonly property real targetHeight: win.isDashboard ? 270
                                               : win.isExpanded  ? 170
                                               : win.isPeek      ? win.idleHeight + 14
                                                                 : win.idleHeight
            readonly property real targetRadius: win.isExpanded ? 26
                                               : win.isPeek     ? (win.idleHeight + 14) / 2
                                                                : win.idleHeight / 2

            property real expandedWidth: win.maxWidth
            property real expandedHeight: 270
            Binding { target: win; property: "expandedWidth";  value: win.targetWidth;  when: win.isExpanded }
            Binding { target: win; property: "expandedHeight"; value: win.targetHeight; when: win.isExpanded }

            visible: !win.fullscreen
            color: "transparent"
            anchors.top: true
            implicitWidth: win.maxWidth
            implicitHeight: 270 + win.pillY + 8
            exclusionMode: ExclusionMode.Ignore
            exclusiveZone: 0
            WlrLayershell.namespace: "tahoe-notch"
            WlrLayershell.layer: root.cfg.layer === "top" ? WlrLayer.Top : WlrLayer.Overlay
            // Notes and tasks take text, so the open panel may be focused by a click.
            WlrLayershell.keyboardFocus: win.isExpanded ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

            // Only the pill takes input; the rest of the surface is click-through.
            mask: Region { item: pill }

            Rectangle {
                id: pill
                x: (win.width - width) / 2
                y: win.pillY
                width:  win.targetWidth
                height: win.targetHeight
                radius: win.targetRadius
                color:  "#0A0A0A"
                clip:   true

                Behavior on width  { NumberAnimation { duration: ShellMotion.spatial(); easing.type: Easing.BezierSpline; easing.bezierCurve: ShellMotion.spatialCurve } }
                Behavior on height { NumberAnimation { duration: ShellMotion.spatial(); easing.type: Easing.BezierSpline; easing.bezierCurve: ShellMotion.spatialCurve } }
                Behavior on radius { NumberAnimation { duration: ShellMotion.spatial(); easing.type: Easing.BezierSpline; easing.bezierCurve: ShellMotion.spatialCurve } }

                FadeLoader {
                    anchors.fill: parent
                    anchors.margins: 3
                    shouldBeActive: !win.isExpanded
                    fadeDuration: ShellMotion.effects()
                    fadeCurve: ShellMotion.effectsCurve
                    enterDelay: ShellMotion.spatial(0.4)
                    sourceComponent: NotchPill { peek: win.isPeek }
                }

                FadeLoader {
                    width: win.expandedWidth - 32
                    height: win.expandedHeight - 32
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.top: parent.top
                    anchors.topMargin: 16
                    shouldBeActive: win.isExpanded
                    fadeDuration: ShellMotion.effects()
                    fadeCurve: ShellMotion.effectsCurve
                    enterDelay: ShellMotion.spatial(0.3)
                    sourceComponent: NotchExpandedContent {}
                }

                MouseArea {
                    anchors.fill: parent
                    enabled: !win.isExpanded
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onEntered: { NotchCtl.activeScreen = win.screenName; NotchState.setHovered(true) }
                    onExited:  NotchState.setHovered(false)
                    onClicked: { NotchCtl.activeScreen = win.screenName; NotchState.toggleExpanded() }
                }

                // Safety net beside the focus grab: once the pointer has been
                // on the open panel and leaves it, close after a moment,
                // unless something is being typed.
                HoverHandler {
                    id: panelHover
                    enabled: win.isExpanded
                    onHoveredChanged: {
                        if (hovered) leaveTimer.stop()
                        else if (win.isExpanded) leaveTimer.restart()
                    }
                }
                Timer {
                    id: leaveTimer
                    interval: 2500
                    onTriggered: {
                        if (!win.isExpanded || panelHover.hovered) return
                        const f = pill.Window.activeFocusItem
                        if (f && f.cursorPosition !== undefined && f.activeFocus) return
                        NotchState.close()
                    }
                }
            }
        }
    }

    component FadeLoader: Loader {
        id: fl
        property bool shouldBeActive: false
        property int fadeDuration: 200
        property int enterDelay: 0
        property var fadeCurve: [0.34, 0.8, 0.34, 1, 1, 1]

        active: false
        opacity: 0

        states: State {
            name: "active"
            when: fl.shouldBeActive
            PropertyChanges { fl.opacity: 1; fl.active: true }
        }

        transitions: [
            Transition {
                from: ""; to: "active"
                SequentialAnimation {
                    PropertyAction { property: "active" }
                    NumberAnimation { property: "opacity"; from: 0; to: 0; duration: fl.enterDelay }
                    NumberAnimation { property: "opacity"; duration: fl.fadeDuration; easing.type: Easing.BezierSpline; easing.bezierCurve: fl.fadeCurve }
                }
            },
            Transition {
                from: "active"; to: ""
                SequentialAnimation {
                    NumberAnimation { property: "opacity"; duration: fl.fadeDuration; easing.type: Easing.BezierSpline; easing.bezierCurve: fl.fadeCurve }
                    PropertyAction { property: "active" }
                }
            }
        ]
    }
}
