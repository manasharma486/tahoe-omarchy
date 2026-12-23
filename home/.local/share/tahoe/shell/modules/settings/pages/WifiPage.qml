// SPDX-License-Identifier: GPL-3.0-or-later
// Part of tahoe-shell settings (new file, 2026-12-23). It replaces lickintosh's
// src/ui/settings/pages/WifiPage.qml: that page needs services/NetworkManager.qml,
// whose network list stays empty on this Qt (it pushes into a readonly
// list<> property). Use NetworkManager for status and power, and Omarchy for joining.
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.services
import qs.components
import qs.modules.settings.widgets

ContentPage {
    id: root

    property var info: ({})

    Cmd {
        id: _state
        command: ["timeout", "5", "bash", "-c", [
            "export LC_ALL=C",
            "echo radio=$(nmcli -t -f WIFI general 2>/dev/null)",
            "echo hw=$(nmcli -t -f WIFI-HW general 2>/dev/null)",
            "echo adapter=$(nmcli -t -f TYPE device status 2>/dev/null | grep -m1 '^wifi$')",
            "dev=$(nmcli -t -f DEVICE,TYPE,STATE device status 2>/dev/null | awk -F: '$2 == \"wifi\" && $3 == \"connected\" { print $1; exit }')",
            "echo device=$dev",
            // SSID last: it is the only field that may contain a colon.
            "nmcli -t -f ACTIVE,SIGNAL,FREQ,SECURITY,SSID device wifi list --rescan no 2>/dev/null | awk -F: '$1 == \"yes\" { print \"signal=\" $2; print \"freq=\" $3; print \"security=\" $4; sub(/^([^:]*:){4}/, \"\"); gsub(/\\\\:/, \":\"); print \"ssid=\" $0; exit }'",
            "[ -n \"$dev\" ] && echo ip=$(nmcli -g IP4.ADDRESS device show \"$dev\" 2>/dev/null | head -n1)",
            "[ -n \"$dev\" ] && echo gateway=$(nmcli -g IP4.GATEWAY device show \"$dev\" 2>/dev/null | head -n1)",
            "echo ethernet=$(nmcli -t -f DEVICE,TYPE,STATE device status 2>/dev/null | awk -F: '$2 == \"ethernet\" && $3 == \"connected\" { print $1; exit }')"
        ].join("; ")]
        onDone: {
            var out = {}
            for (var i = 0; i < lines.length; i++) {
                var k = lines[i].indexOf("=")
                if (k > 0) out[lines[i].substring(0, k)] = lines[i].substring(k + 1).trim()
            }
            root.info = out
            if (root.expected && !power.running) {
                root.powerError = root.expected === out.radio ? "" : "The Wi-Fi radio did not change state. Check airplane mode or the hardware switch."
                root.expected = ""
            }
        }
    }
    Timer { interval: 5000; running: true; repeat: true; onTriggered: _state.run() }

    readonly property bool radioOn: root.info.radio === "enabled"
    readonly property bool connected: !!root.info.device
    readonly property bool known: radioOn || info.radio === "disabled"
    readonly property string unavailable: !known ? "NetworkManager is unavailable."
        : info.hw === "disabled" ? "Wi-Fi is blocked by the hardware switch."
        : !info.adapter ? "No Wi-Fi adapter detected." : ""
    property string expected: ""
    property string powerError: ""
    Process {
        id: power
        command: ["timeout", "8", "nmcli", "radio", "wifi", root.expected === "enabled" ? "on" : "off"]
        stderr: StdioCollector { id: errors }
        onExited: function(code) {
            if (code !== 0) {
                root.expected = ""
                root.powerError = code === 124 ? "Changing Wi-Fi power timed out."
                    : errors.text.trim() || "Unable to change Wi-Fi power."
            }
            _state.run()
        }
    }

    function signalIcon() {
        var s = parseInt(root.info.signal) || 0
        if (!root.connected) return "wifi/nm-signal-0-symbolic.svg"
        if (s >= 80) return "wifi/nm-signal-100-symbolic.svg"
        if (s >= 55) return "wifi/nm-signal-66-symbolic.svg"
        if (s >= 25) return "wifi/nm-signal-33-symbolic.svg"
        return "wifi/nm-signal-0-symbolic.svg"
    }

    ContentSection {
        RowLayout {
            Layout.fillWidth: true
            spacing: 12
            Rectangle {
                Layout.preferredWidth: 34
                Layout.preferredHeight: 34
                radius: 17
                color: root.connected ? Theme.accent : Theme.fillControl
                CFVI { anchors.centerIn: parent; icon: root.signalIcon(); size: 18; color: root.connected ? Theme.onAccent : Theme.textSecondary }
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2
                CFText {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                    text: root.unavailable ? "Wi-Fi unavailable" : !root.radioOn ? "Wi-Fi is off"
                        : root.connected ? root.info.ssid || "Connected network" : "Not connected"
                    font.pixelSize: 15
                    font.weight: Font.DemiBold
                    color: Theme.textPrimary
                }
                CFText {
                    Layout.fillWidth: true
                    text: root.connected ? "Connected" + (root.info.signal ? "  ·  signal " + root.info.signal + " %" : "")
                        : root.info.ethernet ? "Wired connection on " + root.info.ethernet : ""
                    visible: text.length > 0
                    font.pixelSize: 12
                    gray: true
                }
            }
            NetworkPanelButton { bluetooth: false; primary: true }
        }
        ConfigSwitch {
            text: "Wi-Fi"
            checked: !root.unavailable && root.radioOn
            enabled: !root.unavailable && !power.running && !root.expected
            description: power.running || root.expected ? "Changing Wi-Fi power…"
                : root.unavailable || root.powerError || "Join or forget networks in the Wi-Fi panel."
            onToggled: function(value) {
                root.powerError = ""
                root.expected = value ? "enabled" : "disabled"
                power.running = true
            }
        }
    }

    ContentSection {
        title: "Connection"
        visible: root.connected
        InfoRow { label: "Network"; value: root.info.ssid || "" }
        InfoRow { label: "Security"; value: root.info.security === "" ? "Open" : root.info.security || "Unknown" }
        InfoRow { label: "Frequency"; value: root.info.freq || "" }
        InfoRow { label: "Interface"; value: root.info.device || "" }
        InfoRow { label: "IPv4 address"; value: (root.info.ip || "").split("/")[0] }
        InfoRow { label: "Router"; value: root.info.gateway || "" }
    }

    ContentSection {
        title: "Wired"
        visible: (root.info.ethernet || "") !== ""
        InfoRow { label: "Ethernet"; value: "Connected on " + (root.info.ethernet || "") }
    }
}
