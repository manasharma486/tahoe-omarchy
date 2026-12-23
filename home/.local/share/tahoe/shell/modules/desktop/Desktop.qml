// Derived from lickintosh src/ui/desktop/DesktopLayer.qml (GPL-3.0-or-later), modified 2026-12-23 for tahoe-shell.
//
// The "desktop" module: desktop widgets and desktop file icons on one
// Bottom-layer surface (namespace tahoe-widgets), above Omarchy's wallpaper and
// below every window.
//
// What changed for tahoe-shell:
//   - The margins come from Hyprland's reserved areas (the Omarchy bar, the
//     dock) instead of a fixed 32 px bar.
//   - On-demand keyboard focus allows Space to preview a selected desktop file.
//   - desktop.showWidgets / desktop.showIcons switch the two halves off.
//   - A default layout is placed on first run; auto-placed icons keep clear of
//     the widgets; an edit mode adds a remove badge to each widget.
//   - IpcHandler "desktop": gallery, edit, reload.
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.services
import qs.modules.desktop.widgets
import qs.components.glass

Scope {
    id: root

    readonly property bool preview: Quickshell.env("TAHOE_DESKTOP_PREVIEW") === "1"
    readonly property bool showWidgets: ShellConfig.options.desktop.showWidgets
    readonly property bool showIcons: ShellConfig.options.desktop.showIcons
    onShowIconsChanged: if (!showIcons) DesktopFiles.collapse()
    // Edit mode: every widget shows a remove badge. On while the gallery is open.
    property bool editMode: false
    readonly property bool editing: root.editMode || WidgetState.galleryZone === "desktop"

    // The gallery shares the desktop output so a drag never crosses a
    // display boundary unexpectedly.
    readonly property var targetScreen: WidgetState.targetScreen

    // ---- Reserved areas (bar, dock) from Hyprland --------------------------
    // `hyprctl monitors -j` gives reserved: [left, top, right, bottom] in
    // logical pixels. Until it answers (or if hyprctl is missing) a bar-sized
    // top margin is assumed.
    property var reserved: ({ left: 0, top: 32, right: 0, bottom: 0 })

    function applyMonitors(text) {
        var list
        try { list = JSON.parse(text) } catch (e) { return }
        if (!Array.isArray(list) || list.length === 0) return
        var name = root.targetScreen ? root.targetScreen.name : ""
        var mon = null
        for (var i = 0; i < list.length; i++) if (list[i].name === name) mon = list[i]
        if (!mon) mon = list[0]
        var r = mon.reserved
        if (!Array.isArray(r) || r.length < 4) return
        var next = { left: Number(r[0]) || 0, top: Number(r[1]) || 0, right: Number(r[2]) || 0, bottom: Number(r[3]) || 0 }
        var cur = root.reserved
        if (cur.left !== next.left || cur.top !== next.top || cur.right !== next.right || cur.bottom !== next.bottom) root.reserved = next
    }

    Process {
        id: monitorsProc
        running: true
        command: ["hyprctl", "monitors", "-j"]
        stdout: StdioCollector { onStreamFinished: root.applyMonitors(text) }
    }

    Timer {
        id: monitorsDebounce
        interval: 400
        onTriggered: monitorsProc.running = true
    }

    Timer {
        interval: 60000
        repeat: true
        running: true
        onTriggered: monitorsProc.running = true
    }

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            var n = event.name
            if (n === "openlayer" || n === "closelayer" || n === "configreloaded" || n.indexOf("monitor") === 0) monitorsDebounce.restart()
        }
    }

    // A bar changing sides can keep its layer surface. Recheck the
    // compositor's reserved rectangle after the configuration is saved.
    // The installer keeps Omarchy files under HOME. Watch both paths if
    // the session redirects application preferences to another root.
    Variants {
        readonly property string standard: Quickshell.env("HOME") + "/.config"
        readonly property string xdg: Quickshell.env("XDG_CONFIG_HOME") || ""
        model: xdg.startsWith("/") && xdg !== standard ? [standard, xdg] : [standard]
        FileView {
            required property string modelData
            path: modelData + "/omarchy/shell.json"
            printErrors: false
            watchChanges: true
            onFileChanged: monitorsDebounce.restart()
        }
    }
    onTargetScreenChanged: monitorsDebounce.restart()
    Connections {
        target: root.targetScreen
        ignoreUnknownSignals: true
        function onWidthChanged() { monitorsDebounce.restart() }
        function onHeightChanged() { monitorsDebounce.restart() }
    }

    // ---- First-run layout ---------------------------------------------------
    // A marker file, not "widgets.json is missing": WidgetState creates that
    // file as soon as anything uses it (the notification centre may be first).
    property bool seedWanted: false

    FileView {
        id: seedMarker
        path: ShellConfig.coreDir + "/desktop-seeded"
        printErrors: false
        blockLoading: true
        onLoadFailed: function(error) {
            if (error === FileViewError.FileNotFound) root.seedWanted = true
        }
    }

    function seedDefaults(areaWidth, areaHeight) {
        if (!root.seedWanted || !WidgetState.ready || !ShellConfig.ready) return
        root.seedWanted = false
        if (WidgetState.desktop.length === 0 && !WidgetState.layoutLocked) {
            var wide = WidgetState.sizeOf("m").w
            var step = WidgetState.step
            var x0 = Math.max(0, areaWidth - wide)
            var wanted = [
                { id: "w_default_clock",    type: "clock",    variant: "analog", size: "s", theme: "glass", x: x0,        y: 0 },
                { id: "w_default_calendar", type: "calendar", variant: "",       size: "s", theme: "glass", x: x0 + step, y: 0 },
                { id: "w_default_weather",  type: "weather",  variant: "",       size: "m", theme: "glass", x: x0,        y: step },
                { id: "w_default_media",    type: "media",    variant: "",       size: "m", theme: "glass", x: x0,        y: step * 2 }
            ]
            WidgetState.desktop = wanted.filter(function(w) {
                var d = WidgetState.sizeOf(w.size)
                return w.x + d.w <= areaWidth && w.y + d.h <= areaHeight
            })
        }
        seedMarker.setText("1\n")
    }

    // tahoe-shell ipc desktop <fn>
    IpcHandler {
        target: "desktop"

        function selected(): string { return root.showIcons ? DesktopFiles.selectedPath() : "" }

        // Opens the widget gallery for the desktop (closes it if it is open).
        function gallery(): string {
            if (WidgetState.galleryZone === "desktop") WidgetState.closeGallery()
            else WidgetState.openGallery("desktop")
            return WidgetState.galleryZone === "desktop" ? "open" : "closed"
        }

        // Toggles edit mode (remove badges on the widgets).
        function edit(): string {
            if (root.editing) {
                root.editMode = false
                if (WidgetState.galleryZone === "desktop") WidgetState.closeGallery()
            } else root.editMode = true
            return root.editing ? "on" : "off"
        }

        // Reads the reserved areas, the picture list and the icons again.
        function reload(): string {
            monitorsProc.running = true
            WidgetState.refreshImages()
            DesktopFiles.refreshDirectory()
            DesktopFiles.scanLaunchers()
            layerLoader.active = false
            layerLoader.active = Qt.binding(function() { return layerLoader.wanted })
            return "ok"
        }

        // add <type> [size] [theme]: e.g. `add clock s`, `add weather m dark`.
        function add(type: string, size: string, theme: string): string {
            var info = WidgetRegistry.info(type)
            if (!info) return "unknown widget: " + type + " (" + WidgetRegistry.types.map(function(t) { return t.type }).join(", ") + ")"
            var variant = WidgetRegistry.resolve({ type: type }).variant
            var sizes = WidgetRegistry.sizesOf(type, variant)
            var s = sizes.indexOf(size) >= 0 ? size : sizes[0]
            var th = theme === "light" || theme === "dark" ? theme : "glass"
            if (WidgetState.layoutLocked) return "locked"
            if (!WidgetState.addWidget("desktop", type, s, variant, th)) return "no space"
            return "added " + type + " " + s + " " + th
        }

        function list(): string {
            return WidgetState.desktopView.map(function(w) { return w.id + " " + w.type + " " + w.size + " " + (w.theme || "glass") + " " + w.x + "," + w.y }).join("\n")
        }

        function overflow(): string {
            var visible = new Set(WidgetState.desktopView.map(w => w.id))
            return WidgetState.desktop.filter(w => !visible.has(w.id)).map(w =>
                w.id + " " + w.type + " " + w.size + (WidgetState.locked(w.id) ? " locked" : "")).join("\n")
        }

        function remove(id: string): string {
            if (!WidgetState.entryOf("desktop", id)) return "no such widget: " + id
            if (!WidgetState.removeWidget("desktop", id)) return "locked"
            return "ok"
        }

        function status(): string {
            return "widgets " + (root.showWidgets ? WidgetState.desktop.length : "off")
                + ", screen " + (root.targetScreen ? root.targetScreen.name : "none")
                + ", area " + WidgetState.areaWidth + "x" + WidgetState.areaHeight
                + ", icons " + (root.showIcons ? (DesktopFiles.dirOk ? DesktopFiles.model.count : "no desktop directory") : "off")
                + ", reserved " + [root.reserved.left, root.reserved.top, root.reserved.right, root.reserved.bottom].join(" ")
                + ", edit " + (root.editing ? "on" : "off")
                + ", layout " + (WidgetState.layoutLocked ? "locked" : "unlocked")
                + ", overflow " + WidgetState.overflow
        }
    }

    // The gallery serves both zones (desktop and notification centre): it
    // follows WidgetState.galleryZone.
    WidgetGallery {
    }

    // A Wayland layer surface cannot change its output in place. Recreate
    // just this surface when the chosen display is unplugged or restored.
    Variants {
        id: layerLoader
        readonly property bool wanted: ShellConfig.ready && root.targetScreen !== null && (root.showWidgets || root.showIcons)
        property bool active: layerLoader.wanted
        model: active ? [root.targetScreen] : []

    PanelWindow {
        id: win

        required property var modelData
        screen: modelData

        WlrLayershell.namespace: "tahoe-widgets"
        // Bottom: above Omarchy's wallpaper (Background), below every window.
        // TAHOE_DESKTOP_PREVIEW=1 is for development only: the surface goes to
        // the Overlay layer and lets clicks through, so a screenshot shows it
        // while windows cover the desktop.
        WlrLayershell.layer: root.preview ? WlrLayer.Overlay : WlrLayer.Bottom
        mask: root.preview ? emptyRegion : null

        Region {
            id: emptyRegion
        }
        WlrLayershell.keyboardFocus: !root.preview && ((root.showIcons && DesktopFiles.model.count > 0) || root.showWidgets || WidgetState.typing || multiEdit.selected.length > 0 || menu.visible) ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore
        color: "transparent"
        anchors { top: true; right: true; bottom: true; left: true }

        IdleInhibitor {
            window: win
            enabled: KeepAwake.enabled
        }

        GlassBackdrop {
            element: "widgets"
        }

        Item {
            id: stage
            anchors.fill: parent
            anchors.topMargin: root.reserved.top + 12
            anchors.leftMargin: root.reserved.left + 16
            anchors.rightMargin: root.reserved.right + 16
            anchors.bottomMargin: root.reserved.bottom + 12

            readonly property real iconW: 96
            readonly property real iconH: 100
            readonly property real iconPad: 8
            readonly property int iconCols: Math.max(1, Math.floor((stage.width - stage.iconPad * 2) / stage.iconW))
            readonly property int iconRows: Math.max(1, Math.floor((stage.height - stage.iconPad * 2) / stage.iconH))

            property var iconCells: ({})
            property var iconPaths: ({})
            property bool groupDragging: false
            property var preview: Object.create(null)
            property real groupDX: 0
            property real groupDY: 0

            property var headers: []
            property var protectedCells: ({})
            property int page: 0
            property int pages: 1
            readonly property bool grouped: DesktopFiles.stacks
            readonly property string grouping: DesktopFiles.stackBy
            readonly property string expanded: DesktopFiles.expanded
            readonly property var widgets: root.showWidgets ? WidgetState.desktopView : []
            readonly property bool iconsEnabled: root.showIcons
            onIconsEnabledChanged: relayout()
            onGroupedChanged: { page = 0; relayout() }
            onGroupingChanged: { page = 0; relayout() }
            onExpandedChanged: { page = 0; relayout() }
            onWidgetsChanged: relayout()
            onPageChanged: relayout()

            // Reclassify date stacks at the next local midnight.
            Timer {
                running: stage.grouped && stage.grouping === "date" && stage.iconsEnabled
                interval: millisecondsToMidnight()
                repeat: true
                function millisecondsToMidnight() {
                    var now = new Date()
                    return new Date(now.getFullYear(), now.getMonth(), now.getDate() + 1).getTime() - now.getTime() + 500
                }
                onTriggered: { interval = millisecondsToMidnight(); stage.relayout() }
            }

            function turnPage(step) {
                DesktopFiles.clearSelection()
                page = (page + step + pages) % pages
            }
            Keys.onSpacePressed: function(event) {
                var path = DesktopFiles.selectedPath()
                if (!path || event.isAutoRepeat || menu.visible || WidgetState.typing || DesktopFiles.renaming !== "") return
                DesktopFiles.quickLook(path)
            }
            Keys.onPressed: function(event) {
                if (event.key !== Qt.Key_G || !(event.modifiers & Qt.ControlModifier) || event.isAutoRepeat ||
                    menu.visible || WidgetState.typing || DesktopFiles.renaming !== "" || multiEdit.active ||
                    multiEdit.selected.length < 2) return
                if (!!(event.modifiers & Qt.ShiftModifier) !== multiEdit.wholeGroup) return
                multiEdit.group()
                event.accepted = true
            }
            Keys.onEscapePressed: {
                menu.close()
                multiEdit.clear()
                DesktopFiles.collapse()
            }

            function relayout() { Qt.callLater(stage.place) }
            function place() {
                if (width <= 0 || height <= 0) return
                var cells = [], taken = {}, paths = Object.create(null), result = Object.create(null)
                var entries = [], groups = new Map(), heads = []
                var model = DesktopFiles.model
                for (var n = 0; iconsEnabled && n < model.count; n++) {
                    var name = model.get(n, "fileName"), path = model.get(n, "filePath")
                    if (!name || !path) continue
                    var file = { name: name, path: path, dir: model.get(n, "fileIsDir") }
                    if (!grouped) entries.push(file)
                    else {
                        var key = DesktopFiles.groupOf(name, file.dir, model.get(n, "fileModified"))
                        if (!groups.has(key)) groups.set(key, [])
                        groups.get(key).push(file)
                        if (DesktopFiles.renaming === path && expanded !== key) {
                            DesktopFiles.expanded = key
                            return
                        }
                    }
                }
                groups.forEach(function(files, key) {
                    entries.push({ group: key, count: files.length, sample: files[0] })
                    if (expanded === key) entries = entries.concat(files)
                })

                // Reserve the actual widget rectangles before considering either
                // saved icons or new items. Cells are ordered down, then left.
                for (var c = 0; c < iconCols; c++) {
                    for (var r = 0; r < iconRows; r++) {
                        var cx = cellX(c), cy = cellY(r)
                        if (WidgetState.collides(widgets, "", cx, cy, iconW, iconH)) taken[c + "," + r] = true
                        else cells.push({ col: c, row: r })
                    }
                }
                protectedCells = Object.assign({}, taken)
                pages = Math.max(1, Math.ceil(entries.length / Math.max(1, cells.length)))
                if (page >= pages) page = pages - 1
                var pinned = Object.create(null), rest = []
                if (!grouped) {
                    for (var pos of WidgetState.iconPositions) pinned[pos.name] = pos
                }
                for (var entry of entries) {
                    var saved = pinned[entry.name]
                    if (saved && saved.col >= 0 && saved.row >= 0 && saved.col < iconCols && saved.row < iconRows &&
                            !taken[saved.col + "," + saved.row]) {
                        taken[saved.col + "," + saved.row] = true
                        if (!page) { result[entry.name] = saved; paths[entry.name] = entry.path }
                    } else rest.push(entry)
                }
                var free = cells.filter(function(cell) { return !taken[cell.col + "," + cell.row] })
                var offset = page ? free.length + (page - 1) * cells.length : 0
                if (page) free = cells
                for (var i = 0; i < free.length && offset + i < rest.length; i++) {
                    var item = rest[offset + i]
                    if (item.group) heads.push(Object.assign({}, item, free[i]))
                    else {
                        result[item.name] = free[i]
                        paths[item.name] = item.path
                    }
                }
                headers = heads
                iconPaths = paths
                iconCells = result
                var valid = DesktopFiles.selection.filter(function(path) {
                    return paths[DesktopFiles.nameOfPath(path)] === path || DesktopFiles.renaming === path
                })
                if (valid.length !== DesktopFiles.selection.length) DesktopFiles.selectMany(valid)
            }

            function cellX(col) {
                return stage.width - stage.iconPad - (col + 1) * stage.iconW
            }

            function cellY(row) {
                return stage.iconPad + row * stage.iconH
            }

            function cellFromCenter(centerX, centerY) {
                return {
                    col: Math.min(stage.iconCols - 1, Math.max(0, Math.round((stage.width - stage.iconPad - centerX) / stage.iconW - 0.5))),
                    row: Math.min(stage.iconRows - 1, Math.max(0, Math.round((centerY - stage.iconPad - stage.iconH / 2) / stage.iconH)))
                }
            }

            function commitCells(overrides) {
                if (grouped || pages > 1) return
                var list = WidgetState.iconPositions.filter(function(p) {
                    return !Object.prototype.hasOwnProperty.call(overrides, p.name)
                })
                for (var extra in overrides) {
                    list.push({ name: extra, col: overrides[extra].col, row: overrides[extra].row })
                }
                WidgetState.setIconPositions(list)
            }

            function selectedNames() {
                var names = []
                for (var name in stage.iconPaths) {
                    if (DesktopFiles.isSelected(stage.iconPaths[name])) names.push(name)
                }
                return names
            }

            function nearestAvoiding(blocked, col, row) {
                var best = null
                for (var c = 0; c < stage.iconCols; c++) {
                    for (var r = 0; r < stage.iconRows; r++) {
                        if (blocked[c + "," + r]) continue
                        var dist = (c - col) * (c - col) + (r - row) * (r - row)
                        if (best === null || dist < best.dist) best = { col: c, row: r, dist: dist }
                    }
                }
                return best || { col: col, row: row }
            }

            function computeDrop(name, centerX, centerY) {
                var group = stage.selectedNames()
                if (group.indexOf(name) < 0) group = [name]
                var inGroup = Object.create(null)
                group.forEach(function(member) { inGroup[member] = true })
                var origin = stage.iconCells[name]
                var target = stage.cellFromCenter(centerX, centerY)
                var occupant = {}
                for (var other in stage.iconCells) {
                    if (inGroup[other]) continue
                    occupant[stage.iconCells[other].col + "," + stage.iconCells[other].row] = other
                }
                var claimed = Object.assign({}, stage.protectedCells)
                var overrides = Object.create(null)
                var displaced = []
                var ordered = [name].concat(group.filter(function(member) { return member !== name }))
                ordered.forEach(function(member) {
                    var from = stage.iconCells[member]
                    var col = member === name ? target.col : Math.min(stage.iconCols - 1, Math.max(0, from.col + target.col - origin.col))
                    var row = member === name ? target.row : Math.min(stage.iconRows - 1, Math.max(0, from.row + target.row - origin.row))
                    var spot = claimed[col + "," + row] ? stage.nearestAvoiding(claimed, col, row) : { col: col, row: row }
                    var key = spot.col + "," + spot.row
                    claimed[key] = true
                    overrides[member] = { col: spot.col, row: spot.row }
                    if (occupant[key] !== undefined) {
                        displaced.push({ name: occupant[key], prefer: from })
                        delete occupant[key]
                    }
                })
                var blocked = {}
                for (var key in claimed) blocked[key] = true
                for (var k in occupant) blocked[k] = true
                displaced.forEach(function(entry) {
                    var home = stage.iconCells[entry.name]
                    var spot = !blocked[entry.prefer.col + "," + entry.prefer.row] ? { col: entry.prefer.col, row: entry.prefer.row } : stage.nearestAvoiding(blocked, home.col, home.row)
                    blocked[spot.col + "," + spot.row] = true
                    overrides[entry.name] = spot
                })
                return overrides
            }

            function dropIcon(name, centerX, centerY) {
                var overrides = stage.computeDrop(name, centerX, centerY)
                stage.commitCells(overrides)
                stage.preview = Object.create(null)
                stage.groupDragging = false
                stage.groupDX = 0
                stage.groupDY = 0
            }

            function nearestFreeCell(skip, col, row, extra) {
                var occupied = Object.assign({}, stage.protectedCells)
                for (var other in stage.iconCells) {
                    if (skip[other]) continue
                    occupied[stage.iconCells[other].col + "," + stage.iconCells[other].row] = true
                }
                for (var k = 0; k < extra.length; k++) occupied[extra[k].col + "," + extra[k].row] = true
                var best = null
                for (var c = 0; c < stage.iconCols; c++) {
                    for (var r = 0; r < stage.iconRows; r++) {
                        if (occupied[c + "," + r]) continue
                        var dist = (c - col) * (c - col) + (r - row) * (r - row)
                        if (best === null || dist < best.dist) best = { col: c, row: r, dist: dist }
                    }
                }
                return best || { col: col, row: row }
            }

            property bool settled: false

            // DesktopFiles' menu, without the file entries when there are no
            // icons (switched off, or no desktop directory), and with the
            // widget entries only when widgets are on.
            function desktopMenu() {
                var files = root.showIcons && DesktopFiles.dirOk
                var out = []
                DesktopFiles.desktopMenu().forEach(function(e) {
                    var a = e.action || ""
                    var fileEntry = a === "stacks" || a === "new-folder" || a === "new-file" || a === "cleanup" || a === "hidden" || (e.children !== undefined && a === "")
                    if (fileEntry && !files) return
                    if (a === "edit" && !root.showWidgets) return
                    if (e.separator && (out.length === 0 || out[out.length - 1].separator)) return
                    out.push(e.label !== undefined ? Object.assign({}, e, { label: I18n.tr(e.label) }) : e)
                })
                if (root.showWidgets) out.push({label: WidgetState.layoutLocked ? "Unlock All Widgets" : "Lock All Widgets", action: "toggle-layout"})
                if (files && pages > 1) out.push({ label: "Next page (" + (page + 1) + "/" + pages + ")", action: "page" })
                if (files && expanded) out.push({ label: "Collapse Stacks", action: "collapse" })
                while (out.length > 0 && out[out.length - 1].separator) out.pop()
                return out
            }

            Timer {
                interval: 700
                running: true
                onTriggered: {
                    root.seedDefaults(stage.width, stage.height)
                    stage.settled = true
                }
            }

            function publishLayout() {
                var out = []
                for (var i = 0; i < DesktopFiles.model.count; i++) {
                    var name = DesktopFiles.model.get(i, "fileName")
                    var cell = stage.iconCells[name]
                    if (cell === undefined) continue
                    out.push({
                        name: name,
                        path: DesktopFiles.model.get(i, "filePath"),
                        isDir: DesktopFiles.model.get(i, "fileIsDir"),
                        x: stage.x + stage.cellX(cell.col),
                        y: stage.y + stage.cellY(cell.row),
                        w: stage.iconW,
                        h: stage.iconH
                    })
                }
                DesktopFiles.layout = out
            }

            onIconCellsChanged: stage.publishLayout()
            onWidthChanged: stage.relayout()
            onHeightChanged: stage.relayout()
            onXChanged: stage.publishLayout()
            onYChanged: stage.publishLayout()
            Component.onDestruction: DesktopFiles.layout = []

            onIconColsChanged: stage.relayout()
            onIconRowsChanged: stage.relayout()
            Component.onCompleted: stage.relayout()

            Connections {
                target: DesktopFiles.model

                function onCountChanged() { stage.relayout() }
                function onModelReset() { stage.relayout() }
                function onRowsInserted() { stage.relayout() }
                function onRowsRemoved() { stage.relayout() }
                function onDataChanged() { stage.relayout() }
                function onLayoutChanged() { stage.relayout() }
            }

            Connections {
                target: WidgetState

                function onIconPositionsChanged() { stage.relayout() }

            }

            Binding {
                target: WidgetState
                property: "areaWidth"
                value: stage.width
            }

            Binding {
                target: WidgetState
                property: "areaHeight"
                value: stage.height
            }

            MouseArea {
                id: backdrop

                property real startX: 0
                property real startY: 0
                property var baseSelection: []
                property bool banding: false

                anchors.fill: parent
                acceptedButtons: Qt.LeftButton | Qt.RightButton

                function updateBand(mouse) {
                    var x1 = Math.min(backdrop.startX, mouse.x)
                    var y1 = Math.min(backdrop.startY, mouse.y)
                    var x2 = Math.max(backdrop.startX, mouse.x)
                    var y2 = Math.max(backdrop.startY, mouse.y)
                    band.x = x1
                    band.y = y1
                    band.width = x2 - x1
                    band.height = y2 - y1
                    var picked = backdrop.baseSelection.slice()
                    for (var name in stage.iconCells) {
                        var cell = stage.iconCells[name]
                        var left = stage.cellX(cell.col) + 6
                        var top = stage.cellY(cell.row) + 4
                        var hit = left < x2 && left + stage.iconW - 12 > x1 && top < y2 && top + stage.iconH - 8 > y1
                        var path = stage.iconPaths[name]
                        if (hit && picked.indexOf(path) < 0) picked.push(path)
                    }
                    DesktopFiles.selectMany(picked)
                }

                onPressed: function(mouse) {
                    stage.forceActiveFocus()
                    multiEdit.clear()
                    DesktopFiles.renaming = ""
                    if (mouse.button === Qt.RightButton) {
                        DesktopFiles.clearSelection()
                        menu.target = { kind: "desktop" }
                        menu.openAt(mouse.x + stage.x, mouse.y + stage.y, stage.desktopMenu())
                        return
                    }
                    if (root.editMode) root.editMode = false
                    backdrop.startX = mouse.x
                    backdrop.startY = mouse.y
                    backdrop.baseSelection = (mouse.modifiers & Qt.ControlModifier) ? DesktopFiles.selection.slice() : []
                    if (!(mouse.modifiers & Qt.ControlModifier)) DesktopFiles.clearSelection()
                }
                onPositionChanged: function(mouse) {
                    if (!pressed || pressedButtons !== Qt.LeftButton) return
                    if (!backdrop.banding && Math.abs(mouse.x - backdrop.startX) + Math.abs(mouse.y - backdrop.startY) < 6) return
                    backdrop.banding = true
                    backdrop.updateBand(mouse)
                }
                onReleased: backdrop.banding = false
                onWheel: function(event) {
                    if (stage.pages > 1 && event.angleDelta.y) stage.turnPage(event.angleDelta.y < 0 ? 1 : -1)
                }
            }

            Repeater {
                model: stage.headers
                delegate: StackIcon {
                    required property var modelData
                    group: modelData.group
                    count: modelData.count
                    sample: modelData.sample
                    width: stage.iconW
                    height: stage.iconH
                    x: stage.cellX(modelData.col)
                    y: stage.cellY(modelData.row)
                    onContextRequested: function(px, py) {
                        menu.target = { kind: "desktop" }
                        var p = mapToItem(menu, px, py)
                        menu.openAt(p.x, p.y, [{ label: (stage.expanded === group ? "Collapse " : "Expand ") + group,
                            action: "group:" + group }, { separator: true }].concat(stage.desktopMenu()))
                    }
                }
            }

            Repeater {
                model: root.showIcons ? DesktopFiles.model : null

                delegate: DesktopIcon {
                    id: icon

                    required property var fileSize
                    required property var fileModified

                    onFileNameChanged: Qt.callLater(stage.relayout)

                    readonly property var shownCell: (!icon.selected && stage.preview[icon.fileName]) ? stage.preview[icon.fileName] : (stage.iconCells[icon.fileName] || ({ col: 0, row: 0 }))

                    cellX: stage.cellX(icon.shownCell.col)
                    cellY: stage.cellY(icon.shownCell.row)
                    cellWidth: stage.iconW
                    cellHeight: stage.iconH
                    instant: icon.selected && stage.groupDragging
                    visible: !!stage.iconCells[icon.fileName]
                    movable: !stage.grouped && stage.pages === 1
                    animate: stage.settled && !stage.grouped && ShellMotion.motionScale > 0
                    followX: icon.selected && !icon.dragActive && stage.groupDragging ? stage.groupDX : 0
                    followY: icon.selected && !icon.dragActive && stage.groupDragging ? stage.groupDY : 0

                    onDragMoved: function(dx, dy) {
                        stage.groupDragging = true
                        stage.groupDX = dx
                        stage.groupDY = dy
                        stage.preview = stage.computeDrop(icon.fileName, icon.cellX + dx + icon.width / 2, icon.cellY + dy + icon.height / 2)
                    }
                    onDropped: function(centerX, centerY) { stage.dropIcon(icon.fileName, centerX, centerY) }
                    onContextRequested: function(x, y) {
                        if (!icon.selected) DesktopFiles.selectOnly(icon.filePath)
                        menu.target = {
                            kind: "icon",
                            path: icon.filePath,
                            name: icon.fileName,
                            isDir: icon.fileIsDir,
                            size: icon.fileSize,
                            modified: icon.fileModified
                        }
                        var p = stage.mapToItem(menu, x, y)
                        menu.openAt(p.x, p.y, DesktopFiles.fileMenu(DesktopFiles.selection.length))
                    }
                }
            }

            WidgetSelection { id: multiEdit }
            Connections {
                target: WidgetState
                function onReadyChanged() {
                    if (WidgetState.ready && stage.settled) root.seedDefaults(stage.width, stage.height)
                }
                function onRevisionChanged() { dropGuide.active = false }
                function onGalleryZoneChanged() { dropGuide.active = false }
                function onLayoutLockedChanged() { multiEdit.clear() }
                function onAreaWidthChanged() { multiEdit.cancel() }
                function onAreaHeightChanged() { multiEdit.cancel() }
                function onLayoutKeyChanged() {
                    if (multiEdit.active) multiEdit.cancel()
                    multiEdit.selected = multiEdit.selected.filter(k => !WidgetState.locked(k))
                }
            }

            // The guide has no animation. It shows the exact drop, even on
            // a fast release or when only one member meets an obstacle.
            Repeater {
                model: multiEdit.preview
                Rectangle {
                    required property var modelData
                    x: modelData.x; y: modelData.y
                    width: WidgetState.sizeOf(modelData.size).w
                    height: WidgetState.sizeOf(modelData.size).h
                    radius: 22
                    z: 70
                    color: Qt.alpha(Theme.accent, 0.26)
                    border.width: 2; border.color: Theme.accent
                }
            }

            Repeater {
                model: ScriptModel {
                    values: stage.widgets
                    objectProp: "id"
                }
                delegate: Item {
                    id: slot
                    required property var modelData
                    readonly property var spec: stage.widgets.find(w => w.id === slot.modelData.id) || slot.modelData
                    readonly property var dims: WidgetState.sizeOf(slot.spec.size)
                    readonly property bool locked: WidgetState.locked(slot.spec.id)
                    readonly property bool chosen: multiEdit.selected.includes(slot.spec.id)
                    readonly property bool dragging: multiEdit.active && multiEdit.ids.includes(slot.spec.id)
                    readonly property bool linked: !!slot.spec.group && slot.spec.group === multiEdit.hoverGroup

                    x: slot.spec.x + (slot.dragging ? multiEdit.dx : 0)
                    y: slot.spec.y + (slot.dragging ? multiEdit.dy : 0)
                    z: slot.dragging ? 100 : 0
                    width: slot.dims.w
                    height: slot.dims.h
                    opacity: slot.dragging ? 0.76 : 1

                    // Catch unused clicks before they reach the desktop.
                    MouseArea { anchors.fill: parent; onClicked: multiEdit.clear() }
                    WidgetView { widgetData: slot.spec }

                    Rectangle {
                        visible: slot.chosen || slot.linked || slot.dragging
                        anchors.fill: parent; anchors.margins: -3
                        color: "transparent"; radius: 24
                        border.width: 2
                        border.color: slot.chosen ? Theme.accent : "#99ffffff"
                    }
                    HoverHandler {
                        id: pointer
                        onHoveredChanged: {
                            if (hovered) multiEdit.hoverGroup = slot.spec.group || ""
                            else if (multiEdit.hoverGroup === slot.spec.group) multiEdit.hoverGroup = ""
                        }
                    }
                    Rectangle {
                        visible: (slot.locked || !!slot.spec.group) && (pointer.hovered || root.editing || slot.linked)
                        x: parent.width - 20; y: -5
                        width: 24; height: 24; radius: 12
                        color: "#ed242731"; border.color: "#70ffffff"
                        Text {
                            anchors.centerIn: parent
                            text: slot.locked ? "" : ""
                            color: "white"
                            font.family: Theme.fontMono
                            font.pixelSize: 13
                        }
                    }

                    DragHandler {
                        target: null
                        enabled: !slot.locked
                        acceptedButtons: Qt.LeftButton
                        acceptedModifiers: Qt.NoModifier
                        dragThreshold: 8
                        onActiveChanged: {
                            if (active) {
                                multiEdit.begin(slot.spec)
                                track()
                            } else multiEdit.finish(slot.spec.id)
                        }
                        function track() {
                            if (!active || multiEdit.anchor !== slot.spec.id) return
                            multiEdit.update(centroid.scenePosition.x - centroid.scenePressPosition.x,
                                             centroid.scenePosition.y - centroid.scenePressPosition.y)
                        }
                        onCentroidChanged: track()
                        onCanceled: multiEdit.cancel()
                    }
                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        onPressed: function(mouse) {
                            if (mouse.button === Qt.LeftButton) {
                                if (!slot.locked && (mouse.modifiers & (Qt.ControlModifier | Qt.ShiftModifier))) {
                                    stage.forceActiveFocus()
                                    multiEdit.toggle(slot.spec.id)
                                } else mouse.accepted = false
                                return
                            }
                            if (!slot.chosen && slot.locked) multiEdit.clear()
                            stage.forceActiveFocus()
                            menu.target = { kind: "widget", id: slot.spec.id }
                            var p = mapToItem(menu, mouse.x, mouse.y)
                            menu.openAt(p.x, p.y, multiEdit.entries(slot.spec))
                        }
                    }
                    // Edit mode: remove badge.
                    Rectangle {
                        x: -7
                        y: -7
                        z: 5
                        width: 24
                        height: 24
                        radius: 12
                        color: removeArea.containsMouse ? "#ff453a" : "#d0d0d4"
                        border.width: 1
                        border.color: "#30000000"
                        visible: opacity > 0
                        opacity: root.editing && !slot.locked && !slot.dragging ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: ShellMotion.fade() } }

                        Rectangle {
                            anchors.centerIn: parent
                            width: 10
                            height: 2
                            radius: 1
                            color: removeArea.containsMouse ? "#ffffff" : "#3a3a3c"
                        }

                        MouseArea {
                            id: removeArea
                            anchors.fill: parent
                            anchors.margins: -3
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: WidgetState.removeWidget("desktop", slot.modelData.id)
                        }
                    }
                }
            }

            SelectionBar {
                selection: multiEdit
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 8
                z: 200
            }

            Rectangle {
                id: band
                visible: backdrop.banding
                color: "#30ffffff"
                border.width: 1
                border.color: "#80ffffff"
                radius: 3
                z: 50
            }

            Rectangle {
                id: dropGuide
                property var shape: null
                property int revision: -1
                property real gx: 0
                property real gy: 0
                property bool active: false
                x: dropGuide.gx
                y: dropGuide.gy
                width: dropGuide.shape ? dropGuide.shape.w : 0
                height: dropGuide.shape ? dropGuide.shape.h : 0
                radius: 22
                color: "#30ffffff"
                border.width: 2
                border.color: "#80ffffff"
                opacity: dropGuide.active ? 1 : 0
                visible: opacity > 0
                Behavior on opacity {
                    NumberAnimation { duration: ShellMotion.fade(); easing.type: Easing.BezierSpline; easing.bezierCurve: ShellMotion.effectsCurve }
                }
            }

            DropArea {
                anchors.fill: parent
                keys: ["text/uri-list"]

                onEntered: function(drag) {
                    drag.accepted = root.showIcons && DesktopFiles.dirOk && drag.hasUrls
                }
                onDropped: function(drop) {
                    if (!drop.hasUrls) return
                    drop.accept(Qt.CopyAction)
                    var names = DesktopFiles.linkNames(drop.urls)
                    if (stage.grouped || stage.pages > 1) return
                    var taken = []
                    var overrides = Object.create(null)
                    for (var i = 0; i < names.length; i++) {
                        var baseCol = Math.min(stage.iconCols - 1, Math.max(0, Math.round((stage.width - stage.iconPad - drop.x) / stage.iconW - 0.5)))
                        var baseRow = Math.min(stage.iconRows - 1, Math.max(0, Math.round((drop.y - stage.iconPad - stage.iconH / 2) / stage.iconH)))
                        var skipNew = {}
                        skipNew[names[i]] = true
                        var spot = stage.nearestFreeCell(skipNew, baseCol, baseRow, taken)
                        taken.push(spot)
                        overrides[names[i]] = spot
                    }
                    stage.commitCells(overrides)
                }
            }

            DropArea {
                anchors.fill: parent
                keys: ["text/plain"]

                function parse(drag) {
                    if (!drag.hasText || drag.text.indexOf("widget:") !== 0) return null
                    var parts = drag.text.split(":")
                    if (parts.length !== 5 || !WidgetState.permittedTile(parts[1], parts[2], parts[3], parts[4])) return null
                    return { type: parts[1], size: parts[2], variant: parts[3] || "", theme: parts[4] || "glass" }
                }

                function track(drag) {
                    var spec = parse(drag)
                    if (!spec) return
                    var d = WidgetState.sizeOf(spec.size)
                    var p = WidgetState.snap(spec.size, drag.x - d.w / 2, drag.y - d.h / 2)
                    if (!p) { dropGuide.active = false; return }
                    dropGuide.revision = WidgetState.revision
                    dropGuide.shape = d
                    dropGuide.gx = p.x
                    dropGuide.gy = p.y
                    dropGuide.active = true
                }

                onEntered: function(drag) {
                    drag.accepted = !WidgetState.layoutLocked && WidgetState.galleryZone === "desktop" && parse(drag) !== null
                    if (drag.accepted) track(drag)
                }
                onPositionChanged: function(drag) { track(drag) }
                onExited: dropGuide.active = false
                onDropped: function(drop) {
                    if (!dropGuide.active) return
                    var spec = parse(drop)
                    dropGuide.active = false
                    if (!spec) return
                    if (WidgetState.addWidgetAt("desktop", spec.type, spec.size, spec.variant, dropGuide.gx, dropGuide.gy, spec.theme, dropGuide.revision))
                        drop.accept(Qt.CopyAction)
                }
            }
        }

        Item {
            id: infoLayer
            anchors.fill: parent
            visible: DesktopFiles.infoTarget !== null
            z: 900

            MouseArea {
                anchors.fill: parent
                onPressed: DesktopFiles.infoTarget = null
            }

            Rectangle {
                anchors.centerIn: parent
                width: 320
                height: infoColumn.implicitHeight + 36
                radius: 18
                color: Qt.rgba(0.16, 0.16, 0.18, 0.97)
                border.width: 1
                border.color: Qt.rgba(1, 1, 1, 0.12)

                MouseArea {
                    anchors.fill: parent
                }

                ColumnLayout {
                    id: infoColumn
                    anchors.fill: parent
                    anchors.margins: 18
                    spacing: 8

                    Text {
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: DesktopFiles.infoTarget ? DesktopFiles.labelFor(DesktopFiles.infoTarget.name) : ""
                        elide: Text.ElideMiddle
                        color: "#ffffff"
                        font.pixelSize: 16
                        font.weight: Font.Bold
                        font.family: Theme.fontFamily
                        renderType: Text.NativeRendering
                    }

                    Repeater {
                        model: DesktopFiles.infoTarget ? [
                            { key: "Kind", value: DesktopFiles.kindFor(DesktopFiles.infoTarget.name, DesktopFiles.infoTarget.isDir) },
                            { key: "Size", value: DesktopFiles.infoTarget.isDir ? "—" : DesktopFiles.formatSize(DesktopFiles.infoTarget.size) },
                            { key: "Modified", value: Qt.formatDateTime(DesktopFiles.infoTarget.modified, "d MMM yyyy, HH:mm") },
                            { key: "Where", value: DesktopFiles.infoTarget.path.slice(0, DesktopFiles.infoTarget.path.lastIndexOf("/")) }
                        ] : []

                        delegate: RowLayout {
                            required property var modelData
                            Layout.fillWidth: true
                            spacing: 10

                            Text {
                                Layout.preferredWidth: 64
                                text: modelData.key
                                color: Qt.rgba(1, 1, 1, 0.55)
                                font.pixelSize: 12
                                font.family: Theme.fontFamily
                                renderType: Text.NativeRendering
                            }

                            Text {
                                Layout.fillWidth: true
                                textFormat: Text.PlainText
                                text: modelData.value
                                elide: Text.ElideMiddle
                                color: "#ffffff"
                                font.pixelSize: 12
                                font.family: Theme.fontFamily
                                renderType: Text.NativeRendering
                            }
                        }
                    }
                }
            }
        }

        WidgetContextMenu {
            id: menu

            property var target: ({ kind: "desktop" })

            onChosen: function(action) {
                if (action === "page") stage.turnPage(1)
                else if (action === "collapse") DesktopFiles.collapse()
                else if (action.startsWith("group:")) DesktopFiles.toggleGroup(action.slice(6))
                else if (action === "toggle-layout" || menu.target.kind === "widget") multiEdit.action(menu.target.id, action)
                else DesktopFiles.handle(action, menu.target)
            }
        }
    }
    }
}
