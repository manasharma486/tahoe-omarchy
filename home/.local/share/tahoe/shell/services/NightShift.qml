pragma Singleton

// Derived from lickintosh src/services/NightShift.qml (GPL-3.0-or-later), modified 2026-12-23 for tahoe-shell.
// lickintosh ran its own hyprsunset process. Omarchy already runs one, so this
// only asks Omarchy: state from `omarchy-toggle-nightlight --status`, toggling
// with `omarchy-toggle-nightlight`. No hyprsunset is ever started from here.

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    reloadableId: "nightShift"

    readonly property int minTemperature: 2500
    readonly property int maxTemperature: 6000

    // Read-only mirrors of Omarchy's state; call toggle() / refresh().
    property bool enabled: false
    property int temperature: 4000
    property bool available: true

    function toggle() {
        if (!root.available || toggleProc.running) return
        toggleProc.running = true
    }

    function refresh() {
        if (!statusProc.running) statusProc.running = true
    }

    // Applies at once when night light is on; remembered for display otherwise.
    function setTemperature(value) {
        var t = Math.max(root.minTemperature, Math.min(root.maxTemperature, Math.round(value)))
        if (ShellConfig.ready) ShellConfig.options.session.nightTemperature = t
        if (root.enabled) {
            root.temperature = t
            Quickshell.execDetached(["hyprctl", "hyprsunset", "temperature", String(t)])
        }
    }

    Process {
        id: toggleProc
        command: ["omarchy-toggle-nightlight"]
        onExited: root.refresh()
    }

    Process {
        id: statusProc
        running: true
        command: ["omarchy-toggle-nightlight", "--status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var s = JSON.parse(text)
                    root.enabled = s.enabled === true
                    if (typeof s.temperature === "number") root.temperature = s.temperature
                } catch (e) {
                    root.enabled = false
                }
            }
        }
        onExited: function(code) { if (code === 127) root.available = false }
    }
}
