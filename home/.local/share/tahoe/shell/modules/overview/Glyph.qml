// SPDX-License-Identifier: GPL-3.0-or-later
// tahoe-shell overview: the few symbols the overview needs, drawn from
// rectangles so they depend on no icon file and no font glyph.
//   kind: "plus" | "minus" | "close" | "search" | "grid" | "stack"
import QtQuick
import qs.services

Item {
    id: glyph

    property string kind: "plus"
    property real size: 14
    property color color: Theme.textPrimary
    property real stroke: Math.max(1.5, glyph.size / 9)

    implicitWidth: glyph.size
    implicitHeight: glyph.size
    width: glyph.size
    height: glyph.size

    // plus, minus, close (a plus turned 45 degrees)
    Item {
        anchors.fill: parent
        visible: glyph.kind === "plus" || glyph.kind === "minus" || glyph.kind === "close"
        rotation: glyph.kind === "close" ? 45 : 0

        Rectangle {
            anchors.centerIn: parent
            width: glyph.size * 0.86
            height: glyph.stroke
            radius: height / 2
            color: glyph.color
            antialiasing: true
        }

        Rectangle {
            anchors.centerIn: parent
            visible: glyph.kind !== "minus"
            width: glyph.stroke
            height: glyph.size * 0.86
            radius: width / 2
            color: glyph.color
            antialiasing: true
        }
    }

    // search: a lens and its handle
    Item {
        anchors.fill: parent
        visible: glyph.kind === "search"

        Rectangle {
            x: glyph.size * 0.04
            y: glyph.size * 0.04
            width: glyph.size * 0.66
            height: width
            radius: width / 2
            color: "transparent"
            border.width: glyph.stroke
            border.color: glyph.color
            antialiasing: true
        }

        Rectangle {
            x: glyph.size * 0.60
            y: glyph.size * 0.60 - height / 2
            width: glyph.size * 0.40
            height: glyph.stroke
            radius: height / 2
            color: glyph.color
            antialiasing: true
            transformOrigin: Item.Left
            rotation: 45
        }
    }

    // grid: four windows side by side
    Grid {
        anchors.centerIn: parent
        visible: glyph.kind === "grid"
        columns: 2
        spacing: Math.max(1.5, glyph.size * 0.14)

        Repeater {
            model: 4

            Rectangle {
                width: (glyph.size - Math.max(1.5, glyph.size * 0.14)) / 2
                height: width * 0.82
                radius: Math.max(1, glyph.size * 0.09)
                color: glyph.color
                antialiasing: true
            }
        }
    }

    // stack: a pile of windows
    Item {
        anchors.fill: parent
        visible: glyph.kind === "stack"

        Repeater {
            model: 3

            Rectangle {
                required property int index
                x: glyph.size * 0.10 * index
                y: glyph.size * (0.06 + 0.17 * index)
                width: glyph.size * 0.78
                height: glyph.size * 0.52
                radius: Math.max(1, glyph.size * 0.12)
                color: index === 2 ? glyph.color : Qt.rgba(glyph.color.r, glyph.color.g, glyph.color.b, 0.35 + 0.2 * index)
                antialiasing: true
            }
        }
    }
}
