// SPDX-License-Identifier: GPL-3.0-or-later
// Part of tahoe-shell settings (new file, 2026-12-23): the options of the
// tahoe-shell modules. Each section lists the keys ShellConfig has for it.
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as Controls
import Quickshell
import qs.services
import qs.components
import qs.modules.settings.widgets

ContentPage {
    id: root
    signal weatherRequested()

    ContentSection {
        title: "Widget layout"
        SettingRow {
            text: "Desktop display"
            description: output.currentIndex < 0
                ? "Saved display disconnected. The layout will move back when it returns."
                : "Choose where desktop widgets and files appear."
            Controls.ComboBox {
                id: output
                implicitWidth: 184
                font.family: Theme.fontFamily
                font.pixelSize: 13
                palette.button: Theme.panel
                palette.buttonText: Theme.textPrimary
                palette.text: Theme.textPrimary
                palette.base: Theme.window
                palette.highlight: Theme.accent
                palette.highlightedText: Theme.onAccent
                textRole: "label"
                model: [{id: "", label: "First display"}]
                    .concat(Quickshell.screens.filter(s => s.name).map(s => ({id:s.name, label:s.name})))
                currentIndex: model.findIndex(item => item.id === ShellConfig.options.desktop.screen)
                displayText: currentIndex < 0 ? "First display" : currentText
                onActivated: index => ShellConfig.options.desktop.screen = model[index].id
            }
        }
        ConfigSwitch {
            text: "Lock widget layout"
            description: "Prevent adding, moving, resizing and removing widgets. You can still use their controls."
            checked: ShellConfig.options.desktop.lockWidgets
            enabled: ShellConfig.ready
            onToggled: value => ShellConfig.setWidgetLock(value)
        }
        Note {
            text: ShellConfig.writeFailed ? "Could not save the layout lock. Check the permissions on your Tahoe settings."
                : "Ctrl-click or Shift-click to select widgets. Drag to move them together. Group with Ctrl+G and ungroup with Ctrl+Shift+G. Right-click for more options."
        }
    }

    KeySection {
        title: "Modules"
        sectionName: "modules"
        known: ({
            notch:       { label: "Notch", description: "The pill at the top of the screen with media, timers and notifications." },
            desktop:     { label: "Desktop", description: "Desktop widgets and icons." },
            switcher:    { label: "Window switcher", description: "The Alt+Tab overlay." },
            notifcenter: { label: "Notification centre", description: "The panel listing Omarchy's notifications." },
            overview:    { label: "Window overview", description: "Show open windows with Super+Up. When off, Super+Up lists them in Spotlight." }
        })
        footnote: "With the switcher off, Alt+Tab cycles windows directly. With Notification Centre off, Super+N opens Omarchy history."
    }

    KeySection {
        title: "Window overview"
        sectionName: "overview"
        hidden: ["maxThumbnails", "workspaceSlots"]
        known: ({
            defaultView: { label: "Start in", options: [{ id: "windows", label: "All windows" }, { id: "groups", label: "App groups" }] },
            thumbnails: { label: "Show window previews", description: "Turn this off to show app icons instead of window contents." },
            liveThumbnails: { label: "Live preview of the selected window", description: "Keep the focused preview up to date while the overview is open." }
        })
    }

    KeySection {
        title: "Notch"
        sectionName: "notch"
        hidden: ["screen"]
        known: ({
            visible:           { label: "Show the notch" },
            showNotifications: { label: "Peek on new notifications", description: "Never while Do Not Disturb is on." },
            layer:             { label: "Layer", description: "Overlay stays above the bar and hides on fullscreen.",
                                 options: [{ id: "overlay", label: "Overlay" }, { id: "top", label: "Top" }] },
            barHeight:         { label: "Bar height", description: "Height of the bar the pill sits in; 0 uses what the monitor reserves at the top." }
        })
    }

    ContentSection {
        SettingRow {
            text: "Notch display"
            description: displayChoice.currentIndex < 0 ? "Saved display disconnected. The first display is used until it returns." : ""
            Controls.ComboBox {
                font.family: Theme.fontFamily
                font.pixelSize: 13
                palette.button: Theme.panel
                palette.buttonText: Theme.textPrimary
                palette.text: Theme.textPrimary
                palette.base: Theme.window
                palette.highlight: Theme.accent
                palette.highlightedText: Theme.onAccent
                id: displayChoice
                implicitWidth: 184
                textRole: "label"
                model: [{id:"all", label:"All displays"}, {id:"focused", label:"Focused display"}, {id:"primary", label:"First display"}]
                    .concat(Quickshell.screens.filter(s => s.name).map(s => ({id:s.name, label:s.name})))
                currentIndex: model.findIndex(item => item.id === ShellConfig.options.notch.screen)
                onActivated: index => ShellConfig.options.notch.screen = model[index].id
            }
        }
    }

    KeySection {
        title: "Desktop"
        sectionName: "desktop"
        hidden: ["lockWidgets", "screen"]
        known: ({
            showWidgets: { label: "Show widgets" },
            showIcons:   { label: "Show desktop icons", description: "Files in your desktop folder." },
            stacks:      { label: "Group desktop files into stacks" },
            stackBy:     { label: "Group stacks by", options: [{ id: "kind", label: "Kind" }, { id: "date", label: "Date" }] }
        })
    }

    KeySection {
        title: "Widgets"
        sectionName: "widgets"
        hidden: ["weatherCity", "weatherLocation", "weatherIpLocation"]
        known: ({
            imageDir: { label: "Pictures folder", description: "Where the image widget looks, besides ~/.config/omarchy/backgrounds.", placeholder: "~/Pictures" }
        })
    }
    ContentSection {
        SettingRow {
            text: "Weather location"
            description: ShellConfig.options.widgets.weatherCity || ShellConfig.options.widgets.weatherLocation
                || (ShellConfig.options.widgets.weatherIpLocation ? "Automatic by IP" : "No location set")
            SButton { text: "Weather settings"; onClicked: root.weatherRequested() }
        }
    }

    KeySection {
        title: "Window switcher"
        sectionName: "switcher"
        known: ({
            groupByApp: { label: "Group windows by app", description: "One icon per app, as on macOS, instead of one per window." },
            showDelay:  { label: "Delay before the overlay", description: "A quicker Alt+Tab tap switches without showing it.",
                          from: 0, to: 500, suffix: " ms" }
        })
    }

    KeySection {
        title: "Notification centre"
        sectionName: "notifcenter"
    }

    KeySection {
        title: "Spotlight"
        sectionName: "spotlight"
    }

    ContentSection {
        title: "Do Not Disturb"
        ConfigSwitch {
            text: "Do Not Disturb"
            description: "Omarchy's own setting; notifications are kept in its history."
            checked: NotifService.dndEnabled
            onToggled: function(v) { if (v !== NotifService.dndEnabled) NotifService.setDnd(v) }
        }
    }
}
