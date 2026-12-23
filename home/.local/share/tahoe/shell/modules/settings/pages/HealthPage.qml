// SPDX-License-Identifier: GPL-3.0-or-later
// Part of tahoe-shell settings (new file, 2026-12-23): runs tahoe-doctor and shows its report.
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.components
import qs.modules.settings.widgets

ContentPage {
    id: root

    readonly property string doctor: SettingsLauncher.binDir + "/tahoe-doctor"
    property string output: ""
    property string lastRun: ""
    property bool repaired: false
    readonly property bool busy: _check.running || _repair.running

    Cmd {
        id: _check
        command: [root.doctor, "--no-repair"]
        onDone: { root.output = text; root.repaired = false; root.lastRun = Qt.formatTime(new Date(), "hh:mm:ss") }
    }
    Cmd {
        id: _repair
        auto: false
        command: [root.doctor]
        onDone: { root.output = text; root.repaired = true; root.lastRun = Qt.formatTime(new Date(), "hh:mm:ss") }
    }

    readonly property var checks: {
        var out = []
        var lines = root.output.split("\n")
        for (var i = 0; i < lines.length; i++) {
            var m = /^(ok|FAIL|fixed|skip)\s+(.*)$/.exec(lines[i])
            if (m) out.push({ status: m[1], text: m[2] })
        }
        return out
    }
    readonly property int failCount: root.checks.filter(function(c) { return c.status === "FAIL" }).length
    readonly property int fixedCount: root.checks.filter(function(c) { return c.status === "fixed" }).length

    ContentSection {
        SettingRow {
            text: root.busy ? "Checking…"
                : root.checks.length === 0 ? "tahoe-doctor printed nothing"
                : root.failCount === 0 ? "All " + root.checks.length + " checks passed" + (root.fixedCount > 0 ? " (" + root.fixedCount + " repaired)" : "")
                : root.failCount + (root.failCount === 1 ? " check failed" : " checks failed")
            description: root.lastRun !== "" ? (root.repaired ? "tahoe-doctor" : "tahoe-doctor --no-repair") + " at " + root.lastRun : ""
            SButton { text: "Check again"; enabled: !root.busy; onClicked: _check.run() }
            SButton { text: "Repair"; primary: true; enabled: !root.busy; onClicked: _repair.run() }
        }
        Note { text: "Repair runs tahoe-doctor, which puts back a missing tahoe-shell autostart line and restarts tahoe-shell if it is not answering. Everything else is only reported." }
    }

    ContentSection {
        title: "Checks"
        visible: root.checks.length > 0

        Repeater {
            model: root.checks
            RowLayout {
                id: _line
                required property var modelData
                Layout.fillWidth: true
                spacing: 10
                Rectangle {
                    Layout.alignment: Qt.AlignTop
                    Layout.preferredWidth: 44
                    Layout.preferredHeight: 18
                    radius: 9
                    color: _line.modelData.status === "FAIL" ? "#ff453a"
                         : _line.modelData.status === "ok" ? "#30d158"
                         : _line.modelData.status === "fixed" ? "#0a84ff" : Theme.fillControl
                    CFText {
                        anchors.centerIn: parent
                        text: _line.modelData.status
                        font.pixelSize: 10
                        font.weight: Font.Bold
                        color: _line.modelData.status === "skip" ? Theme.textSecondary : "#ffffff"
                    }
                }
                CFText {
                    Layout.fillWidth: true
                    text: _line.modelData.text
                    font.pixelSize: 13
                    color: Theme.textPrimary
                    wrapMode: Text.WordWrap
                }
            }
        }
    }
}
