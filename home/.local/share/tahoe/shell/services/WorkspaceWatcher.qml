pragma Singleton

// Derived from lickintosh src/services/WorkspaceWatcher.qml (GPL-3.0-or-later), modified 2026-12-23 for tahoe-shell.
import QtQuick
import Quickshell
import Quickshell.Hyprland

Singleton {
    id: root

    signal changed()

    readonly property var eventNames: ["workspace", "workspacev2", "activespecial", "activespecialv2"]

    Connections {
        target: Hyprland

        function onRawEvent(event) {
            if (root.eventNames.indexOf(event.name) !== -1)
                root.changed()
        }
    }
}
