// SPDX-License-Identifier: GPL-3.0-or-later
// Derived from lickintosh src/ui/settings/pages/WallpaperPage.qml (GPL-3.0-or-later), modified 2026-12-23 for tahoe-shell.
// The wallpaper is Omarchy's: this page lists the current theme's backgrounds
// the way `omarchy theme bg next` does and sets one with `omarchy theme bg set`.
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
        id: _list
        command: ["bash", "-c",
            "t=$(cat \"$HOME/.local/state/omarchy/current/theme.name\" 2>/dev/null); " +
            "find -L \"$HOME/.config/omarchy/backgrounds/$t/\" \"$HOME/.local/state/omarchy/current/theme/backgrounds/\" -maxdepth 1 -type f " +
            "\\( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.gif' -o -iname '*.bmp' -o -iname '*.webp' " +
            "-o -iname '*.mp4' -o -iname '*.m4v' -o -iname '*.mov' -o -iname '*.webm' -o -iname '*.mkv' -o -iname '*.avi' \\) 2>/dev/null | sort"]
    }
    Cmd {
        id: _current
        command: ["bash", "-c", "readlink \"$HOME/.local/state/omarchy/current/background\" 2>/dev/null"]
        rereadDelay: 1500
    }
    // Omarchy's own thumbnail cache (made by its background switcher); used for
    // videos. Missing or changed format: videos just show their name.
    Cmd {
        id: _index
        command: ["bash", "-c", "cat \"${XDG_CACHE_HOME:-$HOME/.cache}/omarchy/image-selector/index.tsv\" 2>/dev/null"]
    }
    readonly property string cacheDir: (Quickshell.env("XDG_CACHE_HOME") || Quickshell.env("HOME") + "/.cache") + "/omarchy/image-selector/"
    readonly property var thumbs: {
        var m = {}
        for (var i = 0; i < _index.lines.length; i++) {
            var p = _index.lines[i].split("\t")
            if (p.length >= 3 && /^[0-9a-f]{32}$/.test(p[2])) m[p[0]] = root.cacheDir + p[2] + ".jpg"
        }
        return m
    }
    Connections {
        target: Theme
        function onOmarchyGenerationChanged() { _list.run(); _current.run() }
    }

    function isVideo(path) { return /\.(mp4|m4v|mov|webm|mkv|avi)$/i.test(path) }
    function baseName(path) { return path.substring(path.lastIndexOf("/") + 1) }
    function fileUrl(path) { return "file://" + path.split("/").map(encodeURIComponent).join("/") }

    ContentSection {
        title: "Current background"
        InfoRow { label: "File"; value: root.baseName(_current.text) }
        RowLayout {
            spacing: 8
            SButton { text: "Next background"; onClicked: _current.act(["omarchy", "theme", "bg", "next"]) }
            SButton { text: "Background switcher…"; onClicked: Quickshell.execDetached(["omarchy", "theme", "bg-switcher"]) }
            SButton { text: "Open backgrounds folder"; onClicked: Quickshell.execDetached(["omarchy", "theme", "bg", "install"]) }
        }
    }

    ContentSection {
        title: "Backgrounds of this theme"

        GridLayout {
            id: _grid
            Layout.fillWidth: true
            columns: Math.max(2, Math.floor(width / 170))
            columnSpacing: 10
            rowSpacing: 10

            Repeater {
                model: _list.lines
                Rectangle {
                    id: _tile
                    required property string modelData
                    readonly property bool active: modelData === _current.text
                    readonly property bool video: root.isVideo(modelData)
                    readonly property string thumb: video ? (root.thumbs[modelData] || "") : modelData
                    Layout.fillWidth: true
                    Layout.preferredHeight: width * 9 / 16
                    radius: 10
                    color: Theme.fillControl
                    border.width: active ? 3 : 1
                    border.color: active ? Theme.accent : Theme.controlRim

                    CFClippingRect {
                        anchors.fill: parent
                        anchors.margins: _tile.active ? 3 : 1
                        radius: 8
                        Image {
                            anchors.fill: parent
                            visible: _tile.thumb !== ""
                            source: _tile.thumb !== "" ? root.fileUrl(_tile.thumb) : ""
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            cache: false
                            sourceSize.width: 360
                        }
                        Rectangle {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            height: 20
                            color: "#99000000"
                            visible: _tile.video || _tileMouse.containsMouse || _tile.thumb === ""
                            CFText {
                                anchors.fill: parent
                                anchors.leftMargin: 6
                                anchors.rightMargin: 6
                                verticalAlignment: Text.AlignVCenter
                                text: (_tile.video ? "▶ " : "") + root.baseName(_tile.modelData)
                                font.pixelSize: 10
                                color: "#ffffff"
                                elide: Text.ElideMiddle
                            }
                        }
                    }
                    MouseArea {
                        id: _tileMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: _current.act(["omarchy", "theme", "bg", "set", _tile.modelData])
                    }
                }
            }
        }
        Note {
            visible: _list.lines.length === 0
            text: "This theme has no backgrounds. Put images or videos in the backgrounds folder."
        }
        Note { text: "Backgrounds belong to the Omarchy theme; clicking one runs “omarchy theme bg set”. Video previews come from Omarchy's background switcher cache." }
    }
}
