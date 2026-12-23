// Derived from lickintosh src/ui/topbar/notch/NotchPill.qml (GPL-3.0-or-later), modified 2026-12-23 for tahoe-shell.
// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Quickshell
import qs.components
import qs.services

Item {
    id: root
    property bool peek: false

    readonly property string kind: NotchCtl.kind
    readonly property bool hasKind: root.kind !== "none"


    function _icon(k) {
        switch (k) {
            case "timer":          return "notch/clock.svg"
            case "stopwatch":      return "notch/clock.svg"
            case "alarm":          return "dropdown/clock.svg"
            case "notification":   return "notch/bell.svg"
            case "bluetooth":      return "bluetooth/bluetooth.svg"
            case "gamemode":       return "notch/zap.svg"
            case "focus":          return "dnd.svg"
            case "capture-camera": return "notch/camera.svg"
            case "capture-mic":    return "notch/mic.svg"
            case "capture-screen": return "screenshare.svg"
            default:               return ""
        }
    }

    function _tint(k) {
        switch (k) {
            case "focus":          return "#BF8AFF"
            case "capture-camera": return "#4ADE80"
            case "capture-mic":    return "#FBBF24"
            case "capture-screen": return "#FF453A"
            default:               return "#FFFFFF"
        }
    }

    function _label(k) {
        if (NotchCtl.demoActive && NotchCtl.demoLabels[k] !== undefined) return NotchCtl.demoLabels[k]
        switch (k) {
            case "media":          return MprisState.trackArtist ? (MprisState.trackTitle + " — " + MprisState.trackArtist) : MprisState.trackTitle
            case "timer":          return TimerState.formatRemaining(TimerState.remainingMs)
            case "stopwatch":      return StopwatchState.formatElapsed(StopwatchState.elapsedMs)
            case "alarm":          return I18n.tr("Alarme")
            case "notification":   return NotchState.topUrgent ? (NotchState.topUrgent.title + (NotchState.topUrgent.subtitle ? " — " + NotchState.topUrgent.subtitle : "")) : I18n.tr("Notification")
            case "bluetooth":      return NotchState.topUrgent ? NotchState.topUrgent.title : I18n.tr("Bluetooth")
            case "gamemode":       return "Game Mode"
            case "focus":          return "Focus"
            case "capture-camera": return I18n.tr("Caméra active")
            case "capture-mic":    return "Microphone active"
            case "capture-screen": return "Screen recording"
            default:               return ""
        }
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 10
        anchors.rightMargin: 10
        spacing: 8
        visible: root.hasKind

        Rectangle {
            visible: root.kind === "media"
            Layout.preferredWidth: 14
            Layout.preferredHeight: 14
            Layout.alignment: Qt.AlignVCenter
            radius: 3
            color: "#2A2A2A"
            clip: true
            Image {
                anchors.fill: parent
                source: MprisState.artUrl
                asynchronous: true
                fillMode: Image.PreserveAspectCrop
                visible: MprisState.artUrl !== "" && status === Image.Ready
            }
        }

        CFVI {
            visible: root.kind !== "media" && root.kind !== "none"
            Layout.alignment: Qt.AlignVCenter
            Layout.preferredWidth: 14
            Layout.preferredHeight: 14
            size: 14
            icon: root._icon(root.kind)
            colorized: true
            color: root._tint(root.kind)
        }

        Text {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
            visible: root.peek
            text: root._label(root.kind)
            color: "#FFFFFF"
            font.pixelSize: 12
            font.family: Theme.fontFamily
            elide: Text.ElideRight
            renderType: Text.NativeRendering
        }

        Item {
            Layout.fillWidth: true
            visible: !root.peek
        }

        Row {
            id: wave
            visible: root.kind === "media"
            Layout.alignment: Qt.AlignVCenter
            Layout.preferredHeight: 14
            spacing: 2

            Repeater {
                model: [520, 380, 610, 440]

                delegate: Rectangle {
                    id: bar
                    required property var modelData

                    anchors.verticalCenter: parent.verticalCenter
                    width: 2.5
                    height: 4
                    radius: 1.25
                    color: "#FFFFFF"

                    SequentialAnimation on height {
                        running: wave.visible
                        loops: Animation.Infinite
                        NumberAnimation { to: 14; duration: bar.modelData; easing.type: Easing.InOutSine }
                        NumberAnimation { to: 4; duration: bar.modelData; easing.type: Easing.InOutSine }
                    }
                }
            }
        }
    }
}
