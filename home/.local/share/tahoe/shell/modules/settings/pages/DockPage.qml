// SPDX-License-Identifier: GPL-3.0-or-later
// Derived from lickintosh src/ui/settings/pages/DockPage.qml (GPL-3.0-or-later), modified 2026-12-23 for tahoe-shell.
// The dock is Omarchy's (here a clone reading the same shell.json `dock`
// section): every control runs `omarchy dock ...`.
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.components
import qs.modules.settings.widgets

ContentPage {
    id: root

    Cmd {
        id: _state
        command: ["bash", "-c", "omarchy dock position; omarchy dock visibility; omarchy dock background; omarchy dock pinned"]
        rereadDelay: 900
    }
    readonly property string position:   _state.lines.length > 0 ? _state.lines[0] : ""
    readonly property string visibility: _state.lines.length > 1 ? _state.lines[1] : ""
    readonly property string bgMode: _state.lines.length > 2 ? _state.lines[2] : ""
    readonly property var pinned: _state.lines.slice(3).filter(function(l) { return l.length > 0 })

    ContentSection {
        title: "Dock"

        SettingRow {
            text: "Position on screen"
            Segmented {
                model: [{ id: "left", label: "Left" }, { id: "bottom", label: "Bottom" }, { id: "right", label: "Right" }, { id: "top", label: "Top" }]
                current: root.position
                onPicked: function(id) { _state.act(["omarchy", "dock", "position", id]) }
            }
        }
        SettingRow {
            text: "Show the dock"
            description: "Always keeps the dock visible when you maximize a window. Fullscreen apps can still cover it."
            Segmented {
                model: [{ id: "always", label: "Always" }, { id: "first-app", label: "Until a window" }, { id: "hidden", label: "Auto-hide" }, { id: "off", label: "Off" }]
                current: root.visibility
                onPicked: function(id) { _state.act(["omarchy", "dock", "visibility", id]) }
            }
        }
        SettingRow {
            text: "Background"
            description: "A glassy shelf behind the icons."
            Segmented {
                model: [{ id: "auto", label: "Auto" }, { id: "glassy", label: "Glassy" }, { id: "none", label: "None" }]
                current: root.bgMode
                onPicked: function(id) { _state.act(["omarchy", "dock", "background", id]) }
            }
        }
    }

    ContentSection {
        title: "Pinned apps"

        Repeater {
            model: root.pinned
            RowLayout {
                id: _pin
                required property string modelData
                // DesktopEntries fills in a moment after start; reading the list
                // makes this look the entry up again once it has.
                readonly property var entry: DesktopEntries.applications.values.length >= 0 ? DesktopEntries.byId(modelData) : null
                Layout.fillWidth: true
                spacing: 10
                Image {
                    Layout.preferredWidth: 24
                    Layout.preferredHeight: 24
                    sourceSize.width: 48
                    sourceSize.height: 48
                    source: _pin.entry && _pin.entry.icon ? Quickshell.iconPath(_pin.entry.icon, "application-x-executable") : Quickshell.iconPath("application-x-executable")
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    CFText { Layout.fillWidth: true; elide: Text.ElideRight; text: _pin.entry ? _pin.entry.name : _pin.modelData; font.pixelSize: 14; color: Theme.textPrimary }
                    CFText { text: _pin.modelData + (_pin.entry ? "" : " · not installed"); font.pixelSize: 11; gray: true }
                }
                SButton { text: "Unpin"; onClicked: _state.act(["omarchy", "dock", "unpin", _pin.modelData]) }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 28
                radius: 7
                color: Theme.fillControl
                border.width: 1
                border.color: Theme.controlRim
                TextInput {
                    id: _pinField
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 10
                    verticalAlignment: TextInput.AlignVCenter
                    color: Theme.textPrimary
                    font.family: Theme.fontFamily
                    font.pixelSize: 13
                    clip: true
                    selectByMouse: true
                    onAccepted: _pinBtn.clicked()
                    CFText {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: _pinField.text.length === 0
                        text: "Installed desktop entry ID"
                        font.pixelSize: 13
                        gray: true
                    }
                }
            }
            SButton {
                id: _pinBtn
                text: "Pin"
                enabled: _pinField.text.trim().length > 0
                onClicked: {
                    _state.act(["omarchy", "dock", "pin", _pinField.text.trim()])
                    _pinField.text = ""
                }
            }
        }
        Note { text: "The desktop id is the name of the app's .desktop file. Apps can also be pinned from the dock's own app grid." }
    }
}
