// SPDX-License-Identifier: GPL-3.0-or-later
// Derived from lickintosh src/ui/settings/pages/GeneralPage.qml (GPL-3.0-or-later), modified 2026-12-23 for tahoe-shell.
// Reduced to an About page for an Omarchy machine. The installer/update hooks,
// login items, date and time switches and the language picker were removed:
// those belong to Omarchy (omarchy update, omarchy language, shell.json).
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.components
import qs.modules.settings.widgets

ContentPage {
    id: root

    property var info: ({})

    Cmd {
        command: ["bash", "-c", [
            "echo host=$(hostname 2>/dev/null || cat /etc/hostname)",
            "echo os=$(. /etc/os-release 2>/dev/null; echo \"$PRETTY_NAME\")",
            "echo omarchy=$(omarchy version 2>/dev/null)",
            "echo channel=$(omarchy version channel 2>/dev/null | tr '\\n' ' ')",
            "echo kernel=$(uname -r)",
            "echo hyprland=$(hyprctl version -j 2>/dev/null | jq -r '.version // .tag // empty')",
            "echo quickshell=$(qs --version 2>/dev/null | head -n1)",
            "echo model=$(cat /sys/devices/virtual/dmi/id/product_family /sys/devices/virtual/dmi/id/product_name 2>/dev/null | tr '\\n' ' ')",
            "echo cpu=$(grep -m1 'model name' /proc/cpuinfo | cut -d: -f2-)",
            "echo cores=$(nproc)",
            "echo gpu=$(lspci 2>/dev/null | grep -E 'VGA|3D|Display' | sed -E 's/^[^:]*:[^:]*: //' | paste -sd ';' | sed 's/;/; /g')",
            "echo memory=$(awk '/MemTotal/ { printf \"%.1f GB\", $2 / 1048576 }' /proc/meminfo)",
            "echo disk=$(df -h --output=used,size,pcent / | tail -n1 | awk '{ print $1 \" of \" $2 \" used (\" $3 \")\" }')",
            "echo uptime=$(uptime -p 2>/dev/null | sed 's/^up //')",
            "echo timezone=$(timedatectl show -p Timezone --value 2>/dev/null)",
            "echo language=$(omarchy language 2>/dev/null | head -n1)",
            "echo locale=${LC_ALL:-${LANG:-}}",
            "echo formats=$(omarchy region formats 2>/dev/null | head -n1)",
            "echo idle_screensaver=$(jq -r '.idle.screensaver // empty' \"$HOME/.config/omarchy/shell.json\" 2>/dev/null)",
            "echo idle_lock=$(jq -r '.idle.lock // empty' \"$HOME/.config/omarchy/shell.json\" 2>/dev/null)",
            "echo idle_state=$(omarchy toggle idle status 2>/dev/null | jq -r 'if .enabled then \"on\" else \"off\" end' 2>/dev/null)"
        ].join("; ")]
        onDone: {
            var out = {}
            for (var i = 0; i < lines.length; i++) {
                var k = lines[i].indexOf("=")
                if (k > 0) out[lines[i].substring(0, k)] = lines[i].substring(k + 1).trim()
            }
            root.info = out
        }
    }

    function secs(v) {
        var n = parseInt(v)
        if (isNaN(n) || n <= 0) return "Never"
        return n % 60 === 0 ? (n / 60) + " min" : n + " s"
    }

    ColumnLayout {
        Layout.fillWidth: true
        spacing: 6
        Image {
            Layout.alignment: Qt.AlignHCenter
            Layout.preferredWidth: 109
            Layout.preferredHeight: 90
            source: Qt.resolvedUrl(Quickshell.shellDir + "/assets/icons/imac.png")
            sourceSize.width: 290
            fillMode: Image.PreserveAspectFit
            smooth: true
        }
        CFText {
            Layout.alignment: Qt.AlignHCenter
            text: root.info.host || ""
            font.pixelSize: 20
            font.weight: Font.DemiBold
        }
        CFText {
            Layout.alignment: Qt.AlignHCenter
            text: (root.info.model || "").trim()
            font.pixelSize: 13
            gray: true
        }
    }

    ContentSection {
        title: "Software"
        InfoRow { label: "Operating system"; value: root.info.os || "" }
        InfoRow { label: "Omarchy"; value: (root.info.omarchy || "") + (root.info.channel ? "  (" + root.info.channel.trim() + ")" : "") }
        InfoRow { label: "Kernel"; value: root.info.kernel || "" }
        InfoRow { label: "Hyprland"; value: root.info.hyprland || "" }
        InfoRow { label: "Quickshell"; value: root.info.quickshell || "" }
        InfoRow { label: "Uptime"; value: root.info.uptime || "" }
        SettingRow {
            text: "Software update"
            description: "Opens a terminal running “omarchy update”."
            SButton {
                text: "Update…"
                onClicked: Quickshell.execDetached(["omarchy", "launch", "floating", "terminal", "with", "presentation", "omarchy update"])
            }
        }
    }

    ContentSection {
        title: "Hardware"
        InfoRow { label: "Processor"; value: (root.info.cpu || "") + (root.info.cores ? "  ·  " + root.info.cores + " threads" : "") }
        InfoRow { label: "Graphics"; value: root.info.gpu || "" }
        InfoRow { label: "Memory"; value: root.info.memory || "" }
        InfoRow { label: "Startup disk"; value: root.info.disk || "" }
    }

    ContentSection {
        title: "Language & region"
        InfoRow { label: "Omarchy language"; value: root.info.language || "" }
        InfoRow { label: "Locale"; value: root.info.locale || "" }
        InfoRow { label: "Date and number formats"; value: root.info.formats || "" }
        InfoRow { label: "Time zone"; value: root.info.timezone || "" }
        Note { text: "Read-only here. Change the language with “omarchy language <code>” (“omarchy language list” shows the codes) and the formats with “omarchy region formats <code>” or “omarchy menu region”." }
    }

    ContentSection {
        title: "Idle & lock"
        InfoRow { label: "Screensaver after"; value: root.secs(root.info.idle_screensaver) }
        InfoRow { label: "Lock after"; value: root.secs(root.info.idle_lock) }
        InfoRow { label: "Idle"; value: root.info.idle_state === "on" ? "Allowed" : (root.info.idle_state === "off" ? "Staying awake" : "") }
        Note { text: "Omarchy owns the lock screen. The timeouts are idle.screensaver and idle.lock (seconds) in ~/.config/omarchy/shell.json; “omarchy toggle idle” keeps the machine awake." }
    }
}
