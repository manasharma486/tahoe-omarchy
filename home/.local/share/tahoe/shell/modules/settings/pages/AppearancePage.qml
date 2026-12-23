// SPDX-License-Identifier: GPL-3.0-or-later
// Derived from lickintosh src/ui/settings/pages/AppearancePage.qml (GPL-3.0-or-later), modified 2026-12-23 for tahoe-shell.
// Rewritten around Omarchy: light/dark and the accent belong to the Omarchy
// theme (omarchy theme set); only the tahoe-shell panel style is ours. The
// blur presets, water glass and compositor options were removed.
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.components
import qs.modules.settings.widgets

ContentPage {
    id: root

    // "Display Name<TAB>folder" per line.
    Cmd {
        id: _themes
        command: ["bash", "-c", "paste <(omarchy theme list) <(omarchy theme list --folders)"]
    }
    Cmd {
        id: _current
        command: ["bash", "-c", "cat \"$HOME/.local/state/omarchy/current/theme.name\" 2>/dev/null"]
        rereadDelay: 2500
    }
    property string _pending: ""
    Connections {
        target: Theme
        function onOmarchyGenerationChanged() { _current.run(); root._pending = "" }
    }

    readonly property var themeList: {
        var out = []
        for (var i = 0; i < _themes.lines.length; i++) {
            var p = _themes.lines[i].split("\t")
            if (p.length >= 2 && p[0].length > 0) out.push({ name: p[0], folder: p[1] })
        }
        return out
    }
    readonly property bool hasTahoePair: themeList.some(t => t.folder === "tahoe")
        && themeList.some(t => t.folder === "tahoe-light")
    function selectTheme(folder) {
        if (_pending || folder === _current.text) return
        _pending = folder
        _pendingReset.restart()
        _current.act(["omarchy", "theme", "set", folder])
    }
    readonly property string currentName: {
        for (var i = 0; i < root.themeList.length; i++)
            if (root.themeList[i].folder === _current.text) return root.themeList[i].name
        return _current.text
    }

    ContentSection {
        title: "Omarchy theme"

        SettingRow {
            visible: root.hasTahoePair
            text: "Tahoe appearance"
            description: "Apply the desktop and app colours together."
            Segmented {
                enabled: !root._pending
                current: root._pending || _current.text
                model: [{ id: "tahoe", label: "Dark" }, { id: "tahoe-light", label: "Light" }]
                onPicked: id => root.selectTheme(id)
            }
        }
        InfoRow { label: "Current theme"; value: root.currentName }
        InfoRow { label: "Mode"; value: Theme.omarchyMode === "light" ? "Light" : "Dark" }
        SettingRow {
            text: "Accent"
            description: "From the theme's colors.toml."
            Rectangle { width: 18; height: 18; radius: 9; color: Theme.omarchyColor("accent", "#1c7aff"); border.width: 1; border.color: Theme.controlRim }
        }

        Flow {
            Layout.fillWidth: true
            spacing: 8
            Repeater {
                model: root.hasTahoePair ? root.themeList.filter(t => t.folder !== "tahoe" && t.folder !== "tahoe-light") : root.themeList
                Rectangle {
                    id: _chip
                    required property var modelData
                    readonly property bool active: modelData.folder === _current.text
                    readonly property bool pending: modelData.folder === root._pending
                    width: _chipText.implicitWidth + 24
                    height: 30
                    radius: 15
                    color: active ? Theme.accent : (_chipMouse.containsMouse ? Theme.fillHover : Theme.fillControl)
                    border.width: active ? 0 : 1
                    border.color: Theme.controlRim
                    opacity: root._pending !== "" && !pending ? 0.5 : 1
                    CFText {
                        id: _chipText
                        anchors.centerIn: parent
                        text: _chip.modelData.name + (_chip.pending ? " …" : "")
                        font.pixelSize: 12
                        color: _chip.active ? Theme.onAccent : Theme.textPrimary
                    }
                    MouseArea {
                        id: _chipMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        enabled: root._pending === "" && !_chip.active
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.selectTheme(_chip.modelData.folder)
                    }
                }
            }
        }
        Timer { id: _pendingReset; interval: 8000; onTriggered: { root._pending = ""; _current.run() } }

        RowLayout {
            spacing: 8
            SButton { text: "Open theme switcher…"; onClicked: Quickshell.execDetached(["omarchy", "theme", "switcher"]) }
        }
        Note { text: "Light or dark, the accent and every app's colours follow the Omarchy theme. Picking a theme runs “omarchy theme set”." }
    }

    ContentSection {
        title: "Tahoe panels"

        SettingRow {
            text: "Panel style"
            description: Theme.omarchyMode === "light"
                ? "The current theme is light, so panels use the light palette."
                : "Used by the notch, widgets, switcher and notification centre while the theme is dark."
            Segmented {
                enabled: Theme.omarchyMode !== "light"
                model: [{ id: "glass", label: "Glass" }, { id: "dark", label: "Dark" }]
                current: ShellConfig.options.appearance.darkStyle === "dark" ? "dark" : "glass"
                onPicked: function(id) { ShellConfig.options.appearance.darkStyle = id }
            }
        }

        SettingRow {
            text: "Accent colour"
            description: ShellConfig.options.appearance.accentOverride === "" ? "Following the Omarchy theme." : "Overridden for tahoe-shell only."
            Repeater {
                model: ["", "#0a84ff", "#bf5af2", "#ff375f", "#ff453a", "#ff9f0a", "#ffd60a", "#30d158", "#8e8e93"]
                Rectangle {
                    id: _sw
                    required property string modelData
                    readonly property bool active: ShellConfig.options.appearance.accentOverride.toLowerCase() === modelData
                    width: 20; height: 20; radius: 10
                    color: modelData === "" ? Theme.omarchyColor("accent", "#1c7aff") : modelData
                    border.width: active ? 2 : 1
                    border.color: active ? Theme.textPrimary : Theme.controlRim
                    CFText {
                        anchors.centerIn: parent
                        visible: _sw.modelData === ""
                        text: "A"
                        font.pixelSize: 10
                        font.weight: Font.Bold
                        color: "#ffffff"
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: ShellConfig.options.appearance.accentOverride = _sw.modelData
                    }
                }
            }
        }
        Note { text: "“A” follows the theme's accent." }

        ConfigSlider {
            text: "Panel tint"
            value: ShellConfig.options.appearance.blurSurfaceAlpha
            from: 0.05
            to: 0.8
            decimals: 2
            onMoved: function(v) { ShellConfig.options.appearance.blurSurfaceAlpha = Math.round(v * 100) / 100 }
        }
        Note { text: "How strongly glass panels are tinted over the blurred desktop." }

        ConfigSwitch {
            text: "Reduce motion"
            description: "Turns off tahoe-shell's animations."
            checked: ShellConfig.options.appearance.reduceMotion
            onToggled: function(v) { ShellConfig.options.appearance.reduceMotion = v }
        }
    }
}
