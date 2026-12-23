pragma Singleton
pragma ComponentBehavior: Bound

// Derived from lickintosh src/services/Theme.qml (GPL-3.0-or-later), modified 2026-12-23.
//
// What changed for tahoe-shell:
//   - Light/dark and the accent come from the current Omarchy theme
//     (~/.local/state/omarchy/current/theme/colors.toml); nothing here writes
//     to dconf, GTK, qt6ct, kdeglobals or Hyprland. Omarchy owns all of that.
//   - Glass is always the "plain surfaces" path: flat translucent fills, with
//     the blur done by Hyprland layer rules (hypr/tahoe.lua). No screencopy.
//   - Fonts are named here once (fontFamily, fontDisplay, fontRounded, fontMono).
//   - The Hyprland blur presets, hyprctl eval/reload, applySystem() and sync()
//     are gone, not disabled.

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    reloadableId: "theme"

    // ---- Fonts -------------------------------------------------------------
    // Every text item reads these; no family name is written anywhere else.
    readonly property string fontFamily:  "Inter"
    readonly property string fontDisplay: "Inter Display"
    readonly property string fontRounded: "Inter"
    readonly property string fontMono:    "monospace"

    // ---- Omarchy theme -----------------------------------------------------
    // TAHOE_OMARCHY_STATE points the reader at another directory, for tests.
    readonly property string omarchyState: {
        var o = Quickshell.env("TAHOE_OMARCHY_STATE")
        return o ? o : Quickshell.env("HOME") + "/.local/state/omarchy"
    }
    readonly property string colorsPath:     root.omarchyState + "/current/theme/colors.toml"
    readonly property string generationPath: root.omarchyState + "/current/theme.generation"

    // Flat key -> string map of colors.toml. Empty when the file is missing.
    readonly property var omarchy: {
        try { return root._parseToml(colorsFile.text()) }
        catch (e) { return ({}) }
    }
    property string omarchyGeneration: ""
    readonly property bool omarchyLoaded: root.omarchy.mode !== undefined || root.omarchy.accent !== undefined

    // One colour of the Omarchy palette, or the fallback when it is absent or
    // not a colour ("background", "foreground", "red", "muted", ...).
    function omarchyColor(key, fallback) {
        var v = root.omarchy[key]
        return (typeof v === "string" && /^#([0-9a-fA-F]{3}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})$/.test(v)) ? v : fallback
    }

    function _parseToml(text) {
        var out = {}
        var lines = String(text || "").split("\n")
        for (var i = 0; i < lines.length; i++) {
            var m = /^\s*([A-Za-z0-9_-]+)\s*=\s*(.*?)\s*$/.exec(lines[i])
            if (!m) continue
            var v = m[2]
            var q = /^"([^"]*)"|^'([^']*)'/.exec(v)
            if (q) v = q[1] !== undefined ? q[1] : q[2]
            else v = v.replace(/\s+#.*$/, "")
            out[m[1]] = v
        }
        return out
    }

    FileView {
        id: colorsFile
        path: root.colorsPath
        printErrors: false
        blockLoading: true
    }

    // Omarchy swaps the whole theme directory on a switch, then rewrites this
    // token in place. So the token is what is watched, not the toml.
    FileView {
        id: generationFile
        path: root.generationPath
        printErrors: false
        watchChanges: true
        onFileChanged: generationFile.reload()
        onLoaded: {
            var g = generationFile.text().trim()
            if (g !== root.omarchyGeneration) {
                root.omarchyGeneration = g
                if (root._generationSeen) colorsFile.reload()
            }
            root._generationSeen = true
        }
        onLoadFailed: root._generationSeen = true
    }

    property bool _generationSeen: false

    // Safety net for a watch that was lost (file replaced rather than rewritten).
    Timer {
        interval: 60000
        running: true
        repeat: true
        onTriggered: generationFile.reload()
    }

    function reloadOmarchy() {
        colorsFile.reload()
        generationFile.reload()
    }

    // ---- Mode --------------------------------------------------------------
    // "light" when the Omarchy theme is light. A dark Omarchy theme uses the
    // "glass" palette (white ink on translucent surfaces) or, when
    // appearance.darkStyle is "dark", the solid "dark" palette.
    readonly property string omarchyMode: root.omarchy.mode === "light" ? "light" : "dark"
    readonly property string darkStyle: ShellConfig.options.appearance.darkStyle === "dark" ? "dark" : "glass"
    readonly property string mode: root.omarchyMode === "light" ? "light" : root.darkStyle

    readonly property bool isGlass: root.mode === "glass"
    readonly property bool isLight: root.mode === "light"
    readonly property bool isDark:  root.mode === "dark"

    // Only the dark-side style is ours to choose; light/dark follows Omarchy.
    function setMode(m) {
        if (m === "glass" || m === "dark")
            ShellConfig.options.appearance.darkStyle = m
        else
            console.warn("Theme.setMode(" + m + "): light/dark follows the Omarchy theme (omarchy theme set ...)")
    }

    function setAccent(hex) {
        ShellConfig.options.appearance.accentOverride = hex
    }

    // ---- Glass: flat surfaces only -----------------------------------------
    readonly property bool plainSurfaces: true
    readonly property bool compositorBlur: true
    readonly property bool gameMode: false
    readonly property string waterStyle: ""
    readonly property bool applyToCompositor: false

    readonly property color blurSurface: root.isLight ? Qt.rgba(1, 1, 1, ShellConfig.options.appearance.blurSurfaceAlpha) : Qt.rgba(0, 0, 0, ShellConfig.options.appearance.blurSurfaceAlpha)

    readonly property var elementSpecs: [
        { key: "tintAlpha",    label: "Teinte du verre", min: 0, max: 0.9, def: -1 },
        { key: "surfaceAlpha", label: "Opacité de la surface", min: 0, max: 1, def: -1 }
    ]

    // The surfaces of tahoe-shell. The id is what a module passes to
    // GlassBackdrop { element: "..." } and to surfaceFor().
    readonly property var glassElements: [
        { id: "*",           name: "Tous" },
        { id: "notch",       name: "Encoche" },
        { id: "switcher",    name: "Sélecteur de fenêtres" },
        { id: "overview",    name: "Vue d’ensemble" },
        { id: "notifcenter", name: "Notifications" },
        { id: "widgets",     name: "Widgets" },
        { id: "menus",       name: "Menus" }
    ]

    function glassDefault(key) {
        if (key === "tintAlpha")
            return root.isLight ? ShellConfig.options.appearance.glassTintLight : (root.isDark ? ShellConfig.options.appearance.glassTintDark : 0)
        if (key === "surfaceAlpha")
            return ShellConfig.options.appearance.blurSurfaceAlpha
        return 0
    }

    function glassValue(element, key) {
        var all = ShellConfig.options.appearance.glassElements
        if (all) {
            if (element && all[element] && all[element][key] !== undefined)
                return all[element][key]
            if (all["*"] && all["*"][key] !== undefined)
                return all["*"][key]
        }
        return root.glassDefault(key)
    }

    function glassOverridden(element, key) {
        var all = ShellConfig.options.appearance.glassElements
        return !!(all && all[element] && all[element][key] !== undefined)
    }

    function setGlassParam(element, key, value) {
        var all = JSON.parse(JSON.stringify(ShellConfig.options.appearance.glassElements || {}))
        if (!all[element])
            all[element] = {}
        all[element][key] = value
        ShellConfig.options.appearance.glassElements = all
    }

    function resetGlassElement(element) {
        var all = JSON.parse(JSON.stringify(ShellConfig.options.appearance.glassElements || {}))
        delete all[element]
        ShellConfig.options.appearance.glassElements = all
    }

    function glassTintFor(element) {
        var a = root.glassValue(element, "tintAlpha")
        return root.isLight ? Qt.rgba(1, 1, 1, a) : Qt.rgba(0, 0, 0, a)
    }

    function surfaceFor(element) {
        var a = root.glassValue(element, "surfaceAlpha")
        return root.isLight ? Qt.rgba(1, 1, 1, a) : Qt.rgba(0, 0, 0, a)
    }

    // ---- Palettes (lickintosh's, unchanged) --------------------------------
    readonly property var palettes: ({
        glass: {
            textPrimary:    "#ffffff",
            textSecondary:  "#a0ffffff",
            textTertiary:   "#80ffffff",
            textQuaternary: "#50ffffff",
            separator:      "#18ffffff",
            accent:         "#1c7aff",
            onAccent:       "#ffffff",
            window:         "#0d0d0d",
            panel:          "#30161616",
            panelRim:       "#20ffffff",
            card:           "#18000000",
            cardRim:        "#20ffffff",
            fillHover:      "#10ffffff",
            fillRow:        "#0cffffff",
            fillSubtle:     "#12ffffff",
            fillControl:    "#18ffffff",
            controlRim:     "#14ffffff",
            controlTrack:   "#20000000",
            scrollbar:      "#50ffffff",
            shadow:         "#40000000"
        },
        light: {
            textPrimary:    Qt.rgba(0, 0, 0, 0.847),
            textSecondary:  Qt.rgba(0, 0, 0, 0.498),
            textTertiary:   Qt.rgba(0, 0, 0, 0.259),
            textQuaternary: Qt.rgba(0, 0, 0, 0.098),
            separator:      Qt.rgba(0, 0, 0, 0.098),
            accent:         "#0088ff",
            onAccent:       "#ffffff",
            window:         "#ececec",
            panel:          "#f4f4f4",
            panelRim:       Qt.rgba(0, 0, 0, 0.098),
            card:           "#ffffff",
            cardRim:        Qt.rgba(0, 0, 0, 0.098),
            fillHover:      Qt.rgba(0, 0, 0, 0.06),
            fillRow:        Qt.rgba(0, 0, 0, 0.04),
            fillSubtle:     Qt.rgba(0, 0, 0, 0.05),
            fillControl:    Qt.rgba(0, 0, 0, 0.07),
            controlRim:     Qt.rgba(0, 0, 0, 0.098),
            controlTrack:   Qt.rgba(0, 0, 0, 0.12),
            scrollbar:      Qt.rgba(0, 0, 0, 0.35),
            shadow:         Qt.rgba(0, 0, 0, 0.18)
        },
        dark: {
            textPrimary:    Qt.rgba(1, 1, 1, 0.847),
            textSecondary:  Qt.rgba(1, 1, 1, 0.549),
            textTertiary:   Qt.rgba(1, 1, 1, 0.247),
            textQuaternary: Qt.rgba(1, 1, 1, 0.098),
            separator:      Qt.rgba(1, 1, 1, 0.098),
            accent:         "#0091ff",
            onAccent:       "#ffffff",
            window:         "#323232",
            panel:          "#282828",
            panelRim:       Qt.rgba(1, 1, 1, 0.098),
            card:           Qt.rgba(1, 1, 1, 0.06),
            cardRim:        Qt.rgba(1, 1, 1, 0.098),
            fillHover:      Qt.rgba(1, 1, 1, 0.08),
            fillRow:        Qt.rgba(1, 1, 1, 0.05),
            fillSubtle:     Qt.rgba(1, 1, 1, 0.07),
            fillControl:    Qt.rgba(1, 1, 1, 0.10),
            controlRim:     Qt.rgba(1, 1, 1, 0.098),
            controlTrack:   Qt.rgba(1, 1, 1, 0.16),
            scrollbar:      Qt.rgba(1, 1, 1, 0.35),
            shadow:         Qt.rgba(0, 0, 0, 0.45)
        }
    })

    readonly property var current: root.palettes[root.mode]

    readonly property color textPrimary:    root.current.textPrimary
    readonly property color textSecondary:  root.current.textSecondary
    readonly property color textTertiary:   root.current.textTertiary
    readonly property color textQuaternary: root.current.textQuaternary
    readonly property color separator:      root.current.separator
    // Accent: the user's override, else the Omarchy theme's, else the palette's.
    readonly property color accent:         ShellConfig.options.appearance.accentOverride !== ""
                                                ? ShellConfig.options.appearance.accentOverride
                                                : root.omarchyColor("accent", root.current.accent)
    readonly property color onAccent:       root.current.onAccent
    readonly property color window:         root.current.window
    readonly property color panel:          root.current.panel
    readonly property color panelRim:       root.current.panelRim
    readonly property color card:           root.current.card
    readonly property color cardRim:        root.current.cardRim
    readonly property color fillHover:      root.current.fillHover
    readonly property color fillRow:        root.current.fillRow
    readonly property color fillSubtle:     root.current.fillSubtle
    readonly property color fillControl:    root.current.fillControl
    readonly property color controlRim:     root.current.controlRim
    readonly property color controlTrack:   root.current.controlTrack
    readonly property color scrollbar:      root.current.scrollbar
    readonly property color shadow:         root.current.shadow
    readonly property color glassTint:      root.isLight ? Qt.rgba(1, 1, 1, ShellConfig.options.appearance.glassTintLight) : (root.isDark ? Qt.rgba(0, 0, 0, ShellConfig.options.appearance.glassTintDark) : "transparent")
    readonly property color bar:            "transparent"

    // An item (or its window) with `property bool themed: false` keeps the
    // fixed white-on-dark look whatever the mode (the notch, for one).
    function themed(item) {
        if (!item)
            return true
        var w = item.Window ? item.Window.window : null
        if (w && w.themed === false)
            return false
        var p = item
        while (p) {
            if (p.themed === false)
                return false
            p = p.parent
        }
        return true
    }

    function ink(item, secondary) {
        if (root.themed(item))
            return secondary ? root.textSecondary : root.textPrimary
        return secondary ? "#a0ffffff" : "#ffffff"
    }

    // Always false for a themed item: there is no shader glass here.
    function useGlass(item) {
        return !root.themed(item)
    }

    function pick(lightValue, legacy) {
        return root.isLight ? lightValue : legacy
    }

    function popup(legacy) {
        return root.surfaceFor("menus")
    }

    function luma(c) {
        return 0.299 * c.r + 0.587 * c.g + 0.114 * c.b
    }

    function adaptBox(c) {
        if (c.a >= 0.45)
            return c
        if (root.luma(c) > 0.5)
            return Qt.rgba(0, 0, 0, c.a * 0.6)
        return c
    }

    function boxColor(item, c) {
        return root.isLight && root.themed(item) ? root.adaptBox(c) : c
    }

    function boxRim(item, c) {
        return root.isLight && root.themed(item) ? Qt.rgba(0, 0, 0, c.a * 0.5) : c
    }

    // The icon theme is whatever the session uses (tahoe-shell exports
    // QS_ICON_THEME from gsettings); it is never switched from here.
    readonly property string iconTheme: Quickshell.env("QS_ICON_THEME") || ""
}
