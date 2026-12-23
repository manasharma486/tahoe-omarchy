// SPDX-License-Identifier: GPL-3.0-or-later
// Derived from lickintosh src/ui/settings/pages/BatteryPage.qml (GPL-3.0-or-later), modified 2026-12-23 for tahoe-shell.
// Battery state comes from UPower, the history from BatteryHistoryState, and
// the power profile is set through `omarchy powerprofiles set`. lickintosh's
// own low-power rule and the per-process energy list were removed.
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.UPower
import qs.services
import qs.components
import qs.modules.settings.widgets

ContentPage {
    id: root

    readonly property var bat: UPower.displayDevice
    readonly property bool hasBattery: root.bat !== null && root.bat.ready && root.bat.isLaptopBattery
    property string historyRange: "24h"
    readonly property var history: root.historyRange === "24h" ? BatteryHistoryState.last24h : BatteryHistoryState.last10days

    function duration(s) {
        if (!s || s <= 0) return ""
        var h = Math.floor(s / 3600), m = Math.round((s % 3600) / 60)
        return h > 0 ? h + " h " + m + " min" : m + " min"
    }

    // Line 1: active profile. Then "ac=<saved>", "battery=<saved>", then the available ones.
    Cmd {
        id: _pp
        command: ["bash", "-c",
            "command -v powerprofilesctl >/dev/null && powerprofilesctl get 2>/dev/null || exit 0; d=\"${XDG_STATE_HOME:-$HOME/.local/state}/omarchy/powerprofiles\"; " +
            "echo ac=$(cat \"$d/ac\" 2>/dev/null); echo battery=$(cat \"$d/battery\" 2>/dev/null); omarchy powerprofiles list"]
        rereadDelay: 900
    }
    readonly property string activeProfile: _pp.lines.length > 0 ? _pp.lines[0] : ""
    readonly property string savedAc: _pp.lines.length > 1 ? _pp.lines[1].replace("ac=", "") : ""
    readonly property string savedBattery: _pp.lines.length > 2 ? _pp.lines[2].replace("battery=", "") : ""
    readonly property var profiles: {
        var names = { "power-saver": "Low power", "balanced": "Balanced", "performance": "Performance" }
        var out = []
        for (var i = 3; i < _pp.lines.length; i++) {
            var id = _pp.lines[i].trim()
            if (id.length > 0) out.push({ id: id, label: names[id] || id })
        }
        return out
    }
    Connections {
        target: UPower
        function onOnBatteryChanged() { _pp.run() }
    }

    ContentSection {
        visible: root.hasBattery
        InfoRow { label: "Charge"; value: root.hasBattery ? Math.round(root.bat.percentage * 100) + " %" : "" }
        InfoRow {
            label: "State"
            value: {
                if (!root.hasBattery) return ""
                var s = UPowerDeviceState.toString(root.bat.state)
                var t = UPower.onBattery ? root.duration(root.bat.timeToEmpty) : root.duration(root.bat.timeToFull)
                return s + (t !== "" ? "  ·  " + t + (UPower.onBattery ? " left" : " until full") : "")
            }
        }
        InfoRow {
            label: "Battery health"
            value: root.hasBattery && root.bat.healthSupported ? Math.round(root.bat.healthPercentage) + " % of design capacity" : "Not reported"
        }
        InfoRow { label: "Power source"; value: UPower.onBattery ? "Battery" : "Power adapter" }
    }
    ContentSection {
        visible: !root.hasBattery
        Note { text: "No battery found on this machine." }
    }

    ContentSection {
        title: "Power profile"
        visible: root.profiles.length > 0

        SettingRow {
            text: UPower.onBattery ? "On battery" : "On power adapter"
            description: "Applied now and remembered for this power source (omarchy powerprofiles set)."
            Segmented {
                model: root.profiles
                current: root.activeProfile
                onPicked: function(id) { _pp.act(["omarchy", "powerprofiles", "set", "autodetect", id]) }
            }
        }
        InfoRow { label: "Remembered for power adapter"; value: root.savedAc || "Omarchy default" }
        InfoRow { label: "Remembered for battery"; value: root.savedBattery || "Omarchy default" }
    }

    ContentSection {
        title: "History"
        visible: root.hasBattery

        Segmented {
            model: [{ id: "24h", label: "Last 24 hours" }, { id: "10days", label: "Last 10 days" }]
            current: root.historyRange
            onPicked: function(id) { root.historyRange = id }
        }

        Canvas {
            id: _chart
            Layout.fillWidth: true
            Layout.preferredHeight: 140
            visible: root.history.length > 1
            property var entries: root.history
            property color line: "#34c759"
            onEntriesChanged: requestPaint()
            onWidthChanged: requestPaint()
            onPaint: {
                var ctx = getContext("2d")
                ctx.reset()
                var e = _chart.entries
                if (!e || e.length < 2) return
                var t0 = e[0].timestamp, t1 = e[e.length - 1].timestamp
                var span = Math.max(1, t1 - t0)
                ctx.beginPath()
                for (var i = 0; i < e.length; i++) {
                    var x = (e[i].timestamp - t0) / span * width
                    var y = height - 2 - (e[i].percent / 100) * (height - 4)
                    if (i === 0) ctx.moveTo(x, y); else ctx.lineTo(x, y)
                }
                ctx.strokeStyle = _chart.line
                ctx.lineWidth = 2
                ctx.stroke()
                ctx.lineTo(width, height)
                ctx.lineTo(0, height)
                ctx.closePath()
                ctx.fillStyle = Qt.rgba(_chart.line.r, _chart.line.g, _chart.line.b, 0.22)
                ctx.fill()
            }
        }
        RowLayout {
            Layout.fillWidth: true
            visible: root.history.length > 1
            CFText {
                text: root.history.length > 0 ? Qt.formatDateTime(new Date(root.history[0].timestamp * 1000), root.historyRange === "24h" ? "hh:mm" : "d MMM hh:mm") : ""
                font.pixelSize: 10
                gray: true
            }
            Item { Layout.fillWidth: true }
            CFText { text: "Battery level, 0–100 %"; font.pixelSize: 10; gray: true }
            Item { Layout.fillWidth: true }
            CFText { text: "now"; font.pixelSize: 10; gray: true }
        }
        Note {
            visible: root.history.length <= 1
            text: "Not enough data yet. A sample is taken every ten minutes while this window, or a tahoe-shell widget that shows the battery history, is running."
        }
    }
}
