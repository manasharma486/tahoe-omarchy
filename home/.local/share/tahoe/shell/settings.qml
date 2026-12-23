//@ pragma AppId tahoe-settings
// SPDX-License-Identifier: GPL-3.0-or-later
// Derived from lickintosh src/settings.qml (GPL-3.0-or-later), modified 2026-12-23 for tahoe-shell.
//
// The settings app: its own process, started by `tahoe-shell settings [page]`.
// Versus lickintosh: the pages drive Omarchy's commands and the tahoe-shell
// ShellConfig; the AI, Control Center, Spotlight and Lock Screen pages are
// gone; the window has no drawn traffic lights (hyprbars draws the title bar);
// there is an IpcHandler so a second launch raises this window.
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.components
import qs.services
import qs.modules.settings.widgets
import qs.modules.settings.pages

FloatingWindow {
    id: root

    visible: true
    title: "System Settings"
    // Quickshell's output dimensions are already in logical pixels.
    readonly property var output: screen || Quickshell.screens[0] || null
    readonly property int fitWidth: Math.min(940, Math.max(300, output ? output.width - 24 : 940))
    readonly property int fitHeight: Math.min(660, Math.max(200, output ? output.height - 110 : 660))
    readonly property bool compact: width < 810
    readonly property bool narrow: width < 690
    implicitWidth: fitWidth
    implicitHeight: fitHeight
    minimumSize: Qt.size(Math.min(fitWidth, 420), Math.min(fitHeight, 280))
    // TAHOE_SETTINGS_FIXED=1 asks for a fixed size, which Hyprland floats
    // without a window rule (used for testing).
    maximumSize: Quickshell.env("TAHOE_SETTINGS_FIXED") === "1" ? Qt.size(fitWidth, fitHeight) : Qt.size(16384, 16384)
    color: Theme.window

    // `keywords` only feed the sidebar search.
    readonly property var sections: [
        { title: "", items: [
            { name: "Account",   icon: "user.svg", component: "AccountPage", keywords: "user avatar name" }
        ] },
        { title: "", items: [
            { name: "Wi-Fi",     icon: "wifi/wifi.svg",           component: "WifiPage",      keywords: "network internet" },
            { name: "Bluetooth", icon: "bluetooth/bluetooth.svg", component: "BluetoothPage", keywords: "devices pair" },
            { name: "Battery",   icon: "settings/battery.svg",    component: "BatteryPage",   keywords: "power profile energy" }
        ] },
        { title: "System", items: [
            { name: "General",          icon: "settings/general.svg",    component: "GeneralPage",      keywords: "about hostname version kernel hardware language region update idle lock" },
            { name: "Appearance",       icon: "settings/appearance.svg", component: "AppearancePage",   keywords: "theme dark light accent glass motion" },
            { name: "Desktop & Notch",  icon: "settings/notch.svg",      component: "DesktopNotchPage", keywords: "modules widgets lock layout group move icons stacks overview switcher notifications alt tab do not disturb" },
            { name: "Weather", icon: "weather/cloud-sun.svg", component: "WeatherPage", keywords: "location city coordinates forecast widgets" },
            { name: "Dock",             icon: "settings/dock.svg",       component: "DockPage",         keywords: "pinned apps position" },
            { name: "Menu Bar",         icon: "settings/menu bar.svg",   component: "TopBarPage",       keywords: "top bar position background" },
            { name: "Displays",         icon: "settings/display.svg",    component: "MonitorsPage",     keywords: "monitors scaling resolution night light" },
            { name: "Wallpaper",        icon: "settings/wallpaper.svg",  component: "WallpaperPage",    keywords: "background" }
        ] },
        { title: "", items: [
            { name: "Health",    icon: "settings/accessibility.svg", component: "HealthPage", keywords: "doctor repair check tahoe" }
        ] }
    ]

    readonly property var flatItems: {
        var out = []
        for (var g = 0; g < sections.length; g++)
            for (var i = 0; i < sections[g].items.length; i++)
                out.push(sections[g].items[i])
        return out
    }

    property int currentIndex: 4
    readonly property var currentItem: flatItems.length > 0 ? flatItems[currentIndex] : null

    property var _navHistory: [4]
    property int _navPos: 0
    readonly property bool canGoBack: _navPos > 0
    readonly property bool canGoForward: _navPos < _navHistory.length - 1

    // "AppearancePage", "appearance", "Desktop & Notch", "notch", "lickintosh
    // name" ... -> index, or -1.
    function indexOfPage(page) {
        var want = String(page || "").toLowerCase().replace(/page$/, "").replace(/[^a-z0-9]/g, "")
        if (want === "") return -1
        var alias = { topbar: "TopBarPage", menubar: "TopBarPage", monitors: "MonitorsPage", displays: "MonitorsPage",
                      about: "GeneralPage", notch: "DesktopNotchPage", desktop: "DesktopNotchPage", desktopnotch: "DesktopNotchPage",
                      wifi: "WifiPage", doctor: "HealthPage", theme: "AppearancePage", background: "WallpaperPage" }
        for (var i = 0; i < root.flatItems.length; i++) {
            var it = root.flatItems[i]
            if (it.component.toLowerCase().replace(/page$/, "") === want || it.component === alias[want]
                || it.name.toLowerCase().replace(/[^a-z0-9]/g, "") === want) return i
        }
        return -1
    }

    function navigateTo(index) {
        if (index < 0 || index === root.currentIndex) return
        var hist = root._navHistory.slice(0, root._navPos + 1)
        hist.push(index)
        root._navHistory = hist
        root._navPos = hist.length - 1
        root.currentIndex = index
    }
    function navigateBack() {
        if (!root.canGoBack) return
        root._navPos -= 1
        root.currentIndex = root._navHistory[root._navPos]
    }
    function navigateForward() {
        if (!root.canGoForward) return
        root._navPos += 1
        root.currentIndex = root._navHistory[root._navPos]
    }

    Component.onCompleted: {
        var i = root.indexOfPage(Quickshell.env("TAHOE_SETTINGS_PAGE"))
        if (i >= 0) { root.currentIndex = i; root._navHistory = [i] }
    }

    // The contract with ~/.local/bin/tahoe-shell: `settings open <page>` raises
    // the window that is already open instead of starting a second one.
    IpcHandler {
        target: "settings"
        function ping(): string { return "ok" }
        function open(page: string): string {
            var i = root.indexOfPage(page)
            if (i >= 0) root.navigateTo(i)
            root.visible = true
            _raise.running = true
            return page !== "" && i < 0 ? "unknown page" : "ok"
        }
        function page(): string { return root.currentItem ? root.currentItem.component : "" }
        function pages(): string { return root.flatItems.map(function(it) { return it.component }).join("\n") }
        function search(query: string): string { _searchField.text = query; return "ok" }
        // Read or write one scalar ShellConfig key, the way the pages do:
        // `settings get notch visible`, `settings set notch visible false`.
        function get(section: string, key: string): string {
            var o = ShellConfig.options[section]
            var v = o ? o[key] : undefined
            return v === undefined || typeof v === "object" || typeof v === "function" ? "unknown key" : String(v)
        }
        function set(section: string, key: string, value: string): string {
            var o = ShellConfig.options[section]
            var t = o ? typeof o[key] : "undefined"
            if (t === "boolean") o[key] = value === "true" || value === "1"
            else if (t === "number") { if (isNaN(Number(value))) return "not a number"; o[key] = Number(value) }
            else if (t === "string") o[key] = value
            else return "unknown key"
            return String(o[key])
        }
        function close(): string { Qt.quit(); return "ok" }
    }
    // Bring the window to the front (a dispatch, as DEV.md allows).
    Process {
        id: _raise
        command: ["hyprctl", "dispatch", 'hl.dsp.focus({ window = "pid:' + Quickshell.processId + '" })']
    }

    onNarrowChanged: if (narrow && _searchField) _searchField.clear()

    function matches(item, query) {
        var q = query.trim().toLowerCase()
        if (q.length === 0) return true
        return (item.name + " " + (item.keywords || "")).toLowerCase().indexOf(q) !== -1
    }

    RowLayout {
        anchors.fill: parent
        spacing: 0

        Rectangle {
            id: _sidebarRoot
            Layout.preferredWidth: root.narrow ? 64 : root.compact ? 174 : 240
            Layout.fillHeight: true
            Layout.margins: 12
            Layout.rightMargin: 0
            radius: 18
            color: Theme.panel
            border.color: Theme.panelRim
            border.width: 1
            clip: true

            property string searchQuery: ""

            ColumnLayout {
                anchors.fill: parent
                spacing: 0

                Rectangle {
                    Layout.fillWidth: true
                    visible: !root.narrow
                    Layout.preferredHeight: 34
                    Layout.margins: 12
                    radius: height / 2
                    color: Theme.fillSubtle

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        spacing: 6

                        CFVI { icon: "search.svg"; size: 13; gray: true }

                        TextInput {
                            id: _searchField
                            Layout.fillWidth: true
                            color: Theme.textPrimary
                            font.family: Theme.fontFamily
                            font.pixelSize: 13
                            clip: true
                            selectByMouse: true
                            onTextChanged: _sidebarRoot.searchQuery = text
                            Keys.onEscapePressed: text = ""
                            // Enter opens the first match.
                            onAccepted: {
                                for (var i = 0; i < root.flatItems.length; i++)
                                    if (root.matches(root.flatItems[i], text)) { root.navigateTo(i); break }
                            }

                            CFText {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "Search"
                                font.pixelSize: 13
                                gray: true
                                visible: _searchField.text.length === 0
                            }
                        }
                    }
                }

                ScrollView {
                    id: _sidebarScroll
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.bottomMargin: 8
                    clip: true
                    ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
                    ScrollBar.vertical.policy: ScrollBar.AlwaysOff

                    ColumnLayout {
                        width: _sidebarScroll.width - 24
                        x: 12
                        spacing: 4

                        Repeater {
                            model: root.sections

                            ColumnLayout {
                                id: _group
                                required property var modelData
                                required property int index
                                Layout.fillWidth: true
                                Layout.topMargin: _group.index > 0 && _sidebarRoot.searchQuery.trim() === "" ? 14 : 0
                                spacing: 2

                                readonly property bool _hasVisibleItems: {
                                    for (var i = 0; i < _group.modelData.items.length; i++)
                                        if (root.matches(_group.modelData.items[i], _sidebarRoot.searchQuery)) return true
                                    return false
                                }
                                visible: _hasVisibleItems

                                CFText {
                                    text: _group.modelData.title
                                    font.pixelSize: 11
                                    font.weight: Font.Bold
                                    gray: true
                                    visible: !root.narrow && _group.modelData.title.length > 0 && _sidebarRoot.searchQuery.trim() === ""
                                    Layout.leftMargin: 10
                                    Layout.bottomMargin: 4
                                }

                                Repeater {
                                    model: _group.modelData.items

                                    Rectangle {
                                        id: _row
                                        required property var modelData
                                        required property int index

                                        readonly property int _flatIndex: {
                                            var count = 0
                                            for (var g = 0; g < _group.index; g++) count += root.sections[g].items.length
                                            return count + _row.index
                                        }
                                        readonly property bool _selected: root.currentIndex === _row._flatIndex
                                        readonly property bool _matchesSearch: root.matches(_row.modelData, _sidebarRoot.searchQuery)

                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 36
                                        visible: _matchesSearch
                                        Accessible.name: _row.modelData.name
                                        ToolTip.visible: root.narrow && _mouse.containsMouse
                                        ToolTip.text: _row.modelData.name
                                        radius: 8
                                        color: _row._selected ? Theme.accent : (_mouse.containsMouse ? Theme.fillHover : "transparent")
                                        Behavior on color { ColorAnimation { duration: ShellConfig.options.appearance.reduceMotion ? 0 : 100 } }

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 8
                                            anchors.rightMargin: 8
                                            spacing: 8

                                            Item {
                                                Layout.preferredWidth: 24
                                                Layout.preferredHeight: 24
                                                CFVI {
                                                    anchors.centerIn: parent
                                                    icon: _row.modelData.icon
                                                    size: 22
                                                    colorized: false
                                                }
                                            }

                                            CFText {
                                                visible: !root.narrow
                                                text: _row.modelData.name
                                                font.pixelSize: 14
                                                color: _row._selected ? Theme.onAccent : Theme.textPrimary
                                                Layout.fillWidth: true
                                                elide: Text.ElideRight
                                            }
                                        }

                                        MouseArea {
                                            id: _mouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: root.navigateTo(_row._flatIndex)
                                        }
                                    }
                                }
                            }
                        }

                        CFText {
                            visible: {
                                for (var i = 0; i < root.flatItems.length; i++)
                                    if (root.matches(root.flatItems[i], _sidebarRoot.searchQuery)) return false
                                return true
                            }
                            text: "No results"
                            font.pixelSize: 13
                            gray: true
                            Layout.leftMargin: 10
                            Layout.topMargin: 6
                        }
                    }
                }
            }
        }

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            Item {
                anchors.fill: parent
                anchors.margins: root.compact ? 8 : 20
                anchors.bottomMargin: 8

                RowLayout {
                    id: _pageHeader
                    anchors.left: parent.left
                    anchors.right: parent.right
                    spacing: 12

                    Rectangle {
                        id: _navBg
                        Layout.preferredWidth: 76
                        Layout.preferredHeight: 32
                        radius: 16
                        color: Theme.fillControl
                        border.color: Theme.controlRim
                        border.width: 1

                        Row {
                            anchors.fill: parent

                            Item {
                                width: parent.width / 2
                                height: parent.height
                                opacity: root.canGoBack ? 1 : 0.4
                                CFVI { anchors.centerIn: parent; icon: "chevron-left-bold.svg"; size: 14 }
                                MouseArea {
                                    anchors.fill: parent
                                    enabled: root.canGoBack
                                    cursorShape: root.canGoBack ? Qt.PointingHandCursor : Qt.ArrowCursor
                                    onClicked: root.navigateBack()
                                }
                            }
                            Rectangle {
                                width: 1
                                height: 18
                                anchors.verticalCenter: parent.verticalCenter
                                color: Theme.separator
                            }
                            Item {
                                width: parent.width / 2 - 1
                                height: parent.height
                                opacity: root.canGoForward ? 1 : 0.4
                                CFVI { anchors.centerIn: parent; icon: "chevron-right-bold.svg"; size: 14 }
                                MouseArea {
                                    anchors.fill: parent
                                    enabled: root.canGoForward
                                    cursorShape: root.canGoForward ? Qt.PointingHandCursor : Qt.ArrowCursor
                                    onClicked: root.navigateForward()
                                }
                            }
                        }
                    }

                    CFText {
                        text: root.currentItem ? root.currentItem.name : ""
                        font.pixelSize: 22
                        font.weight: Font.Bold
                        color: Theme.textPrimary
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                    }
                }

                Loader {
                    anchors.top: _pageHeader.bottom
                    anchors.topMargin: 12
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom

                    sourceComponent: {
                        switch (root.currentItem ? root.currentItem.component : "") {
                            case "AccountPage":      return _accountComp
                            case "WifiPage":         return _wifiComp
                            case "BluetoothPage":    return _btComp
                            case "BatteryPage":      return _battComp
                            case "GeneralPage":      return _generalComp
                            case "AppearancePage":   return _appearanceComp
                            case "DesktopNotchPage": return _desktopComp
                            case "WeatherPage":      return _weatherComp
                            case "DockPage":         return _dockComp
                            case "TopBarPage":       return _topbarComp
                            case "MonitorsPage":     return _monitorsComp
                            case "WallpaperPage":    return _wallpaperComp
                            case "HealthPage":       return _healthComp
                            default:                 return null
                        }
                    }
                }
            }
        }
    }

    Component { id: _accountComp;    AccountPage {} }
    Component { id: _wifiComp;       WifiPage {} }
    Component { id: _btComp;         BluetoothPage {} }
    Component { id: _battComp;       BatteryPage {} }
    Component { id: _generalComp;    GeneralPage {} }
    Component { id: _appearanceComp; AppearancePage {} }
    Component { id: _desktopComp;    DesktopNotchPage { onWeatherRequested: root.navigateTo(root.indexOfPage("WeatherPage")) } }
    Component { id: _weatherComp;    WeatherPage {} }
    Component { id: _dockComp;       DockPage {} }
    Component { id: _topbarComp;     TopBarPage {} }
    Component { id: _monitorsComp;   MonitorsPage {} }
    Component { id: _wallpaperComp;  WallpaperPage {} }
    Component { id: _healthComp;     HealthPage {} }
}
