// SPDX-License-Identifier: GPL-3.0-or-later
// Derived from lickintosh src/ui/settings/pages/MonitorsPage.qml (GPL-3.0-or-later), modified 2026-12-23 for tahoe-shell.
// A read-only summary (MonitorState only reads). The layout editor that wrote
// monitors.lua was removed; changes go through Omarchy's commands and panel.
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as Controls
import Quickshell.Io
import Quickshell
import qs.services
import qs.components
import qs.modules.settings.widgets

ContentPage {
    id: root

    property string message: ""
    function act(argv) {
        if (change.running) return
        message = ""
        change.command = ["timeout", "15"].concat(argv)
        change.running = true
    }
    Process {
        id: change
        stderr: StdioCollector { id: errors }
        stdout: StdioCollector { id: reply }
        onExited: function(code) {
            if (code !== 0) root.message = errors.text.trim() || "Could not apply display settings. Refresh and try again."
            else if (reply.text.trim() === "unknown") root.message = "The Omarchy display panel is disabled."
            refreshDelay.restart()
        }
    }
    Timer { id: refreshDelay; interval: 450; onTriggered: MonitorState.refresh() }
    Component.onCompleted: MonitorState.refresh()

    readonly property var rotations: ["0°", "90°", "180°", "270°"]

    ContentSection {
        SettingRow {
            text: MonitorState.monitors.length + (MonitorState.monitors.length === 1 ? " display" : " displays") + ", " + MonitorState.activeCount + " active"
            description: "Brightness, mirroring and the laptop display are in Omarchy's display panel."
            SButton { text: "Refresh"; enabled: !MonitorState.loading; onClicked: { root.message = ""; MonitorState.refresh() } }
            SButton { text: "Open display panel"; primary: true; onClicked: root.act(["omarchy-shell", "shell", "summon", "omarchy.monitor", "{}"]) }
        }
        Note {
            visible: text !== ""
            text: change.running ? "Applying display settings…" : root.message || MonitorState.error
        }
    }

    Repeater {
        model: MonitorState.monitors

        ContentSection {
            id: _mon
            required property var modelData
            readonly property bool off: modelData.disabled === true
            readonly property var modes: (modelData.availableModes || []).filter((mode, i, all) =>
                /^\d+x\d+@\d+(?:\.\d+)?Hz$/.test(mode) && all.indexOf(mode) === i)
            readonly property int activeMode: modes.findIndex(mode =>
                mode.startsWith(modelData.width + "x" + modelData.height + "@")
                && Math.abs(parseFloat(mode.split("@")[1]) - modelData.refreshRate) < 0.05)
            enabled: !change.running && !MonitorState.loading
            title: (modelData.name || "") + (modelData.description ? " — " + modelData.description : "")

            InfoRow { label: "Status"; value: _mon.off ? "Disabled" : (_mon.modelData.focused ? "Active, focused" : "Active") }
            InfoRow {
                label: "Current mode"
                value: _mon.modelData.width + " × " + _mon.modelData.height + " @ " + Number(_mon.modelData.refreshRate || 0).toFixed(2) + " Hz"
            }
            SettingRow {
                visible: !_mon.off && _mon.modes.length > 1
                text: "Resolution"
                description: "Choose a supported size and refresh rate."
                Controls.ComboBox {
                    font.family: Theme.fontFamily
                    font.pixelSize: 13
                    palette.button: Theme.panel
                    palette.buttonText: Theme.textPrimary
                    palette.text: Theme.textPrimary
                    palette.base: Theme.window
                    palette.highlight: Theme.accent
                    palette.highlightedText: Theme.onAccent
                    id: modeChoice
                    implicitWidth: 188
                    model: _mon.modes
                    currentIndex: _mon.activeMode
                }
                SButton {
                    text: "Apply"
                    enabled: modeChoice.currentIndex >= 0 && modeChoice.currentIndex !== _mon.activeMode
                    onClicked: root.act(["omarchy", "hyprland", "monitor", "resolution", "--monitor",
                                        _mon.modelData.name, modeChoice.currentText.replace(/Hz$/, "")])
                }
            }
            InfoRow { visible: !_mon.off; label: "Position"; value: _mon.modelData.x + ", " + _mon.modelData.y }
            InfoRow { visible: !_mon.off; label: "Rotation"; value: root.rotations[_mon.modelData.transform % 4] || "0°" }
            SettingRow {
                visible: !_mon.off
                text: "Scaling"
                description: "Omarchy remembers the scale for this display across logins."
                SButton { text: "−"; onClicked: root.act(["omarchy", "hyprland", "monitor", "scaling", "--monitor", _mon.modelData.name, "down"]) }
                CFText { text: Number(_mon.modelData.scale || 1).toFixed(2) + "×"; font.pixelSize: 13; gray: true }
                SButton { text: "+"; onClicked: root.act(["omarchy", "hyprland", "monitor", "scaling", "--monitor", _mon.modelData.name, "up"]) }
            }
        }
    }

    ContentSection {
        title: "Night light"
        visible: NightShift.available
        ConfigSwitch {
            text: "Night light"
            description: "Warmer colours, through “omarchy toggle nightlight”."
            checked: NightShift.enabled
            onToggled: function(v) { if (v !== NightShift.enabled) NightShift.toggle() }
        }
    }

    Note { text: "Resolution changes may adjust scaling to keep pixels aligned. Use the display panel for rotation and layout." }
}
