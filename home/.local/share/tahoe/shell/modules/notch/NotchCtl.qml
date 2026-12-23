pragma Singleton
pragma ComponentBehavior: Bound

// SPDX-License-Identifier: GPL-3.0-or-later
// New for tahoe-shell (2026-12-23). Host-side notch logic that lickintosh keeps
// in src/ui/topbar/TopBar.qml and src/services/NotchState.qml: which activity
// the pill shows, and the demo override used by `ipc notch demo <activity>`.
import QtQuick
import Quickshell
import qs.services

Singleton {
    id: root

    // Screen (name) the user last interacted with; the expanded panel and a
    // hover peek are drawn there only.
    property string activeScreen: ""

    property string demoKind: ""

    readonly property var demoLabels: ({
        "media":          "Demo Track — Demo Artist",
        "timer":          "04:59",
        "stopwatch":      "00:12.3",
        "focus":          "Focus",
        "gamemode":       "Game Mode",
        "capture-camera": I18n.tr("Caméra active"),
        "capture-mic":    "Microphone active",
        "capture-screen": "Screen recording"
    })
    readonly property bool demoActive: root.demoKind !== ""

    readonly property string kind: {
        if (root.demoKind !== "")    return root.demoKind
        if (NotchState.topUrgent)    return NotchState.topUrgent.kind
        if (NotchState.alarmFiring)  return "alarm"
        if (NotchState.timerFiring)  return "timer"
        if (ScreenRecordState.active) return "capture-screen"
        return NotchState.ambientKind
    }

    // Returns "" on success, else an error text.
    function demo(activity) {
        const a = (activity || "").toLowerCase()
        _demoEnd.stop()
        root._clear()
        switch (a) {
        case "none": case "clear": case "":
            if (!NotchState.expanded) NotchState.setHovered(false)
            return ""
        case "notification":
            NotchState.notifyIncoming("Demo", "A notification arrived", "")
            return ""
        case "bluetooth":
            NotchState._pushUrgent("bluetooth", "Demo Headphones", I18n.tr("Connecté"), "", 3500)
            return ""
        case "alarm":
            if (AlarmState.firingAlarmId === "") { AlarmState.firingAlarmId = "tahoe-demo"; _demoEnd.restart() }
            return ""
        case "timer-done":
            if (!TimerState.running && TimerState.totalMs === 0) { TimerState.firing = true; root._demoTimerFiring = true; _demoEnd.restart() }
            return ""
        case "camera": case "mic": case "screen":
            root.demoKind = "capture-" + a
            break
        case "recording":
            root.demoKind = "capture-screen"
            break
        case "media": case "timer": case "stopwatch": case "focus": case "gamemode":
        case "capture-camera": case "capture-mic": case "capture-screen":
            root.demoKind = a
            break
        default:
            return "unknown activity '" + activity + "': media timer timer-done stopwatch alarm notification bluetooth camera mic recording focus gamemode none"
        }
        _demoEnd.restart()
        return ""
    }

    property bool _demoTimerFiring: false

    function _clear() {
        root.demoKind = ""
        if (AlarmState.firingAlarmId === "tahoe-demo") AlarmState.firingAlarmId = ""
        if (root._demoTimerFiring) { root._demoTimerFiring = false; TimerState.dismissFiring() }
    }

    Timer {
        id: _demoEnd
        interval: 8000
        onTriggered: {
            root._clear()
            if (!NotchState.expanded) NotchState.setHovered(false)
        }
    }
}
