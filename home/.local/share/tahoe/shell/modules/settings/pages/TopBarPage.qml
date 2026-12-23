// SPDX-License-Identifier: GPL-3.0-or-later
// Derived from lickintosh src/ui/settings/pages/TopBarPage.qml (GPL-3.0-or-later), modified 2026-12-23 for tahoe-shell.
// The bar is Omarchy's: the controls run `omarchy bar ...`.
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
        command: ["bash", "-c", "omarchy bar position; omarchy bar background; if test -f ~/.local/state/omarchy/toggles/bar-off; then echo hidden; else echo visible; fi"]
        rereadDelay: 900
    }
    readonly property string position:   _state.lines.length > 0 ? _state.lines[0] : ""
    readonly property string bgMode: _state.lines.length > 1 ? _state.lines[1] : ""

    readonly property string visibilityState: _state.lines[2] || ""
    Timer { interval: 3000; repeat: true; running: root.visible; onTriggered: _state.run() }

    ContentSection {
        title: "Menu bar"

        SettingRow {
            text: "Position on screen"
            description: root.position === "left" || root.position === "right"
                ? "The bar is on the " + root.position + ". Choose Top to fit the app menus."
                : "Tahoe uses a horizontal menu bar. The default position is Top."
            Segmented {
                model: [{ id: "top", label: "Top" }, { id: "bottom", label: "Bottom" }]
                current: root.position
                onPicked: function(id) { _state.act(["omarchy", "bar", "position", id]) }
            }
        }
        SettingRow {
            text: "Background"
            Segmented {
                model: [{ id: "opaque", label: "Opaque" }, { id: "glassy", label: "Glassy" }, { id: "none", label: "None" }]
                current: root.bgMode
                onPicked: function(id) { _state.act(["omarchy", "bar", "background", id]) }
            }
        }
        SettingRow {
            text: "Menu bar visibility"
            description: root.visibilityState === "hidden" ? "Hidden" : root.visibilityState === "visible" ? "Visible" : "Checking…"
            SButton {
                enabled: root.visibilityState !== ""
                text: root.visibilityState === "hidden" ? "Show bar" : "Hide bar"
                // Omarchy toggles the bar-off flag, so "off" makes the bar visible.
                onClicked: _state.act(["omarchy", "toggle", "bar", root.visibilityState === "hidden" ? "off" : "on"])
            }
        }
        Note { text: "Widgets on the bar are laid out in ~/.config/omarchy/shell.json (omarchy bar put / move / set)." }
    }
}
