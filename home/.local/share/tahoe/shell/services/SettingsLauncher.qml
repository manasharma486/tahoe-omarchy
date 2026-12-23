pragma Singleton

// Derived from lickintosh src/services/SettingsLauncher.qml (GPL-3.0-or-later), modified 2026-12-23 for tahoe-shell.
// Opens the settings app, which is its own process (settings.qml), through the
// tahoe-shell launcher so there is one place that knows how it is started.

import Quickshell
import QtQuick

Singleton {
    id: root

    readonly property string binDir: Quickshell.env("TAHOE_BIN_DIR") || Quickshell.env("HOME") + "/.local/bin"

    // page: the name of a settings page ("AppearancePage"), or nothing.
    function open(page) {
        var cmd = [root.binDir + "/tahoe-shell", "settings"]
        if (page && page.length > 0) cmd.push(page)
        Quickshell.execDetached(cmd)
    }
}
