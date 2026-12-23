// SPDX-License-Identifier: GPL-3.0-or-later
// tahoe-shell notification centre: a compact month calendar, written 2026-12-23.
// Not derived from lickintosh's widgets (those live in the desktop module).
import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.components.glass
import qs.services

BoxGlass {
    id: root

    // Set by the panel each time it opens, so "today" is never stale.
    property date today: new Date()

    readonly property var loc: Qt.locale()
    readonly property int firstDow: root.loc.firstDayOfWeek === 7 ? 0 : root.loc.firstDayOfWeek
    readonly property int year: root.today.getFullYear()
    readonly property int month: root.today.getMonth()
    readonly property int daysInMonth: new Date(root.year, root.month + 1, 0).getDate()
    // Empty cells before the 1st.
    readonly property int lead: (new Date(root.year, root.month, 1).getDay() - root.firstDow + 7) % 7
    readonly property int rows: Math.ceil((root.lead + root.daysInMonth) / 7)
    readonly property real cell: Math.floor((root.width - 24) / 7)

    implicitHeight: _col.implicitHeight + 24
    Layout.preferredHeight: implicitHeight
    radius: 20
    color: Theme.card

    ColumnLayout {
        id: _col
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 12
        spacing: 4

        Text {
            Layout.leftMargin: 6
            Layout.bottomMargin: 2
            text: root.loc.standaloneMonthName(root.month, Locale.LongFormat) + " " + root.year
            font.pixelSize: 12
            font.weight: Font.Bold
            font.family: Theme.fontFamily
            font.capitalization: Font.AllUppercase
            color: Theme.accent
        }

        Row {
            Repeater {
                model: 7
                delegate: Text {
                    required property int index
                    width: root.cell
                    horizontalAlignment: Text.AlignHCenter
                    text: root.loc.standaloneDayName((root.firstDow + index) % 7, Locale.NarrowFormat)
                    font.pixelSize: 10
                    font.weight: Font.DemiBold
                    font.family: Theme.fontFamily
                    color: Theme.textTertiary
                }
            }
        }

        Grid {
            columns: 7
            Repeater {
                model: root.rows * 7
                delegate: Item {
                    id: _cell
                    required property int index
                    readonly property int day: index - root.lead + 1
                    readonly property bool valid: day >= 1 && day <= root.daysInMonth
                    readonly property bool isToday: valid && day === root.today.getDate()
                    width: root.cell
                    height: 26

                    Rectangle {
                        anchors.centerIn: parent
                        width: 22
                        height: 22
                        radius: 11
                        color: Theme.accent
                        visible: _cell.isToday
                    }

                    Text {
                        anchors.centerIn: parent
                        visible: _cell.valid
                        text: _cell.valid ? _cell.day : ""
                        font.pixelSize: 11
                        font.weight: _cell.isToday ? Font.Bold : Font.Medium
                        font.family: Theme.fontFamily
                        color: _cell.isToday ? Theme.onAccent : Theme.textPrimary
                    }
                }
            }
        }
    }
}
