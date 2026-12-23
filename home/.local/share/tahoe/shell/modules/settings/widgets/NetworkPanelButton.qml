// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.settings.widgets

// An absent panel returns "unknown" over IPC even with a zero exit status.
SButton {
    id: root
    required property bool bluetooth
    enabled: !panel.running
    text: bluetooth ? "Open Bluetooth panel" : "Open Wi-Fi panel"
    onClicked: panel.running = true
    Process {
        id: panel
        command: ["timeout", "4", "omarchy-shell", "shell", "summon",
                  root.bluetooth ? "omarchy.bluetooth" : "omarchy.network", "{}"]
        stdout: StdioCollector { id: result }
        onExited: function(code) {
            if (code !== 0 || result.text.trim() !== "ok")
                Quickshell.execDetached(["xdg-terminal-exec", root.bluetooth ? "bluetoothctl" : "nmtui"])
        }
    }
}
