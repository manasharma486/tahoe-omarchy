pragma Singleton
pragma ComponentBehavior: Bound

// Derived from lickintosh src/services/ShellConfig.qml (GPL-3.0-or-later), modified 2026-12-23.
//
// What changed for tahoe-shell:
//   - The file is ~/.config/tahoe/shell-config.json (TAHOE_CONFIG_DIR overrides
//     the directory, so a test instance can keep its own settings).
//   - Sections of features that were not ported (dock, top bar, Spotlight,
//     wallpaper, lock screen, control centre, capture glass) are gone.
//   - The process energy sampler (tools/energy-usage) is gone.
//   - `modules` holds one enable flag per feature module; each module also has
//     a section of its own for its options.

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    reloadableId: "shellConfig"

    readonly property string configDir: {
        var o = Quickshell.env("TAHOE_CONFIG_DIR")
        return o ? o : Quickshell.env("HOME") + "/.config/tahoe"
    }
    // Per-service state files (alarms.json, notes.json, widgets.json, ...).
    readonly property string coreDir: root.configDir + "/core"
    readonly property string cacheDir: (Quickshell.env("XDG_CACHE_HOME") || Quickshell.env("HOME") + "/.cache") + "/tahoe"
    readonly property string filePath: root.configDir + "/shell-config.json"

    property alias options: configAdapter

    // True once the file has been read (or created). Until then `options`
    // holds the defaults below.
    property bool ready: false

    Process {
        running: true
        command: ["mkdir", "-p", root.coreDir, root.cacheDir]
    }

    // The shell and Settings watch the same file. Refresh first to preserve
    // any changes made by the other process during the watch debounce.
    // A successful FileView read can still leave JsonAdapter unchanged
    // (malformed JSON). Keep the last working shell mounted while blocking
    // writes, and continue watching so an external repair takes effect.
    property bool watching: false
    property bool validFile: false
    function validPreferences(text) {
        let data
        try { data = JSON.parse(text) } catch (e) { return false }
        if (!data || typeof data !== "object" || Array.isArray(data)) return false
        for (const section of ["modules", "general", "appearance", "session", "battery",
                               "notch", "desktop", "widgets", "switcher", "notifcenter", "overview", "settings"]) {
            const values = data[section]
            if (values === undefined) continue
            if (!values || typeof values !== "object" || Array.isArray(values)) return false
            for (const key of Object.keys(values)) {
                const current = options[section][key]
                if (current !== undefined && (values[key] === null || Array.isArray(values[key])
                        || typeof values[key] !== typeof current)) return false
            }
        }
        return true
    }

    // A change may land just before an automatic adapter save, before the
    // watcher fires. Read without an adapter to preserve the pending edit.
    FileView {
        id: disk
        path: root.filePath
        printErrors: false
        property bool missing: false
        property bool readable: false
        onLoaded: { readable = true; missing = false }
        onLoadFailed: error => {
            readable = false
            missing = error === FileViewError.FileNotFound
        }
        function check() {
            waitForJob()
            reload()
            waitForJob()
            return readable && root.validPreferences(text())
        }
    }

    function blockWrites() {
        validFile = false
        watching = true
        console.warn("ShellConfig: unreadable or malformed preferences at " + filePath + "; changes will not be saved until repaired")
    }

    property bool updatingOptions: false
    property bool writeFailed: false
    function updateOptions(apply) {
        if (!ready) return false
        reloadTimer.stop()
        configFileView.waitForJob()
        configFileView.reload()
        configFileView.waitForJob()
        if (!validFile) return false
        updatingOptions = true
        try { apply() } finally { updatingOptions = false }
        writeFailed = false
        configFileView.writeAdapter()
        configFileView.waitForJob()
        if (writeFailed) configFileView.reload()
        return !writeFailed
    }

    function saveLocation(city, coordinates, useIp) {
        return updateOptions(function() {
            options.widgets.weatherCity = city
            options.widgets.weatherLocation = coordinates
            options.widgets.weatherIpLocation = useIp
        })
    }

    function setWidgetLock(value) {
        return updateOptions(function() { options.desktop.lockWidgets = value })
    }

    FileView {
        id: configFileView
        path: root.filePath
        printErrors: false
        blockLoading: true
        atomicWrites: true
        onSaveFailed: function(error) {
            root.writeFailed = true
            console.warn("ShellConfig: unable to save preferences", FileViewError.toString(error))
        }
        // On a clean profile the file does not exist until the first save.
        // Registering the watch earlier misses all changes from Settings.
        watchChanges: root.watching
        // Debounced: an editor that truncates and then writes would otherwise be
        // read half-written.
        onFileChanged: reloadTimer.restart()
        // Never write before the file was read: that would replace the user's
        // settings with the defaults.
        onAdapterUpdated: {
            if (!root.ready || !root.validFile || root.updatingOptions) return
            if (!disk.check()) { root.blockWrites(); return }
            writeAdapter()
        }
        onLoaded: {
            if (!root.validPreferences(text())) { root.blockWrites(); return }
            root.validFile = true
            root.watching = true
            root.ready = true
        }
        onLoadFailed: function(error) {
            if (error !== FileViewError.FileNotFound || root.watching) {
                root.blockWrites()
                return
            }
            // First run only. Another process may have initialized the file
            // while the failed read completed, so check again before creating it.
            Qt.callLater(function() {
                if (disk.check() || !disk.missing) { configFileView.reload(); return }
                root.writeFailed = false
                configFileView.writeAdapter()
                configFileView.waitForJob()
                root.watching = true
                if (!root.writeFailed) {
                    root.validFile = true
                    root.ready = true
                }
            })
        }

        JsonAdapter {
            id: configAdapter

            // Which feature modules shell.qml loads. TAHOE_ONLY=<name> in the
            // environment overrides all of them (see DEV.md).
            property JsonObject modules: JsonObject {
                property bool notch:       true
                property bool desktop:     true
                property bool switcher:    true
                property bool notifcenter: true
                property bool overview:    true
            }

            property JsonObject general: JsonObject {
                // "en", "fr", "es", or "auto" to follow the locale.
                property string language: "auto"
            }

            property JsonObject appearance: JsonObject {
                property bool   reduceMotion: false
                // Palette used while the Omarchy theme is dark: "glass" or "dark".
                property string darkStyle:    "glass"
                // "" follows the Omarchy theme's accent.
                property string accentOverride: ""
                // Per-surface overrides, see Theme.glassValue().
                property var    glassElements: ({})
                property real   blurSurfaceAlpha: 0.30
                property real   glassTintLight: 0.45
                property real   glassTintDark: 0.40
                property real   panelOpacity: 0.85
            }

            property JsonObject session: JsonObject {
                property bool keepAwake: false
                property bool gameMode: false
                property int nightTemperature: 4000
            }

            property JsonObject battery: JsonObject {
                property string powerProfile: ""
            }

            // ---- One section per module. Add your module's options to your
            // ---- own section only.
            property JsonObject notch: JsonObject {
                property bool visible: true
                // Peek briefly when a notification arrives (never under Do Not Disturb).
                property bool showNotifications: true
                // "all", "focused", "primary", or a connected output name.
                property string screen: "all"
                // "overlay" (always above Omarchy's bar; hidden on fullscreen) or "top".
                property string layer: "overlay"
                // Height of the bar the pill sits in; 0 = what the monitor reserves at the top.
                property int barHeight: 0
            }

            property JsonObject overview: JsonObject {
                property bool thumbnails: true
                property bool liveThumbnails: true
                property int maxThumbnails: 24
                // Omarchy uses ten numbered workspaces per output. Set zero for global IDs.
                property int workspaceSlots: 10
                property string defaultView: "windows"
            }

            property JsonObject desktop: JsonObject {
                property bool showIcons:   true
                property bool showWidgets: true
                property bool lockWidgets: false
                property string screen: ""
                property bool stacks: false
                property string stackBy: "kind"
            }

            property JsonObject widgets: JsonObject {
                // Where the image widget looks for pictures, besides
                // ~/.config/omarchy/backgrounds.
                property string imageDir: "~/Pictures"
                // Weather location. Nothing is looked up until one is set:
                // weatherLocation is "lat,lon" (weatherCity is then only the
                // name shown); with weatherCity alone the name is resolved by
                // open-meteo's geocoder. weatherIpLocation (off by default)
                // asks ipwho.is for an approximate location over HTTPS.
                property string weatherCity: ""
                property string weatherLocation: ""
                property bool   weatherIpLocation: false
            }

            property JsonObject switcher: JsonObject {
                // One icon per app (as macOS) instead of one per window.
                property bool groupByApp: false
                // ms before the overlay appears; a quicker Alt+Tab tap
                // switches without showing it. 0 shows it at once.
                property int showDelay: 120
                // Take the keyboard while open (arrows, Return, Escape in
                // the overlay itself). Off: every key is a Hyprland bind.
                property bool grabKeyboard: false
            }

            property JsonObject notifcenter: JsonObject {
            }

            property JsonObject settings: JsonObject {
            }
        }
    }

    Timer {
        id: reloadTimer
        interval: 150
        onTriggered: configFileView.reload()
    }

    readonly property string powerProfile: options.battery.powerProfile

    // User action only (the battery settings page). Nothing calls this at startup.
    function setPowerProfile(profileId) {
        root.options.battery.powerProfile = profileId
        _setProfileProc.command = ["powerprofilesctl", "set", profileId]
        _setProfileProc.running = true
    }

    Process {
        id: _setProfileProc
    }

    Process {
        id: _getProfileProc
        running: true
        command: ["sh", "-c", "command -v powerprofilesctl >/dev/null && powerprofilesctl get 2>/dev/null"]
        stdout: SplitParser {
            onRead: function(data) {
                var val = data.trim()
                if (root.ready && val.length > 0 && val !== root.options.battery.powerProfile) {
                    root.options.battery.powerProfile = val
                }
            }
        }
    }

    function formatMemory(mb) {
        if (mb >= 1024) return (mb / 1024).toFixed(1) + " GB"
        return Math.round(mb) + " MB"
    }
}
