// Derived from lickintosh src/components/CFSlider.qml (GPL-3.0-or-later), modified 2026-12-23 for tahoe-shell.
import Quickshell
import QtQuick
import QtQuick.Controls
import qs.components.glass
import qs.services

Slider {
    id: slider

    property bool autoHideHandle: false
    property color fillColor: (Theme.isGlass || !Theme.themed(slider)) ? "#fff" : Theme.accent
    property Item glassBackdrop: GlassRegistry.lookup(QsWindow.window)
    property bool recentlyChanged: false
    readonly property bool handleShown: !slider.autoHideHandle || slider.pressed || slider.recentlyChanged

    onValueChanged: {
        if (!slider.autoHideHandle) return
        slider.recentlyChanged = true
        hideTimer.restart()
    }

    Component.onCompleted: {
        slider.recentlyChanged = false
        hideTimer.stop()
    }

    Timer {
        id: hideTimer
        interval: 1200
        onTriggered: slider.recentlyChanged = false
    }

    background: Rectangle {
        x: slider.leftPadding
        y: slider.topPadding + slider.availableHeight / 2 - height / 2
        implicitWidth: 200
        implicitHeight: 4
        width: slider.availableWidth
        height: implicitHeight
        radius: 2
        color: Theme.themed(slider) ? Theme.controlTrack : "#30000000"

        Rectangle {
            width: slider.visualPosition * parent.width
            height: parent.height
            color: slider.fillColor
            radius: 2
        }
    }

    // A solid knob (lickintosh drew it as glass over the panel's backdrop).
    handle: Rectangle {
        opacity: slider.handleShown ? 1 : 0
        visible: opacity > 0
        x: slider.leftPadding + Math.min(slider.availableWidth - width, Math.max(0, (slider.visualPosition * (slider.availableWidth - (width)))))
        y: slider.topPadding + slider.availableHeight / 2 - height / 2
        width: slider.pressed ? 27 : 21
        height: slider.pressed ? 17 : 14
        radius: height / 2
        color: slider.pressed ? "#e6e6e6" : "#ffffff"

        Behavior on opacity {
            NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
        }

        Behavior on width {
            NumberAnimation {
                duration: 200
                easing.type: Easing.OutBack
                easing.overshoot: 2
            }
        }
        Behavior on height {
            NumberAnimation {
                duration: 200
                easing.type: Easing.OutBack
                easing.overshoot: 2
            }
        }
    }

    from: 0
    to: 1
    stepSize: 0.01
}
