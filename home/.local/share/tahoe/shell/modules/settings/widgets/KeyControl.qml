// SPDX-License-Identifier: GPL-3.0-or-later
// Part of tahoe-shell settings (new file, 2026-12-23).
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.components
import qs.services
import qs.modules.settings.widgets

// One control for one ShellConfig key, chosen from the value's type:
// bool -> switch, number with a range -> slider, string with options ->
// segmented, anything else scalar -> a text field. `meta` is optional:
// { label, description, options: [{id,label}], from, to, decimals, suffix }.
Loader {
    id: root

    property var section: null      // the JsonObject, e.g. ShellConfig.options.notch
    property string key: ""
    property var meta: ({})

    readonly property var value: root.section ? root.section[root.key] : undefined
    readonly property string kind: typeof root.value
    readonly property string label: root.meta.label || root.humanize(root.key)
    readonly property string description: root.meta.description || ""

    function humanize(k) {
        var s = k.replace(/([a-z0-9])([A-Z])/g, "$1 $2").toLowerCase()
        return s.charAt(0).toUpperCase() + s.substring(1)
    }
    function write(v) { if (root.section) root.section[root.key] = v }

    Layout.fillWidth: true
    visible: status === Loader.Ready
    sourceComponent: root.kind === "boolean" ? _bool
        : root.kind === "number" ? (root.meta.to !== undefined ? _slider : _field)
        : root.kind === "string" ? (root.meta.options ? _choice : _field)
        : null

    Component {
        id: _bool
        ConfigSwitch {
            text: root.label
            description: root.description
            checked: root.value === true
            onToggled: function(v) { root.write(v) }
        }
    }
    Component {
        id: _slider
        ColumnLayout {
            spacing: 4
            ConfigSlider {
                text: root.label
                value: Number(root.value)
                from: root.meta.from || 0
                to: root.meta.to
                decimals: root.meta.decimals || 0
                valueSuffix: root.meta.suffix || ""
                onMoved: function(v) {
                    var p = Math.pow(10, root.meta.decimals || 0)
                    root.write(Math.round(v * p) / p)
                }
            }
            Note { text: root.description; visible: text.length > 0 }
        }
    }
    Component {
        id: _choice
        SettingRow {
            text: root.label
            description: root.description
            Segmented {
                model: root.meta.options
                current: String(root.value)
                onPicked: function(id) { root.write(id) }
            }
        }
    }
    Component {
        id: _field
        SettingRow {
            text: root.label
            description: root.description
            Rectangle {
                implicitWidth: root.kind === "number" ? 90 : 220
                implicitHeight: 28
                radius: 7
                color: Theme.fillControl
                border.width: 1
                border.color: _input.activeFocus ? Theme.accent : Theme.controlRim
                TextInput {
                    id: _input
                    anchors.fill: parent
                    anchors.leftMargin: 8
                    anchors.rightMargin: 8
                    verticalAlignment: TextInput.AlignVCenter
                    horizontalAlignment: root.kind === "number" ? TextInput.AlignRight : TextInput.AlignLeft
                    color: Theme.textPrimary
                    font.family: Theme.fontFamily
                    font.pixelSize: 13
                    clip: true
                    selectByMouse: true
                    text: String(root.value)
                    function commit() {
                        if (root.kind === "number") {
                            var n = Number(text)
                            if (text.trim() === "" || isNaN(n)) { text = String(root.value); return }
                            if (n !== root.value) root.write(n)
                        } else if (text !== root.value) root.write(text)
                        text = Qt.binding(function() { return String(root.value) })
                    }
                    onEditingFinished: commit()
                    CFText {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: _input.text.length === 0 && (root.meta.placeholder || "") !== ""
                        text: root.meta.placeholder || ""
                        font.pixelSize: 13
                        gray: true
                    }
                }
            }
        }
    }
}
