// SPDX-License-Identifier: GPL-3.0-or-later
// tahoe-shell overview: the colours and timings every view of the overview
// shares, all derived from Theme and ShellMotion. One instance lives in
// Overview.qml and reaches the views as `controller.look`, so the strip, the
// cards and the app groups stay in step when the theme or the motion setting
// changes.
import QtQuick
import qs.services

QtObject {
    id: look

    readonly property bool light: Theme.isLight

    // ---- Surfaces ----------------------------------------------------------
    // The veil over the desktop. Hyprland blurs what is behind any pixel of the
    // tahoe-overview layer that is opaque enough, so this stays well above the
    // layer rule's alpha floor and is legible even before the rule is in place.
    readonly property color scrim:      look.light ? Qt.rgba(0.93, 0.94, 0.96, 0.54) : Qt.rgba(0.03, 0.03, 0.05, 0.50)
    // Frosted panels on the veil (the workspace strip, the toolbar pills, toasts).
    // The light one stays at or above 0.45 alpha: below that, Theme.adaptBox
    // turns a pale BoxGlass colour into a dark tint.
    readonly property color panel:      look.light ? Qt.rgba(1, 1, 1, 0.46) : Qt.rgba(1, 1, 1, 0.07)
    readonly property color panelRim:   look.light ? Qt.rgba(0, 0, 0, 0.10) : Qt.rgba(1, 1, 1, 0.16)
    readonly property color panelGlint: look.light ? Qt.rgba(1, 1, 1, 0.70) : Qt.rgba(1, 1, 1, 0.10)
    // A workspace tile, a pile, a row: resting, under the pointer, current.
    readonly property color tile:       look.light ? Qt.rgba(1, 1, 1, 0.46) : Qt.rgba(1, 1, 1, 0.055)
    readonly property color tileHover:  look.light ? Qt.rgba(1, 1, 1, 0.74) : Qt.rgba(1, 1, 1, 0.12)
    readonly property color tileActive: look.light ? Qt.rgba(1, 1, 1, 0.88) : Qt.rgba(1, 1, 1, 0.17)
    // The little "screen" inside a workspace tile and the windows drawn on it.
    readonly property color well:       look.light ? Qt.rgba(0, 0, 0, 0.09) : Qt.rgba(0, 0, 0, 0.36)
    readonly property color pane:       look.light ? Qt.rgba(1, 1, 1, 0.82) : Qt.rgba(1, 1, 1, 0.20)
    readonly property color paneRim:    look.light ? Qt.rgba(0, 0, 0, 0.14) : Qt.rgba(1, 1, 1, 0.26)
    // A window card: what is behind the preview, and the icon fallback.
    readonly property color card:       look.light ? Qt.rgba(0.97, 0.97, 0.98, 0.94) : Qt.rgba(0.12, 0.12, 0.14, 0.90)
    readonly property color cardTop:    look.light ? Qt.rgba(1, 1, 1, 0.96) : Qt.rgba(0.20, 0.20, 0.23, 0.92)
    readonly property color cardBottom: look.light ? Qt.rgba(0.90, 0.91, 0.93, 0.96) : Qt.rgba(0.10, 0.10, 0.12, 0.92)
    readonly property color cardRim:    look.light ? Qt.rgba(0, 0, 0, 0.13) : Qt.rgba(1, 1, 1, 0.15)
    readonly property color shadow:     look.light ? Qt.rgba(0, 0, 0, 0.16) : Qt.rgba(0, 0, 0, 0.40)
    // Small labels drawn on top of a preview: the same in every theme, because
    // what is under them is somebody else's window.
    readonly property color badge:      Qt.rgba(0, 0, 0, 0.62)
    readonly property color badgeText:  "#ffffff"
    // Controls (segments, buttons, the filter pill).
    readonly property color control:      look.light ? Qt.rgba(0, 0, 0, 0.06) : Qt.rgba(1, 1, 1, 0.09)
    readonly property color controlHover: look.light ? Qt.rgba(0, 0, 0, 0.10) : Qt.rgba(1, 1, 1, 0.15)
    readonly property color controlOn:    look.light ? Qt.rgba(1, 1, 1, 0.92) : Qt.rgba(1, 1, 1, 0.22)

    // ---- Ink ---------------------------------------------------------------
    readonly property color text:      Theme.textPrimary
    readonly property color textDim:   Theme.textSecondary
    readonly property color textFaint: Theme.textTertiary
    readonly property color accent:    Theme.accent
    readonly property color onAccent:  Theme.onAccent
    readonly property color accentSoft: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, look.light ? 0.20 : 0.28)
    readonly property color urgent:    Theme.omarchyColor("red", "#ff6961")

    // ---- Type --------------------------------------------------------------
    readonly property string font:    Theme.fontFamily
    readonly property string display: Theme.fontDisplay

    // ---- Motion (all zero under Reduce Motion and Game Mode) ---------------
    readonly property int quick: ShellMotion.effects(0.7)    // hover, selection
    readonly property int swift: ShellMotion.effects()       // small state changes
    readonly property int move:  ShellMotion.spatial(0.56)   // cards finding a new place
    readonly property int enter: ShellMotion.enter(0.56)     // the overview arriving
    readonly property int exit:  ShellMotion.exit(0.45)      // and leaving
    readonly property int page:  ShellMotion.page()          // one view replacing another
    readonly property var spatialCurve: ShellMotion.spatialCurve
    readonly property var effectsCurve: ShellMotion.effectsCurve

    // A colour with another opacity.
    function alpha(c, a) {
        return Qt.rgba(c.r, c.g, c.b, a)
    }
}
