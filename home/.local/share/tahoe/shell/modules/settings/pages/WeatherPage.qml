// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Layouts
import qs.services
import qs.components
import qs.modules.settings.widgets

ContentPage {
    id: root
    property string mode: "city"
    property string message: ""
    property var results: []
    property int selection: -1
    readonly property var chosen: selection >= 0 ? results[selection] : null
    readonly property string coords: WeatherState.coordinates(position.text)
    readonly property var config: ShellConfig.options.widgets
    readonly property string saved: config.weatherCity || config.weatherLocation || (config.weatherIpLocation ? "Automatic by IP" : "")
    function resetSearch() {
        search.cancel()
        selection = -1
        results = []
        message = ""
    }
    function findCity() {
        resetSearch()
        if (query.text.trim().length < 2) { message = "Enter at least two characters."; return }
        search.get(WeatherState.searchUrl(query.text.trim()))
    }
    function save(city, coordinates, useIp) {
        if (ShellConfig.saveLocation(city, coordinates, useIp)) return true
        // The entry and the selection are kept, so the same action can be
        // repeated once the file is usable again.
        message = "Could not save. Check that shell-config.json is valid and writable."
        return false
    }
    onSelectionChanged: if (selection >= 0) message = ""

    // The saved values last put into the fields. A field that still shows
    // them has not been edited and follows a change made by another process.
    property string fieldCity: ""
    property string fieldLocation: ""
    // The success feedback on screen, if any; outdated once the config changes.
    property string confirmation: ""
    readonly property string savedKey: JSON.stringify([config.weatherCity, config.weatherLocation, config.weatherIpLocation])
    onSavedKeyChanged: {
        if (message && message === confirmation) message = ""
        const city = config.weatherCity, location = config.weatherLocation
        if (query.text === fieldCity) query.text = city
        if (label.text === fieldCity) label.text = city
        if (position.text === fieldLocation) position.text = location
        fieldCity = city
        fieldLocation = location
    }
    function loadFields() {
        fieldCity = config.weatherCity
        fieldLocation = config.weatherLocation
        position.text = fieldLocation
        label.text = fieldCity
        query.text = fieldCity
    }
    function showSaved(text) {
        confirmation = text
        message = text
    }
    function apply() {
        if (mode === "city") {
            if (!chosen) { message = "Choose a city from the search results."; return }
            if (!save(chosen.name, chosen.coords, false)) return
        } else if (mode === "manual") {
            if (!coords) { message = "Enter latitude from −90 to 90 and longitude from −180 to 180, separated by a comma."; return }
            if (!save(label.text.trim(), coords, false)) return
        } else if (!save("", "", true)) return
        loadFields()
        resetSearch()
        showSaved("Location saved.")
    }
    function clearLocation() {
        if (!save("", "", false)) return
        mode = "city"
        loadFields()
        resetSearch()
        showSaved("Location cleared. Automatic updates are off.")
    }
    // Prepare the editor for a saved location that cannot be used as it is.
    function editSaved() {
        resetSearch()
        loadFields()
        if (config.weatherLocation) {
            mode = "manual"
            position.forceActiveFocus()
        } else {
            // A legacy city-only entry is searched again so a result with
            // coordinates can be applied. A failed IP lookup sends nothing.
            mode = "city"
            query.forceActiveFocus()
            if (config.weatherCity) findCity()
        }
    }
    Component.onCompleted: {
        loadFields()
        if (config.weatherIpLocation && !config.weatherLocation && !config.weatherCity) mode = "ip"
        else if (config.weatherLocation && !config.weatherCity) mode = "manual"
    }

    WeatherRequest {
        id: search
        onFailed: reason => root.message = reason
        onResult: data => {
            const places = []
            for (const r of (Array.isArray(data.results) ? data.results : [])) {
                if (!r) continue
                const coords = WeatherState.coordinates(r.latitude + "," + r.longitude)
                if (!coords || !r.name) continue
                places.push({name: r.name, coords: coords,
                    title: [r.name, r.admin1, r.country].filter(Boolean).join(", ")})
            }
            root.results = places
            root.message = places.length ? "Select a result, then click Apply." : "No matching cities. Try another spelling or coordinates."
        }
    }

    component ActionButton: SButton {
        activeFocusOnTab: true
        Accessible.role: Accessible.Button
        Accessible.name: text
        Accessible.onPressAction: clicked()
        Keys.onReturnPressed: clicked()
        Keys.onSpacePressed: clicked()
        border.width: activeFocus ? 2 : primary ? 0 : 1
        border.color: activeFocus ? Theme.textPrimary : Theme.controlRim
    }

    component Field: Controls.TextField {
        Layout.fillWidth: true
        implicitHeight: 34
        maximumLength: 100
        selectByMouse: true
        color: Theme.textPrimary
        font.family: Theme.fontFamily
        font.pixelSize: 14
        leftPadding: 10
        placeholderTextColor: Theme.textSecondary
        background: Rectangle {
            radius: 8
            color: Theme.fillControl
            border.color: parent.activeFocus ? Theme.accent : Theme.controlRim
        }
    }

    ContentSection {
        title: "Current location"
        SettingRow {
            text: root.saved || "No location set"
            description: WeatherState.error || (WeatherState.loading ? "Updating forecast…" :
                WeatherState.available ? Math.round(WeatherState.tempC) + " °C  ·  " + I18n.tr(WeatherState.description)
                + (root.config.weatherLocation ? "  ·  " + root.config.weatherLocation : "")
                : "One location is shared by all weather widgets.")
            ActionButton {
                visible: WeatherState.errorKind === "network"
                text: "Retry"
                onClicked: WeatherState.retry()
            }
            ActionButton {
                visible: WeatherState.errorKind === "location"
                text: "Edit Location"
                onClicked: root.editSaved()
            }
            ActionButton {
                enabled: !!root.saved
                text: "Clear"
                destructive: true
                onClicked: root.clearLocation()
            }
        }
    }
    ContentSection {
        title: root.saved ? "Change location" : "Set location"
        Segmented {
            current: root.mode
            model: [{ id: "city", label: "City" }, { id: "manual", label: "Coordinates" }, { id: "ip", label: "Automatic by IP" }]
            onPicked: id => { root.resetSearch(); root.mode = id }
        }
        RowLayout {
            Layout.fillWidth: true
            visible: root.mode === "city"
            Field {
                id: query
                placeholderText: "Enter a city name"
                onTextEdited: root.resetSearch()
                onAccepted: root.findCity()
            }
            ActionButton { text: "Search"; enabled: !search.busy; onClicked: root.findCity() }
        }
        RowLayout {
            Layout.fillWidth: true
            visible: root.mode === "manual"
            Field {
                id: position
                placeholderText: "Latitude, longitude"
                onTextEdited: root.message = ""
                onAccepted: root.apply()
            }
            Field {
                id: label
                placeholderText: "Display name (optional)"
                onAccepted: root.apply()
            }
        }
        Note {
            text: root.mode === "ip"
                ? "Apply to let ipwho.is estimate your city from your public IP address. Your network or VPN can affect the result. Clear turns this off."
                : root.mode === "manual" ? "Use decimal degrees, for example 48.8566, 2.3522."
                : "Search sends only the entered place name to Open-Meteo. Choose the region and country that match."
        }
        RowLayout {
            Layout.fillWidth: true
            CFText {
                Layout.fillWidth: true
                font.pixelSize: 13
                wrapMode: Text.WordWrap
                // A message (such as a failed save) takes precedence over the selection.
                text: search.busy ? "Searching…" : root.message || (root.chosen && root.mode === "city" ? root.chosen.title : "")
                color: Theme.textPrimary
            }
            ActionButton {
                primary: true
                // Not tied to ShellConfig.ready: with unreadable settings the
                // click explains why nothing can be saved, and works again later.
                enabled: root.mode !== "city" || !!root.chosen
                text: "Apply"
                onClicked: root.apply()
            }
        }
        ColumnLayout {
            visible: root.mode === "city" && root.results.length > 0
            Layout.fillWidth: true
            spacing: 3
            Repeater {
                model: root.results
                delegate: Rectangle {
                    id: row
                    required property int index
                    required property var modelData
                    Layout.fillWidth: true
                    implicitHeight: 36
                    radius: 7
                    color: root.selection === index ? Theme.accent : pointer.containsMouse ? Theme.fillHover : Theme.fillControl
                    activeFocusOnTab: true
                    border.color: activeFocus ? Theme.textPrimary : "transparent"
                    Keys.onReturnPressed: root.selection = index
                    Keys.onSpacePressed: root.selection = index
                    CFText {
                        anchors.fill: parent
                        anchors.margins: 8
                        verticalAlignment: Text.AlignVCenter
                        elide: Text.ElideRight
                        textFormat: Text.PlainText
                        text: row.modelData.title + "   ·   " + row.modelData.coords
                        font.pixelSize: 13
                        color: root.selection === row.index ? Theme.onAccent : Theme.textPrimary
                    }
                    MouseArea {
                        id: pointer
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.selection = row.index
                    }
                }
            }
        }
    }
    Note { text: "Forecasts use the selected coordinates. Weather and geocoding data by Open-Meteo." }
}
