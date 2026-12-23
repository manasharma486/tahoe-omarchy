pragma ComponentBehavior: Bound
import QtQuick
import qs.services

Item {
    id: root
    required property string group
    required property int count
    required property var sample
    readonly property bool expanded: DesktopFiles.expanded === group
    signal contextRequested(real px, real py)

    Rectangle {
        anchors.fill: parent
        anchors.margins: 2
        radius: 12
        color: root.expanded ? Qt.alpha(Theme.accent, 0.38) : mouse.containsMouse ? "#30ffffff" : "transparent"
    }
    Repeater {
        model: Math.min(3, root.count)
        delegate: Rectangle {
            required property int index
            anchors.horizontalCenter: parent.horizontalCenter
            y: 13 + index * 2
            width: 48
            height: 44
            radius: 8
            rotation: index === 0 ? -10 : index === 1 ? 7 : 0
            color: "#bf343945"
            border.color: "#aaffffff"
        }
    }
    Image {
        anchors.horizontalCenter: parent.horizontalCenter
        y: 16
        width: 46
        height: 46
        source: !root.sample.dir && DesktopFiles.isImage(root.sample.name) ? DesktopFiles.urlFor(root.sample.path) : DesktopFiles.iconPathFor(root.sample.name, root.sample.dir)
        fillMode: Image.PreserveAspectFit
        sourceSize: Qt.size(92,92)
        asynchronous: true
    }
    Rectangle {
        x: parent.width / 2 + 10
        y: 6
        width: Math.max(20, badge.implicitWidth + 10)
        height: 20
        radius: 10
        color: "#ee215dbe"
        border.color: "#bfffffff"
        Text {
            id: badge
            anchors.centerIn: parent
            text: root.count
            color: "white"
            font.family: Theme.fontFamily
            font.pixelSize: 11
            font.bold: true
        }
    }
    Text {
        width: parent.width
        y: 69
        text: (root.expanded ? "⌄ " : "› ") + root.group
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
        font.family: Theme.fontFamily
        font.pixelSize: 12
        font.weight: Font.DemiBold
        color: "white"
        style: Text.Outline
        styleColor: "#99000000"
    }
    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.PointingHandCursor
        onClicked: function(event) {
            if (event.button === Qt.RightButton) root.contextRequested(event.x, event.y)
            else DesktopFiles.toggleGroup(root.group)
        }
    }
}
