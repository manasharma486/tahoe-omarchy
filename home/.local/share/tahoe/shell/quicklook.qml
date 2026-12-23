// SPDX-License-Identifier: GPL-3.0-or-later
// Local previews. No clipboard scraping, automatic execution, or persistent history.
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as Controls
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.services

PanelWindow {
    id: win
    WlrLayershell.namespace: "tahoe-quicklook"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
    exclusionMode: ExclusionMode.Ignore
    anchors { left: true; right: true; top: true; bottom: true }
    color: "#49030712"

    property var item: ({})
    property var next: null
    property string loading: ""
    readonly property string kind: item.kind || ""
    readonly property bool busy: worker.running || next !== null || loading !== ""
    readonly property bool folder: kind === "folder"
    readonly property var chosen: folder && item.files && entries.currentIndex >= 0 ? item.files[entries.currentIndex] : null
    readonly property string target: chosen ? chosen.path : item.path || ""
    readonly property color ink: Theme.textPrimary
    readonly property color muted: Theme.textSecondary

    function show(path, page) {
        if (!path || !path.startsWith("/")) return
        next = [path, Math.max(1, page || 1)]
        start()
    }
    function start() {
        if (worker.running || !next) return
        loading = next[0]
        worker.command = ["/usr/bin/python3", "-I", Quickshell.shellDir + "/tools/preview.py", loading, String(next[1])]
        next = null
        worker.running = true
    }
    function openFile() {
        if (!busy && item.path) Quickshell.execDetached(["xdg-open", item.path])
        else return
        Qt.quit()
    }
    function page(delta) {
        if (!busy && item.pages && item.page + delta >= 1 && item.page + delta <= item.pages)
            show(item.path, item.page + delta)
    }

    Component.onCompleted: {
        const m = Hyprland.focusedMonitor
        const output = m && Quickshell.screens.find(s => s.name === m.name)
        if (output) screen = output
        show(Quickshell.env("TAHOE_PREVIEW_PATH") || Quickshell.env("HOME"))
        card.forceActiveFocus()
    }

    IpcHandler {
        target: "quicklook"
        function close(): string { Qt.callLater(Qt.quit); return "ok" }
        function preview(path: string): string {
            if (!path.startsWith("/") || path.includes("\u0000")) return "Use an absolute local path."
            win.show(path)
            return "ok"
        }
        function state(): string { return win.busy ? "loading" : win.kind + " " + (win.item.page || 1) }
    }
    Process {
        id: worker
        stdout: StdioCollector {
            onStreamFinished: {
                if (!win.next) {
                    try { win.item = JSON.parse(text) }
                    catch (e) { win.item = { kind: "info", name: "Quick Look", summary: "Could not load this file." } }
                    entries.currentIndex = win.folder && win.item.files.length ? 0 : -1
                    entries.positionViewAtBeginning()
                    paper.contentY = 0
                }
                win.loading = ""
            }
        }
        onExited: Qt.callLater(win.start)
    }

    MouseArea { anchors.fill: parent; onClicked: Qt.quit() }

    component Label: Text {
        textFormat: Text.PlainText
        font.family: Theme.fontFamily
        font.pixelSize: 13
        color: win.ink
        elide: Text.ElideMiddle
        verticalAlignment: Text.AlignVCenter
    }
    component Action: Rectangle {
        id: button
        property string label
        signal triggered()
        implicitWidth: caption.implicitWidth + 24
        implicitHeight: 30
        radius: 15
        opacity: enabled ? 1 : 0.4
        color: pointer.pressed ? Theme.controlTrack : pointer.containsMouse ? Theme.fillControl : Theme.card
        border.width: 1
        border.color: Theme.controlRim
        Label {
            id: caption
            anchors.centerIn: parent
            text: button.label
            font.weight: Font.Medium
        }
        MouseArea {
            id: pointer
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: button.triggered()
        }
    }
    Rectangle {
        id: card
        focus: true
        anchors.centerIn: parent
        width: Math.max(240, Math.min(win.width - 40, win.folder ? 640 : 894))
        height: Math.max(200, Math.min(win.height - 80, 644))
        radius: 24
        color: Theme.isLight ? "#edfafafd" : Theme.isGlass ? "#e0212329" : Theme.panel
        border.color: Theme.isLight ? "#40000000" : "#52ffffff"
        border.width: 1
        MouseArea { anchors.fill: parent }

        Keys.onPressed: event => {
            event.accepted = true
            if (event.key === Qt.Key_Escape || event.key === Qt.Key_Space ||
                (event.key === Qt.Key_Y && (event.modifiers & Qt.MetaModifier))) Qt.quit()
            else if (win.busy) return
            else if (event.key === Qt.Key_Backspace) win.show(win.item.parent)
            else if (event.key === Qt.Key_Down && win.folder) entries.incrementCurrentIndex()
            else if (event.key === Qt.Key_Up && win.folder) entries.decrementCurrentIndex()
            else if (event.key === Qt.Key_Left && win.item.pages) win.page(-1)
            else if (event.key === Qt.Key_Right && win.item.pages) win.page(1)
            else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Right) {
                if (win.chosen) win.show(win.target)
                else if (event.key !== Qt.Key_Right) win.openFile()
            } else if (win.kind === "text" && (event.key === Qt.Key_Down || event.key === Qt.Key_Up ||
                       event.key === Qt.Key_PageUp || event.key === Qt.Key_PageDown)) {
                const step = (event.key === Qt.Key_Down || event.key === Qt.Key_Up) ? 46 : paper.height * 0.9
                const delta = (event.key === Qt.Key_Up || event.key === Qt.Key_PageUp) ? -step : step
                paper.contentY = Math.max(0, Math.min(paper.contentY + delta, paper.contentHeight - paper.height))
            } else event.accepted = false
        }

        RowLayout {
            id: bar
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 16 }
            spacing: 9
            Rectangle {
                width: 16; height: 16; radius: 8
                Layout.leftMargin: 4; Layout.rightMargin: 4
                color: "#ff5f57"
                Label { anchors.centerIn: parent; visible: closeHover.containsMouse; color: "#631a15"; text: "×"; font.bold: true }
                MouseArea { id: closeHover; anchors.fill: parent; anchors.margins: -4; hoverEnabled: true; onClicked: Qt.quit() }
            }
            Action {
                label: card.width < 440 ? "↑" : "↑  Folder"
                visible: win.item.parent !== undefined && win.item.parent !== win.item.path
                enabled: !win.busy
                onTriggered: win.show(win.item.parent)
            }
            Label {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                font.weight: Font.DemiBold
                font.pixelSize: 15
                text: win.item.name || "Quick Look"
            }
            Action {
                label: win.folder && card.width >= 440 ? "Open in Finder" : "Open"
                enabled: !!win.item.path && !win.busy
                onTriggered: win.openFile()
            }
        }

        Rectangle {
            id: body
            anchors { top: bar.bottom; bottom: footer.top; left: parent.left; right: parent.right; margins: 14 }
            radius: 14
            color: Theme.isLight ? "#69ffffff" : "#3d000000"
            border.width: 1; border.color: Theme.controlRim
            Image {
                id: picture
                anchors.fill: parent; anchors.margins: 12
                visible: !win.busy && win.kind === "image"
                asynchronous: true; cache: false
                fillMode: Image.PreserveAspectFit
                sourceSize: Qt.size(Math.ceil(width * 2), Math.ceil(height * 2))
                source: win.item.image || ""
                autoTransform: true
            }
            Flickable {
                id: paper
                visible: !win.busy && win.kind === "text"
                anchors.fill: parent; anchors.margins: 18
                clip: true; contentWidth: width; contentHeight: document.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                Controls.ScrollBar.vertical: Controls.ScrollBar {}
                Text {
                    id: document
                    width: paper.width - 12
                    color: win.ink
                    font.family: Theme.fontMono
                    font.pixelSize: 14
                    lineHeight: 1.32
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    text: win.item.text || ""
                }
            }
            ListView {
                id: entries
                anchors.fill: parent; anchors.margins: 10
                clip: true; visible: !win.busy && win.folder
                model: win.item.files || []
                boundsBehavior: Flickable.StopAtBounds
                highlightMoveDuration: 0
                Controls.ScrollBar.vertical: Controls.ScrollBar {}
                delegate: Rectangle {
                    id: entry
                    required property var modelData
                    required property int index
                    width: entries.width - 10
                    height: 41; radius: 10
                    color: ListView.isCurrentItem ? Qt.alpha(Theme.accent, 0.28) : over.containsMouse ? Theme.fillHover : "transparent"
                    Image {
                        x: 10; y: 7; width: 27; height: 27
                        source: entry.modelData.folder ? IconResolver.forFolder() : IconResolver.forFile(entry.modelData.name)
                        sourceSize: Qt.size(54, 54)
                        fillMode: Image.PreserveAspectFit
                    }
                    Label {
                        x: 48; width: parent.width - 84; height: parent.height
                        text: entry.modelData.name
                        font.pixelSize: 14
                    }
                    Label { anchors.right: parent.right; anchors.rightMargin: 12; height: parent.height; text: "›"; color: win.muted; font.pixelSize: 19 }
                    MouseArea {
                        id: over
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: win.show(entry.modelData.path)
                    }
                }
            }
            Label {
                anchors.centerIn: parent
                width: parent.width - 40
                horizontalAlignment: Text.AlignHCenter
                visible: win.busy || win.kind === "info" || (win.folder && !entries.count) ||
                         (win.kind === "image" && picture.status === Image.Error)
                text: win.busy ? "Loading…" : win.folder ? (win.item.limited ? "Folder too large to list" : "No visible items")
                      : win.item.message || (!win.item.url && win.item.summary) || "No preview available"
                font.pixelSize: 16
            }
        }

        RowLayout {
            id: footer
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: 21; rightMargin: 21; bottomMargin: 14 }
            spacing: 10
            Label {
                Layout.fillWidth: true
                text: (win.item.summary || "") + (win.item.truncated ? "  ·  First 64 KB" : "")
                color: win.muted
            }
            Action { visible: (win.item.pages || 0) > 1; label: "‹"; enabled: win.item.page > 1; onTriggered: win.page(-1) }
            Label { visible: (win.item.pages || 0) > 1; text: (win.item.page || 1) + " / " + (win.item.pages || 1) }
            Action { visible: (win.item.pages || 0) > 1; label: "›"; enabled: win.item.page < win.item.pages; onTriggered: win.page(1) }
            Label {
                visible: card.width > 500
                text: win.folder ? "Enter to preview" : win.item.date || ""
                color: win.muted
            }
        }
    }
}
