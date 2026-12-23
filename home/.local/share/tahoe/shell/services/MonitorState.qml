pragma Singleton
pragma ComponentBehavior: Bound

// Derived from lickintosh src/services/MonitorState.qml (GPL-3.0-or-later), modified 2026-12-23 for tahoe-shell.
// Read-only here: the monitor layout belongs to ~/.config/hypr/monitors.lua and Omarchy.
// The hyprctl eval and the monitors.lua writer were removed.
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property var monitors: []
    property bool loading: false
    property string error: ""
    Connections {
        target: Quickshell
        function onScreensChanged() { debounce.restart() }
    }
    Timer { id: debounce; interval: 250; onTriggered: root.refresh() }

    readonly property int activeCount: {
        var n = 0
        for (var i = 0; i < root.monitors.length; i++) {
            if (!root.monitors[i].disabled) n++
        }
        return n
    }

    function refresh() {
        if (_listProc.running) { debounce.restart(); return }
        root.loading = true
        _listProc.running = true
    }

    Process {
        id: _listProc
        command: ["timeout", "5", "hyprctl", "monitors", "all", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const outputs = JSON.parse(text)
                    if (!Array.isArray(outputs)) throw new Error()
                    root.monitors = outputs
                    root.error = ""
                } catch (e) {
                    root.error = "Display information is unavailable. Check the Hyprland session and refresh."
                }
                root.loading = false
            }
        }
    }

    // Kept so a ported page that still calls them fails softly. They change nothing.
    readonly property bool readOnly: true

    function applyAndPersist(monitorSpec) {
        console.warn("MonitorState is read-only in tahoe-shell; edit ~/.config/hypr/monitors.lua")
    }

    function toggleDisabled(output, disabled) {
        root.applyAndPersist({ output: output, disabled: disabled })
    }

    Component.onCompleted: root.refresh()
}
