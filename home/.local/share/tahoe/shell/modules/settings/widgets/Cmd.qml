// SPDX-License-Identifier: GPL-3.0-or-later
// Part of tahoe-shell settings (new file, 2026-12-23), in the style of lickintosh src/ui/settings/widgets.
import QtQuick
import Quickshell
import Quickshell.Io

// Runs a command and keeps what it printed. `run()` runs it again;
// `act(argv)` starts a detached command (a user action) and re-reads after.
Item {
    id: root
    property var command: []
    property bool auto: true
    property string text: ""
    property int exitCode: -1
    property bool running: _p.running
    property int rereadDelay: 700
    signal done()
    visible: false

    readonly property var lines: root.text.length > 0 ? root.text.split("\n") : []

    function run() {
        if (root.command.length === 0) return
        if (_p.running) { _again.restart(); return }
        _p.running = true
    }
    function act(argv) {
        Quickshell.execDetached(argv)
        _again.restart()
    }

    Process {
        id: _p
        command: root.command
        stdout: StdioCollector {
            onStreamFinished: {
                root.text = text.replace(/\s+$/, "")
                root.done()
            }
        }
        onExited: function(code) { root.exitCode = code }
    }
    Timer { id: _again; interval: root.rereadDelay; onTriggered: root.run() }
    Component.onCompleted: if (root.auto) root.run()
}
