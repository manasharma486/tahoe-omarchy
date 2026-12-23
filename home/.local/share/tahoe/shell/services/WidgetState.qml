pragma Singleton
pragma ComponentBehavior: Bound

// Derived from lickintosh src/services/WidgetState.qml (GPL-3.0-or-later), modified 2026-12-23 for tahoe-shell.
import QtQuick
import Quickshell
import Quickshell.Io
import "WidgetLayout.js" as Geometry

Singleton {
    id: root

    reloadableId: "widgetState"

    readonly property string filePath: ShellConfig.coreDir + "/widgets.json"

    property alias desktop: widgetsAdapter.desktop
    property alias notifCenter: widgetsAdapter.notifCenter
    property alias iconPositions: widgetsAdapter.iconPositions
    property alias desktopSort: widgetsAdapter.desktopSort
    property alias showHidden: widgetsAdapter.showHidden

    property string galleryZone: ""
    property bool typing: false
    property string galleryTheme: "glass"
    property int areaWidth: 1280
    property int areaHeight: 720
    property bool ready: false
    property bool watching: false
    function validLayout(text) {
        var state
        try { state = JSON.parse(text) } catch (e) { return false }
        if (!state || typeof state !== "object" || Array.isArray(state)) return false
        for (var key of ["desktop", "notifCenter", "iconPositions"]) {
            if (state[key] === undefined) continue
            if (!Array.isArray(state[key])) return false
            var ids = new Set()
            for (var w of state[key]) {
                if (!w || typeof w !== "object" || Array.isArray(w)) return false
                if (key === "iconPositions") continue
                if (!w.id || typeof w.id !== "string" || ids.has(w.id)) return false
                ids.add(w.id)
            }
        }
        return true
    }

    // When a damaged file is repaired with the exact last good bytes,
    // FileView can keep its cached adapter. Discard unsaved edits made
    // before the write was blocked, even in that case.
    function restoreLayout(text) {
        var state = JSON.parse(text)
        root.desktop = state.desktop || []
        root.notifCenter = state.notifCenter || root.initialNotifications
        root.iconPositions = state.iconPositions || []
        root.desktopSort = state.desktopSort || "name"
        root.showHidden = state.showHidden === true
    }

    readonly property var initialNotifications: [
        { "id": "w_default_weather", "type": "weather", "size": "m", "x": 0, "y": 0 }
    ]

    function blockWrites() {
        writeTimer.stop()
        root.ready = false
        root.watching = true
        console.warn("Desktop widgets: unreadable layout. Check widgets.json before editing.")
    }

    // An external save may finish during the debounce, before onFileChanged.
    // Re-read without applying an adapter over the pending local changes.
    FileView {
        id: currentFile
        path: root.filePath
        printErrors: false
        property bool found: false
        property bool missing: false
        onLoaded: { found = true; missing = false }
        onLoadFailed: error => {
            found = false
            missing = error === FileViewError.FileNotFound
        }
        function check() {
            waitForJob()
            reload()
            waitForJob()
            return found && root.validLayout(text())
        }
    }
    property int revision: 0
    readonly property string layoutKey: JSON.stringify(desktop.map(w => [w.id, w.x, w.y, w.size, w.group, w.locked]))
    onLayoutKeyChanged: ++revision
    onAreaWidthChanged: ++revision
    onAreaHeightChanged: ++revision
    onLayoutLockedChanged: ++revision

    readonly property int cell: 153
    readonly property int gap: 14
    readonly property int step: root.cell + root.gap
    // One arrangement on the display chosen by this user. The saved choice
    // survives disconnects, and the first available screen is the fallback.
    readonly property var targetScreen: {
        var connected = Quickshell.screens
        if (!connected.length) return null
        var preferred = ShellConfig.options.desktop.screen
        return (preferred && connected.find(s => s.name === preferred)) || connected[0]
    }

    Timer {
        id: reloadTimer
        interval: 100
        onTriggered: {
            if (writeTimer.running) return
            widgetsFile.reload()
            widgetsFile.waitForJob()
        }
    }

    Timer {
        id: writeTimer
        interval: 35
        onTriggered: {
            if (!root.ready) return
            if (!currentFile.check()) { root.blockWrites(); return }
            // Finish the adapter update before accepting the next edit.
            // A late write completion could otherwise restore the previous list.
            widgetsFile.writeAdapter()
            widgetsFile.waitForJob()
        }
    }

    FileView {
        id: widgetsFile
        path: root.filePath
        printErrors: false
        watchChanges: root.watching
        atomicWrites: true
        onFileChanged: if (!writeTimer.running) reloadTimer.restart()
        onLoaded: {
            if (!root.validLayout(text())) { root.blockWrites(); return }
            if (root.watching && !root.ready) root.restoreLayout(text())
            root.watching = true
            root.ready = true
        }
        onAdapterUpdated: {
            if (!root.ready) return
            reloadTimer.stop()
            writeTimer.restart()
        }
        onSaveFailed: Quickshell.execDetached(["notify-send", "Desktop widgets", "Could not save the layout. Check available disk space and permissions."])
        onLoadFailed: function(error) {
            if (error !== FileViewError.FileNotFound || root.watching) { root.blockWrites(); return }
            Qt.callLater(function() {
                if (currentFile.check()) { widgetsFile.reload(); return }
                if (!currentFile.missing) { root.blockWrites(); return }
                widgetsFile.writeAdapter()
                widgetsFile.waitForJob()
                root.watching = true
                root.ready = currentFile.check()
            })
        }

        JsonAdapter {
            id: widgetsAdapter
            property list<var> desktop: []
            property list<var> notifCenter: root.initialNotifications
            property list<var> iconPositions: []
            property string desktopSort: "name"
            property bool showHidden: false
        }
    }

    function sizeOf(size) { return Geometry.sizeOf(size) }

    function listOf(zone) {
        return zone === "desktop" ? root.desktop.slice() : root.notifCenter.slice()
    }

    function setList(zone, list) {
        if (zone === "desktop") root.desktop = list
        else root.notifCenter = list
    }

    function indexOfId(list, id) {
        for (var i = 0; i < list.length; i++) {
            if (list[i].id === id) return i
        }
        return -1
    }

    function collides(list, skipId, x, y, w, h) {
        for (var i = 0; i < list.length; i++) {
            var o = list[i]
            if (o.id === skipId) continue
            var d = root.sizeOf(o.size)
            if (x < o.x + d.w && x + w > o.x && y < o.y + d.h && y + h > o.y) return true
        }
        return false
    }

    // Raw coordinates are retained while monitors are switched. Rendering,
    // dragging and resizing all use the same projection of the usable screen.
    readonly property bool layoutLocked: !root.ready || !ShellConfig.ready || !ShellConfig.validFile || ShellConfig.options.desktop.lockWidgets
    readonly property var desktopView: Geometry.project(desktop, areaWidth, areaHeight)
    readonly property int overflow: Math.max(0, desktop.length - desktopView.length)

    function nearestFree(list, skipId, size, x, y) {
        return Geometry.place(list, size, x, y, areaWidth, areaHeight, skipId)
    }

    function freeSlot(list, skipId, size) {
        return nearestFree(list, skipId, size, 0, 0)
    }

    // A group is identified by a stable key, never by array indices or a
    // relative offset. The saved positions themselves hold its shape.
    function members(ids) {
        var wanted = new Set(ids)
        var groups = new Set()
        for (var w of desktop) if (wanted.has(w.id) && w.group) groups.add(w.group)
        return desktop.filter(w => wanted.has(w.id) || (w.group && groups.has(w.group))).map(w => w.id)
    }

    function locked(id) {
        if (layoutLocked) return true
        var widget = entryOf("desktop", id)
        return !widget || !!widget.locked || (!!widget.group && desktop.some(w => w.group === widget.group && !!w.locked))
    }

    function samePositions(list, expected, moving) {
        var at = new Map(Geometry.project(list, areaWidth, areaHeight).map(w => [w.id, w]))
        // A drag may free room for a hidden member of an unrelated group.
        // Let that group reunite in the view without rewriting its saved
        // coordinates. Keep every old member visible and the preview exact.
        var recovering = new Set()
        if (moving && at.size > expected.length) {
            var visible = new Set(expected.map(w => w.id))
            for (var v of at.values())
                if (v.group && !visible.has(v.id)) recovering.add(v.group)
        }
        return expected.every(w => {
            var v = at.get(w.id)
            if (!v || v.size !== w.size) return false
            if (v.x === w.x && v.y === w.y) return true
            return recovering.has(w.group) && !moving.has(w.id) && !locked(w.id)
        })
    }

    // Changing group or lock priority must not move a widget on a smaller
    // screen. Preserve untouched positions from the larger display wherever
    // possible. Adopt displayed coordinates only when needed for the edit.
    function applyFlags(next, ids) {
        var view = desktopView
        if (!samePositions(next, view)) {
            var shown = new Map(view.map(w => [w.id, w]))
            function adopt(w) {
                var v = shown.get(w.id)
                return v ? Object.assign({}, w, {x: v.x, y: v.y}) : w
            }
            next = next.map(w => ids.has(w.id) ? adopt(w) : w)
            if (!samePositions(next, view)) next = next.map(adopt)
            if (!samePositions(next, view)) return false
        }
        root.desktop = next
        return true
    }

    function setLocked(id, value) {
        if (layoutLocked || !entryOf("desktop", id)) return false
        var keys = new Set(members([id]))
        return applyFlags(desktop.map(w => keys.has(w.id) ? Object.assign({}, w, { locked: !!value }) : w), keys)
    }

    function groupWidgets(ids) {
        var keys = new Set(members(ids))
        if (keys.size < 2 || Array.from(keys).some(key => locked(key))) return false
        var groupId = "group_" + Date.now()
        return applyFlags(desktop.map(w => keys.has(w.id) ? Object.assign({}, w, { group: groupId }) : w), keys)
    }

    function ungroup(id) {
        var entry = entryOf("desktop", id)
        if (!entry || !entry.group || locked(id)) return false
        var keys = new Set(members([id]))
        return applyFlags(desktop.map(w => keys.has(w.id) ? Object.assign({}, w, { group: "" }) : w), keys)
    }

    function previewMove(id, x, y, selectedIds) {
        if (locked(id)) return null
        var ids = members(selectedIds && selectedIds.indexOf(id) >= 0 ? selectedIds : [id])
        var result = Geometry.move(desktopView, ids, id, x, y, areaWidth, areaHeight)
        // A position preview belongs to exactly one stage and layout. The
        // revision is carried by the temporary array, never by saved entries.
        if (result) result.revision = root.revision
        return result
    }

    // Never recompute a drop on mouse release. Commit the exact rectangles
    // drawn by the preview, after checking for a lock or a concurrent edit.
    function commitMove(moved, resize) {
        if (!moved || !moved.length || layoutLocked) return false
        if (!resize && moved.revision !== revision) return false
        var byId = new Map()
        for (var entry of moved) {
            if (locked(entry.id) || byId.has(entry.id)) return false
            byId.set(entry.id, entry)
        }
        var expected = desktopView.map(w => byId.get(w.id) || w)
        function placeEntries(w) {
            var v = byId.get(w.id)
            return v ? Object.assign({}, w, {x: v.x, y: v.y, size: v.size}) : w
        }
        var next = desktop.map(placeEntries)
        // Prefer to preserve untouched saved coordinates from a larger
        // screen. Materialise only a conflicting projection on an actual edit.
        if (!samePositions(next, expected, resize ? null : byId)) {
            for (var w of desktopView) if (!byId.has(w.id) && !locked(w.id)) byId.set(w.id, w)
            next = desktop.map(placeEntries)
            if (!samePositions(next, expected)) return false
        }
        root.desktop = next
        return true
    }

    function moveWidget(id, x, y, selectedIds) {
        return commitMove(previewMove(id, x, y, selectedIds))
    }

    function noSpace() {
        Quickshell.execDetached(["notify-send", "Desktop widgets", "There isn’t room for this widget. Try a smaller size or remove another widget."])
        return false
    }

    function permittedTile(type, size, variant, theme) {
        if (!WidgetRegistry.info(type) || !["light", "dark", "glass"].includes(theme || "glass")) return false
        var selected = WidgetRegistry.resolve({type: type, variant: variant || ""})
        return WidgetRegistry.tilesOf(type).some(t => t.size === size && t.variant === selected.variant)
    }

    function addWidget(zone, type, size, variant, theme) {
        if (!ready || !permittedTile(type, size, variant, theme)) return false
        if (zone === "desktop" && layoutLocked) return false
        var list = root.listOf(zone)
        var entry = { id: "w_" + Date.now(), type: type, variant: variant || "", size: size, theme: theme || "glass", x: 0, y: 0 }
        if (zone === "desktop") {
            var p = root.freeSlot(root.desktopView, "", size)
            if (!p) return noSpace()
            entry.x = p.x
            entry.y = p.y
        }
        list.push(entry)
        root.setList(zone, list)
        return true
    }

    function snap(size, x, y) {
        if (layoutLocked) return null
        return nearestFree(desktopView, "", size, x, y)
    }

    function addWidgetAt(zone, type, size, variant, x, y, theme, guideRevision) {
        if (!ready || !permittedTile(type, size, variant, theme)) return false
        if (guideRevision !== undefined && (guideRevision !== revision || galleryZone !== "desktop")) return false
        if (zone !== "desktop") {
            return root.addWidget(zone, type, size, variant, theme)
        }
        if (layoutLocked) return false
        var list = root.listOf("desktop")
        var p = root.snap(size, x, y)
        if (!p) return noSpace()
        if (guideRevision !== undefined && (p.x !== x || p.y !== y)) return false
        list.push({ id: "w_" + Date.now(), type: type, variant: variant || "", size: size, theme: theme || "glass", x: p.x, y: p.y })
        root.setList("desktop", list)
        return true
    }

    function entryOf(zone, id) {
        var list = zone === "desktop" ? root.desktop : root.notifCenter
        var i = root.indexOfId(list, id)
        return i < 0 ? null : list[i]
    }

    function removeWidget(zone, id) {
        if (zone === "desktop" && locked(id)) return false
        var entry = entryOf(zone, id)
        if (!entry) return false
        var rest = listOf(zone).filter(w => w.id !== id)
        if (entry.group && rest.filter(w => w.group === entry.group).length === 1)
            rest = rest.map(w => w.group === entry.group ? Object.assign({}, w, {group: ""}) : w)
        setList(zone, rest)
        return true
    }

    function setTheme(zone, id, theme) {
        var list = root.listOf(zone)
        var i = root.indexOfId(list, id)
        if (i < 0) return
        list[i] = Object.assign({}, list[i], { theme: theme })
        root.setList(zone, list)
    }

    property var imageChoices: []

    function setImage(zone, id, path) {
        var list = root.listOf(zone)
        var i = root.indexOfId(list, id)
        if (i < 0) return
        list[i] = Object.assign({}, list[i], { image: path })
        root.setList(zone, list)
    }

    function refreshImages() {
        if (!ShellConfig.ready) return
        imageProc.running = true
    }

    Process {
        id: imageProc
        running: false
        command: ["sh", "-c",
            "d=\"$1\"; case \"$d\" in '~'*) d=\"$HOME${d#'~'}\";; esac; " +
            "if [ \"$1\" = '~/Pictures' ]; then p=$(xdg-user-dir PICTURES 2>/dev/null); " +
            "case \"$p\" in /*) if [ -d \"$p\" ] && [ ! \"$p\" -ef \"$HOME\" ]; then d=$p; fi;; esac; fi; " +
            "bg=\"$HOME/.config/omarchy/backgrounds\"; case \"${XDG_CONFIG_HOME:-}\" in " +
            "/*) if [ -d \"$XDG_CONFIG_HOME/omarchy/backgrounds\" ]; then bg=\"$XDG_CONFIG_HOME/omarchy/backgrounds\"; fi;; esac; " +
            "find \"$d\" \"$bg\" -maxdepth 2 -type f \\( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.webp' \\) 2>/dev/null | sort -u | head -40",
            "sh", ShellConfig.options.widgets.imageDir]
        stdout: StdioCollector { id: imageOut }
        onExited: root.imageChoices = String(imageOut.text).trim().split("\n").filter(function(l) { return l !== "" })
    }

    Connections {
        target: ShellConfig
        function onReadyChanged() { root.refreshImages() }
    }

    Component.onCompleted: root.refreshImages()

    function resizeWidget(zone, id, size) {
        var list = listOf(zone)
        var i = indexOfId(list, id)
        if (i < 0 || ["s", "m", "l"].indexOf(size) < 0) return false
        if (zone === "desktop") {
            if (locked(id)) return false
            var item = desktopView.find(w => w.id === id)
            if (!item) return false
            if (item.size === size) return true
            var p = nearestFree(desktopView, id, size, item.x, item.y)
            if (!p) return noSpace()
            return commitMove([Object.assign({}, item, p, {size: size})], true)
        }
        list[i] = Object.assign({}, list[i], {size: size})
        setList(zone, list)
        return true
    }

    function shiftWidget(zone, id, delta) {
        if (zone === "desktop") return
        var list = root.listOf(zone)
        var i = root.indexOfId(list, id)
        var j = i + delta
        if (i < 0 || j < 0 || j >= list.length) return
        var tmp = list[i]
        list[i] = list[j]
        list[j] = tmp
        root.setList(zone, list)
    }

    function openGallery(zone) {
        root.galleryZone = zone
    }

    function closeGallery() {
        root.galleryZone = ""
        root.galleryTheme = "glass"
    }

    function menuEntries(zone, widget) {
        var entries = []
        if (widget) {
            var immutable = zone === "desktop" && root.locked(widget.id)
            if (!immutable) entries.push({ label: I18n.tr("Remove Widget"), action: "remove", danger: true })
            var current = widget.theme || "glass"
            entries.push({ label: I18n.tr("Style"), children: [
                { label: I18n.tr("Glass"), action: "theme:glass", checkable: true, checked: current === "glass" },
                { label: I18n.tr("Light"), action: "theme:light", checkable: true, checked: current === "light" },
                { label: I18n.tr("Dark"), action: "theme:dark", checkable: true, checked: current === "dark" }
            ] })
            var resolved = WidgetRegistry.resolve(widget)
            if (resolved.type === "image") {
                var picks = []
                for (var k = 0; k < root.imageChoices.length; k++) {
                    var p = root.imageChoices[k]
                    picks.push({ label: p.split("/").pop(), action: "image:" + p, checkable: true, checked: widget.image === p })
                }
                if (picks.length === 0) picks.push({ label: I18n.tr("Aucune image trouvée"), action: "none", disabled: true })
                entries.push({ label: I18n.tr("Choisir une image"), children: picks })
            }
            var sizes = WidgetRegistry.sizesOf(resolved.type, resolved.variant)
            if (!immutable && sizes.length > 1) {
                for (var i = 0; i < sizes.length; i++) {
                    entries.push({
                        label: (widget.size === sizes[i] ? "✓ " : "    ") + WidgetRegistry.sizeLabels[sizes[i]],
                        action: "size:" + sizes[i]
                    })
                }
            }
            if (zone === "notifCenter") {
                entries.push({ label: I18n.tr("Move Up"), action: "up" })
                entries.push({ label: I18n.tr("Move Down"), action: "down" })
            }
        }
        entries.push({ label: I18n.tr("Edit Widgets…"), action: "edit" })
        return entries
    }

    function applyAction(zone, id, action) {
        if (action === "edit") root.openGallery(zone)
        else if (action === "remove") root.removeWidget(zone, id)
        else if (action === "up") root.shiftWidget(zone, id, -1)
        else if (action === "down") root.shiftWidget(zone, id, 1)
        else if (action.indexOf("size:") === 0) root.resizeWidget(zone, id, action.slice(5))
        else if (action.indexOf("image:") === 0) root.setImage(zone, id, action.slice(6))
        else if (action.indexOf("theme:") === 0) root.setTheme(zone, id, action.slice(6))
    }

    function iconPosition(name) {
        for (var i = 0; i < root.iconPositions.length; i++) {
            if (root.iconPositions[i].name === name) return root.iconPositions[i]
        }
        return null
    }

    function setIconPosition(name, col, row) {
        var list = root.iconPositions.filter(function(p) { return p.name !== name })
        list.push({ name: name, col: col, row: row })
        root.iconPositions = list
    }

    function setIconPositions(entries) {
        root.iconPositions = entries
    }

    function renameIcon(oldName, newName) {
        var list = root.iconPositions.map(function(p) {
            return p.name === oldName ? { name: newName, col: p.col, row: p.row } : p
        })
        root.iconPositions = list
    }
}
