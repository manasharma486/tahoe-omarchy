pragma Singleton

// Derived from lickintosh src/services/GameMode.qml (GPL-3.0-or-later), modified 2026-12-23 for tahoe-shell.
// Only the flag is left. lickintosh switched Hyprland's animations, blur, gaps and
// the power profile from here; in tahoe-shell Hyprland and power belong to Omarchy,
// so enabling this only quietens tahoe-shell itself (ShellMotion durations drop to
// zero and the polling services pause).

import QtQuick
import Quickshell

Singleton {
    id: root

    property bool enabled: false

    function toggle() { root.enabled = !root.enabled }
    function enable() { root.enabled = true }
    function disable() { root.enabled = false }

    function _restore() {
        if (ShellConfig.ready) root.enabled = ShellConfig.options.session.gameMode
    }

    Component.onCompleted: root._restore()

    Connections {
        target: ShellConfig
        function onReadyChanged() { root._restore() }
    }

    onEnabledChanged: {
        if (ShellConfig.ready) ShellConfig.options.session.gameMode = root.enabled
    }
}
