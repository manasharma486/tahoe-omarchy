pragma Singleton
pragma ComponentBehavior: Bound

// SPDX-License-Identifier: GPL-3.0-or-later
// New for tahoe-shell (2026-12-23), modelled on lickintosh src/services/MediaCaptureState.qml.
// True while a screen recorder runs (Omarchy records with gpu-screen-recorder).
// Polls only while something asks for it (watchers > 0). A missing pgrep or
// recorder simply leaves `active` false.
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    reloadableId: "screenRecordState"

    property bool active: false
    property int watchers: 0

    function watch(on) { root.watchers = Math.max(0, root.watchers + (on ? 1 : -1)) }

    Process {
        id: _probe
        // comm is cut at 15 characters, hence "gpu-screen-reco".
        command: ["pgrep", "-x", "gpu-screen-reco|wf-recorder|wl-screenrec"]
        onExited: (code, status) => { root.active = code === 0 }
    }

    Timer {
        interval: 2500
        running: root.watchers > 0 && !GameMode.enabled
        repeat: true
        triggeredOnStart: true
        onTriggered: if (!_probe.running) _probe.running = true
    }

    onWatchersChanged: if (root.watchers === 0) root.active = false
}
