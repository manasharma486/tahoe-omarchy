pragma Singleton

// Derived from lickintosh src/services/KeepAwake.qml (GPL-3.0-or-later), modified 2026-12-23 for tahoe-shell.
import QtQuick
import Quickshell

Singleton {
    id: root

    reloadableId: "keepAwake"

    property bool enabled: false

    function toggle() {
        root.enabled = !root.enabled
    }

    function _restore() {
        if (ShellConfig.ready) root.enabled = ShellConfig.options.session.keepAwake
    }

    onEnabledChanged: {
        if (ShellConfig.ready) ShellConfig.options.session.keepAwake = root.enabled
    }

    Component.onCompleted: root._restore()

    Connections {
        target: ShellConfig
        function onReadyChanged() { root._restore() }
    }
}
