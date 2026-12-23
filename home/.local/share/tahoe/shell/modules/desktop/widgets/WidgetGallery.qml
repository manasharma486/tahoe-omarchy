// Derived from lickintosh src/ui/widgets/WidgetGallery.qml (GPL-3.0-or-later), modified 2026-12-23 for tahoe-shell.
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as Controls
import Quickshell
import Quickshell.Wayland
import qs.components
import qs.services

Scope {
    id: root

    readonly property bool opened: WidgetState.galleryZone !== ""
    readonly property bool locked: WidgetState.galleryZone === "desktop" && WidgetState.layoutLocked
    property bool saveError: false
    readonly property string zoneHint: saveError ? "Could not save the layout lock."
        : locked ? "Layout locked. Unlock to add widgets."
        : WidgetState.galleryZone === "desktop" ? "Click or drag to add to the desktop." : "Click to add to Notification Centre."
    function toggleLock() { saveError = !ShellConfig.setWidgetLock(!locked) }


    readonly property bool desktop: WidgetState.galleryZone === "desktop"
    readonly property color muted: Qt.alpha(Theme.textPrimary, 0.72)
    readonly property color ink: {
        function linear(v) { return v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4) }
        const c = Theme.accent
        return 0.2126 * linear(c.r) + 0.7152 * linear(c.g) + 0.0722 * linear(c.b) > 0.179 ? "black" : "white"
    }

    component Pill: Rectangle {
        id: button
        required property string label
        property bool selected: false
        property bool danger: false
        property var category: null
        signal pressed()
        implicitWidth: caption.implicitWidth + 22
        implicitHeight: 29
        radius: category ? 9 : 15
        opacity: enabled ? 1 : 0.55
        color: selected ? Theme.accent : click.containsMouse ? Theme.fillControl : Theme.fillRow
        border.color: activeFocus ? Theme.accent : Theme.controlRim
        Behavior on color { ColorAnimation { duration: ShellMotion.fade(0.6) } }
        activeFocusOnTab: true
        Accessible.role: Accessible.Button
        Accessible.name: label
        Accessible.onPressAction: if (enabled) pressed()
        Keys.onSpacePressed: pressed()
        Keys.onReturnPressed: pressed()
        Rectangle {
            visible: !!button.category
            x: 6
            anchors.verticalCenter: parent.verticalCenter
            width: 21; height: 21; radius: 6
            color: button.category ? button.category.tint : "transparent"
            CFVI {
                anchors.centerIn: parent
                size: 14
                icon: button.category ? button.category.icon : "notch/columns.svg"
                colorized: !button.category || button.category.type !== "weather"
            }
        }
        Text {
            id: caption
            anchors.verticalCenter: parent.verticalCenter
            x: button.category ? 35 : 0
            width: parent.width - x
            horizontalAlignment: button.category ? Text.AlignLeft : Text.AlignHCenter
            elide: Text.ElideRight
            text: button.label
            textFormat: Text.PlainText
            font.family: Theme.fontFamily
            font.pixelSize: 12
            font.weight: Font.Medium
            color: button.selected ? root.ink : button.danger ? (Theme.isLight ? "#b52221" : "#ff827c") : Theme.textPrimary
        }
        MouseArea {
            id: click
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: button.pressed()
        }
    }

    component Scroller: Flickable {
        id: viewport
        clip: true
        contentWidth: width
        boundsBehavior: Flickable.StopAtBounds
        Controls.ScrollBar.vertical: Controls.ScrollBar {
            policy: viewport.contentHeight > viewport.height ? Controls.ScrollBar.AlwaysOn : Controls.ScrollBar.AlwaysOff
        }
    }

    // A disconnected output destroys its layer surface. Create a fresh one
    // on the fallback display and again when the preferred output returns.
    Variants {
        model: root.opened && WidgetState.targetScreen ? [WidgetState.targetScreen] : []
        PanelWindow {
            id: win
            required property var modelData
            screen: modelData
            WlrLayershell.namespace: "tahoe-widgets-gallery"
            WlrLayershell.layer: WlrLayer.Top
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
            exclusionMode: ExclusionMode.Normal
            anchors.left: true
            margins.left: screen && screen.width < 720 ? 8 : 20
            implicitWidth: Math.max(1, Math.min(820, (screen ? screen.width : 900) - 2 * margins.left))
            implicitHeight: Math.max(1, Math.min(620, (screen ? screen.height : 780) - (screen && screen.height < 360 ? 40 : 112)))
            color: "transparent"

            property string category: "all"
            property bool overflowOpen: false
            readonly property bool sidebar: width >= 620
            readonly property bool compact: width < 490
            readonly property var filtered: WidgetRegistry.types.filter(t =>
                (!sidebar || category === "all" || t.type === category)
                && t.title.toLowerCase().includes(search.text.trim().toLowerCase()))
            readonly property var hiddenWidgets: WidgetState.desktop.filter(w =>
                !WidgetState.desktopView.some(v => v.id === w.id))
            onFilteredChanged: if (catalog) catalog.contentY = 0
            onHiddenWidgetsChanged: if (!hiddenWidgets.length) overflowOpen = false

            Rectangle {
                anchors.fill: parent
                color: Theme.isGlass ? Theme.window : Theme.panel
                radius: 18
                border.color: Theme.panelRim
                Keys.onEscapePressed: {
                    if (win.overflowOpen) win.overflowOpen = false
                    else WidgetState.closeGallery()
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 8
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        Text {
                            visible: !win.compact
                            text: win.overflowOpen ? "Hidden widgets" : I18n.tr("All Widgets")
                            font.family: Theme.fontDisplay
                            font.pixelSize: 16
                            font.weight: Font.DemiBold
                            color: Theme.textPrimary
                        }
                        Item { Layout.fillWidth: true }
                        Pill {
                            visible: root.desktop && win.hiddenWidgets.length > 0
                            selected: win.overflowOpen
                            label: win.overflowOpen ? "Back" : "Hidden (" + win.hiddenWidgets.length + ")"
                            onPressed: win.overflowOpen = !win.overflowOpen
                        }
                        Pill {
                            visible: root.desktop
                            enabled: ShellConfig.ready && WidgetState.ready
                            selected: root.locked
                            label: root.locked ? "Unlock layout" : "Lock layout"
                            onPressed: root.toggleLock()
                        }
                        Pill {
                            label: I18n.tr("Done")
                            selected: true
                            onPressed: WidgetState.closeGallery()
                        }
                    }
                    Rectangle {
                        visible: !win.overflowOpen
                        Layout.fillWidth: true
                        implicitHeight: 32
                        radius: 10
                        color: Theme.fillControl
                        border.color: search.activeFocus ? Theme.accent : Theme.controlRim
                        TextInput {
                            id: search
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            verticalAlignment: TextInput.AlignVCenter
                            color: Theme.textPrimary
                            font.family: Theme.fontFamily
                            font.pixelSize: 13
                            selectByMouse: true
                            focus: true
                            clip: true
                            Text {
                                visible: !search.text && !search.preeditText
                                anchors.verticalCenter: parent.verticalCenter
                                text: I18n.tr("Search Widgets")
                                color: root.muted
                                font: search.font
                            }
                        }
                    }

                    RowLayout {
                        visible: !win.overflowOpen
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.minimumHeight: 0
                        spacing: 12
                        Scroller {
                            visible: win.sidebar
                            Layout.preferredWidth: 192
                            Layout.fillHeight: true
                            contentHeight: categories.height
                            Column {
                                id: categories
                                width: parent.width - 12
                                spacing: 4
                                Repeater {
                                    model: [{type: "all", title: I18n.tr("All Widgets"), tint: "#8e8e93", icon: "notch/columns.svg"}].concat(WidgetRegistry.types)
                                    Pill {
                                        required property var modelData
                                        width: categories.width
                                        category: modelData
                                        label: modelData.title
                                        selected: win.category === modelData.type
                                        onPressed: win.category = modelData.type
                                    }
                                }
                            }
                        }
                        Scroller {
                            id: catalog
                            Layout.fillHeight: true
                            Layout.fillWidth: true
                            contentHeight: listing.height
                            Column {
                                id: listing
                                width: Math.max(1, catalog.width - 12)
                                spacing: 16
                                Text {
                                    visible: !win.filtered.length
                                    text: I18n.tr("No Widgets Found")
                                    color: root.muted
                                    font.family: Theme.fontFamily
                                }
                                Repeater {
                                    model: win.filtered

                                    delegate: ColumnLayout {
                                        id: section
                                        required property var modelData
                                        width: listing.width
                                        spacing: 8

                                        Text {
                                            text: section.modelData.title
                                            textFormat: Text.PlainText
                                            color: Theme.textPrimary
                                            font.pixelSize: 13
                                            font.weight: Font.Bold
                                            font.family: Theme.fontFamily
                                            renderType: Text.NativeRendering
                                        }

                                        Rectangle {
                                            Layout.fillWidth: true
                                            Layout.preferredHeight: 1
                                            color: Theme.separator
                                        }

                                        Flow {
                                            Layout.fillWidth: true
                                            Layout.preferredHeight: childrenRect.height
                                            spacing: WidgetState.gap

                                            Repeater {
                                                model: WidgetRegistry.tilesOf(section.modelData.type)

                                                delegate: Column {
                                                    id: tile
                                                    required property var modelData
                                                    readonly property real factor: Math.min(1, Math.max(1, listing.width) / 320)
                                                    readonly property var dims: WidgetState.sizeOf(tile.modelData.size)

                                                    spacing: 6

                                                    Item {
                                                        id: face
                                                        width: tile.dims.w * tile.factor
                                                        height: tile.dims.h * tile.factor

                                                        Drag.active: !root.locked && dragHandler.active
                                                        Drag.dragType: Drag.Automatic
                                                        Drag.supportedActions: Qt.CopyAction
                                                        Drag.proposedAction: Qt.CopyAction
                                                        Drag.mimeData: ({ "text/plain": "widget:" + section.modelData.type + ":" + tile.modelData.size + ":" + tile.modelData.variant + ":" + WidgetState.galleryTheme })
                                                        Drag.hotSpot.x: face.width / 2
                                                        Drag.hotSpot.y: face.height / 2

                                                        Rectangle {
                                                            anchors.fill: parent
                                                            visible: WidgetState.galleryTheme === "glass"
                                                            radius: 22 * tile.factor
                                                            color: Theme.isLight ? "#636976" : "#3c414b"
                                                        }
                                                        WidgetView {
                                                            enabled: false
                                                            transformOrigin: Item.TopLeft
                                                            scale: tile.factor
                                                            opacity: root.locked ? 0.65 : 1
                                                            widgetData: ({ id: "preview", type: section.modelData.type, variant: tile.modelData.variant, size: tile.modelData.size, theme: WidgetState.galleryTheme })
                                                        }

                                                        Rectangle {
                                                            anchors.fill: parent
                                                            radius: 22
                                                            color: !root.locked && tileArea.containsMouse ? Qt.rgba(1, 1, 1, 0.10) : "transparent"
                                                        }

                                                        Rectangle {
                                                            anchors.top: parent.top
                                                            anchors.right: parent.right
                                                            anchors.margins: 8
                                                            width: 24
                                                            height: 24
                                                            radius: 12
                                                            color: Theme.accent
                                                            visible: !root.locked && tileArea.containsMouse

                                                            Text {
                                                                anchors.centerIn: parent
                                                                text: "+"
                                                                color: root.ink
                                                                font.pixelSize: 18
                                                                font.family: Theme.fontFamily
                                                                renderType: Text.NativeRendering
                                                            }
                                                        }

                                                        MouseArea {
                                                            id: tileArea
                                                            anchors.fill: parent
                                                            hoverEnabled: true
                                                            cursorShape: root.locked ? Qt.ForbiddenCursor : Qt.PointingHandCursor
                                                            onPressed: if (!root.locked) face.grabToImage(function(result) { face.Drag.imageSource = result.url }, Qt.size(face.width, face.height))
                                                            onClicked: if (!root.locked) WidgetState.addWidget(WidgetState.galleryZone, section.modelData.type, tile.modelData.size, tile.modelData.variant, WidgetState.galleryTheme)
                                                        }

                                                        DragHandler {
                                                            id: dragHandler
                                                            enabled: !root.locked && root.desktop
                                                            target: null
                                                            grabPermissions: PointerHandler.CanTakeOverFromAnything
                                                        }
                                                    }

                                                    Text {
                                                        width: tile.dims.w * tile.factor
                                                        horizontalAlignment: Text.AlignHCenter
                                                        text: tile.modelData.label
                                                        color: root.muted
                                                        font.pixelSize: 11
                                                        font.family: Theme.fontFamily
                                                        renderType: Text.NativeRendering
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Scroller {
                        id: overflow
                        visible: win.overflowOpen
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        contentHeight: hiddenList.height
                        Column {
                            id: hiddenList
                            width: Math.max(1, overflow.width - 12)
                            spacing: 8
                            Text {
                                width: parent.width
                                text: "These widgets return when more space is available. A group lock affects every member."
                                wrapMode: Text.WordWrap
                                font.family: Theme.fontFamily
                                font.pixelSize: 13
                                color: root.muted
                            }
                            Repeater {
                                model: win.hiddenWidgets
                                RowLayout {
                                    id: hidden
                                    required property var modelData
                                    readonly property bool locked: WidgetState.locked(modelData.id)
                                    readonly property var info: WidgetRegistry.info(WidgetRegistry.resolve(modelData).type)
                                    property bool confirming: false
                                    width: hiddenList.width
                                    spacing: 6
                                    Text {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        text: (hidden.info ? hidden.info.title : hidden.modelData.type) + " · "
                                            + (WidgetRegistry.sizeLabels[hidden.modelData.size] || hidden.modelData.size)
                                            + " (" + hidden.modelData.x + ", " + hidden.modelData.y + ")"
                                        textFormat: Text.PlainText
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 13
                                        color: Theme.textPrimary
                                        elide: Text.ElideRight
                                    }
                                    Pill {
                                        enabled: !root.locked
                                        label: hidden.confirming ? "Cancel" : (hidden.locked ? "Unlock" : "Lock") + (hidden.modelData.group ? " group" : "")
                                        onPressed: {
                                            if (hidden.confirming) hidden.confirming = false
                                            else WidgetState.setLocked(hidden.modelData.id, !hidden.locked)
                                        }
                                    }
                                    Pill {
                                        visible: !hidden.locked
                                        label: hidden.confirming ? "Confirm" : "Remove"
                                        danger: true
                                        onPressed: {
                                            if (hidden.confirming) WidgetState.removeWidget("desktop", hidden.modelData.id)
                                            else hidden.confirming = true
                                        }
                                    }
                                }
                            }
                        }
                    }

                    RowLayout {
                        visible: !win.overflowOpen || root.saveError
                        Layout.fillWidth: true
                        spacing: 5
                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: root.zoneHint
                            visible: !win.compact || root.locked || root.saveError
                            font.family: Theme.fontFamily
                            font.pixelSize: 12
                            color: root.muted
                            elide: Text.ElideRight
                        }
                        Repeater {
                            model: ["glass", "light", "dark"]
                            Pill {
                                required property string modelData
                                visible: !root.locked && !win.overflowOpen
                                label: I18n.tr(modelData[0].toUpperCase() + modelData.slice(1))
                                selected: WidgetState.galleryTheme === modelData
                                onPressed: WidgetState.galleryTheme = modelData
                            }
                        }
                    }
                }
            }
        }
    }
}
