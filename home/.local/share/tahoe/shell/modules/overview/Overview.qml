// SPDX-License-Identifier: GPL-3.0-or-later
// tahoe-shell overview: a Mission Control-style overview of the workspaces and
// their windows, with a Stage Manager-inspired view of the windows by app.
//
// This file is the module's entry and its controller. It owns the state, reads
// Hyprland through Quickshell, and is the only place that dispatches anything.
// The overlay (OverviewWindow.qml and the views it loads) exists only while the
// overview is on screen; closed, the module is this object, one IPC target and
// nothing that runs.
//
// The window listing, the icon lookup and the activation sequence follow
// modules/switcher/Switcher.qml (derived from lickintosh
// src/ui/switcher/WindowSwitcher.qml, GPL-3.0-or-later), modified 2026-12-23
// for tahoe-shell.
//
//   ipc   overview toggle | open | close | groups | windows | state
//   key   Super+Up  ->  tahoe-shell ipc overview toggle      (bound outside this module)
//   layer tahoe-overview                                     (blurred by a Hyprland layer rule)
//
// Rules this file keeps:
//   - every dispatch string is built by guard.js from a validated hex address
//     and a validated numeric workspace id, and is checked once more in send();
//   - nothing moves unless the user asked for it: a drop, a chosen desktop;
//   - nothing here closes, kills or resizes a window, and scratchpads (special
//     workspaces other than special:minimized) are never listed or touched;
//   - titles and app names are data: they are shown as plain text and matched
//     with indexOf, never interpreted.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.services
import "guard.js" as Guard
import "model.js" as Model
import "filter.js" as Filter

Scope {
    id: root

    // ====================================================================
    // Options: the optional `overview` section of ShellConfig. Every key has a
    // default, so the module works before the section exists.
    // ====================================================================
    readonly property var cfg: ShellConfig.options && ShellConfig.options.overview ? ShellConfig.options.overview : null

    function option(key, fallback) {
        var c = root.cfg
        if (!c) return fallback
        var v = c[key]
        return v === undefined || v === null ? fallback : v
    }

    function bounded(value, low, high, fallback) {
        var n = Number(value)
        if (!isFinite(n)) return fallback
        return Math.max(low, Math.min(high, Math.round(n)))
    }

    // Window previews (isolated per-window capture). Off: icons only.
    readonly property bool thumbnails: root.option("thumbnails", true) !== false
    // Keep the preview of the selected and of the hovered card live.
    readonly property bool liveThumbnails: root.option("liveThumbnails", true) !== false
    // Previews alive at once; cards beyond that show their icon.
    readonly property int maxThumbnails: root.bounded(root.option("maxThumbnails", 24), 0, 48, 24)
    // Workspaces per monitor (Omarchy gives each monitor a block of ten ids).
    // 0: plain global numbering.
    readonly property int workspaceSlots: root.bounded(root.option("workspaceSlots", 10), 0, 100, 10)
    readonly property string defaultView: root.option("defaultView", "windows") === "groups" ? "groups" : "windows"

    readonly property Look look: Look {}

    // ====================================================================
    // State
    // ====================================================================
    // `opened` is the logical state. `present` keeps the surface alive a little
    // longer, for the exit animation.
    property bool opened: false
    property bool present: false
    // "windows": every window. "groups": the windows by app.
    property string view: "windows"
    // The screen the overlay is on (the focused one when it opened).
    property var screen: null
    property string screenName: ""

    // The snapshot: plain records (model.js), rebuilt from Hyprland while open
    // and dropped when closed. A window record also carries `toplevel`, the
    // HyprlandToplevel it was read from (for its preview).
    property var monitors: []
    property var windows: []
    property var byAddress: ({})
    property var workspaces: []
    property var groups: []
    property var tally: ({ windows: 0, minimized: 0, workspaces: 0, groups: 0, monitors: 0 })
    property string signature: ""
    // Counts the snapshots; `captureEpoch` counts the moments a still preview
    // is worth taking again (after windows moved).
    property int revision: 0
    property int captureEpoch: 0

    // Type-to-filter.
    property string query: ""
    readonly property var windowMatch: Filter.match(root.windows, root.query)
    readonly property var groupMatch: Filter.matchGroups(root.groups, root.query)
    readonly property bool filtering: root.windowMatch.active === true
    readonly property var visibleWindows: root.windowMatch.items
    readonly property var visibleGroups: root.groupMatch.items

    // The selection, by identity so it survives a new snapshot. `zone` says
    // which part has the keyboard: "strip" (workspace tiles), "rail" (app
    // groups, groups view only) or "grid" (window cards).
    property string zone: "grid"
    property int stripKey: 0
    property string railKey: ""
    property string gridKey: ""
    readonly property int stripIndex: Model.indexOfWorkspace(root.workspaces, root.stripKey)
    readonly property int railIndex: Model.indexOfKey(root.visibleGroups, root.railKey)
    readonly property var stageGroup: root.railIndex >= 0 ? root.visibleGroups[root.railIndex] : null
    readonly property var stageWindows: root.stageGroup ? root.stageGroup.windows : []
    // What the grid on screen shows.
    readonly property var gridItems: root.view === "groups" ? root.stageWindows : root.visibleWindows
    readonly property int gridIndex: Model.indexOfAddress(root.gridItems, root.gridKey)
    readonly property var selectedWindow: root.gridIndex >= 0 ? root.gridItems[root.gridIndex] : null
    readonly property var selectedWorkspace: root.stripIndex >= 0 ? root.workspaces[root.stripIndex] : null

    property int lastStrip: 0
    property int lastRail: 0
    property int lastGrid: 0
    onStripIndexChanged: if (root.stripIndex >= 0) root.lastStrip = root.stripIndex
    onRailIndexChanged: if (root.railIndex >= 0) root.lastRail = root.railIndex
    onGridIndexChanged: if (root.gridIndex >= 0) root.lastGrid = root.gridIndex

    // The workspace whose windows stand out in the windows view: the tile the
    // keyboard is on, or the one under the pointer. 0: none.
    property int hoverWorkspace: 0
    readonly property int spotlight: {
        if (root.view !== "windows" || root.picking !== null || root.drag !== null) return 0
        if (root.zone === "strip") return root.selectedWorkspace && root.selectedWorkspace.isNew !== true ? root.selectedWorkspace.id : 0
        return root.hoverWorkspace
    }

    // Choosing a desktop for some windows (the explicit "move" / "collect"
    // action): { kind: "window" | "group", windows: [records], name, count }.
    property var picking: null
    property string returnZone: "grid"
    // Dragging some windows towards a workspace tile:
    // { windows: [records], name, icon, count }; the pointer in scene coordinates.
    property var drag: null
    property real dragX: 0
    property real dragY: 0
    property int dropTarget: 0
    // What is being placed, whichever way.
    readonly property var cargo: root.drag !== null ? root.drag.windows : (root.picking !== null ? root.picking.windows : null)

    // A short message at the bottom: { text, undo }.
    property var toast: null
    property var undoMoves: []

    // A new desktop can only be opened from the monitor that has the focus:
    // Hyprland creates a workspace on the focused monitor.
    readonly property bool canCreate: {
        if (!root.opened) return false
        var m = Hyprland.focusedMonitor
        return !!m && m.name === root.screenName
    }

    // Previews: "unknown" until a first frame arrived ("ok") or the first
    // tries gave nothing ("unsupported": icons only, tried again next time).
    property string captureState: "unknown"
    property int captureFailures: 0
    property int captureActive: 0
    property int captureLive: 0
    // How many cards may try a preview while that is still unknown. It grows a
    // little when a window turns out not to be exportable, so that one such
    // window does not decide for all the others.
    property int probeLimit: 2

    // ====================================================================
    // Text
    // ====================================================================
    function tr(text) {
        return I18n.tr(text)
    }

    function desktopName(ws) {
        if (!ws) return ""
        if (ws.isNew === true) return root.tr("a new desktop")
        if (ws.primary !== true && ws.monitor !== "") return root.tr("Desktop %1 on %2").arg(ws.label).arg(ws.monitor)
        return root.tr("Desktop %1").arg(ws.label)
    }

    function windowsText(n) {
        return n === 1 ? root.tr("1 window") : root.tr("%1 windows").arg(n)
    }

    // ====================================================================
    // Reading Hyprland
    // ====================================================================
    function values(model) {
        try {
            return model && model.values ? model.values : []
        } catch (e) {
            return []
        }
    }

    function activeAddress() {
        try {
            var t = Hyprland.activeToplevel
            return t ? Guard.normalizeAddress(String(t.address || "")) : ""
        } catch (e) {
            return ""
        }
    }

    function focusedMonitorName() {
        try {
            var m = Hyprland.focusedMonitor
            return m ? String(m.name || "") : ""
        } catch (e) {
            return ""
        }
    }

    // The regular workspace in front: where a minimized window comes back to.
    function currentWorkspaceId() {
        try {
            var ws = Hyprland.focusedWorkspace
            if (ws && Guard.isWorkspaceId(ws.id) && !Guard.isSpecialName(String(ws.name || ""))) return ws.id
            var m = Hyprland.focusedMonitor
            ws = m ? m.activeWorkspace : null
            if (ws && Guard.isWorkspaceId(ws.id)) return ws.id
        } catch (e) {
        }
        return 0
    }

    function exists(address) {
        var vals = root.values(Hyprland.toplevels)
        for (var i = 0; i < vals.length; i++) {
            try {
                if (vals[i] && Guard.normalizeAddress(String(vals[i].address || "")) === address) return true
            } catch (e) {
            }
        }
        return false
    }

    function pickScreen() {
        var focused = Hyprland.focusedMonitor
        if (focused) {
            var s = Quickshell.screens.find(function(sc) { return sc.name === focused.name })
            if (s) return s
        }
        return Quickshell.screens.length > 0 ? Quickshell.screens[0] : null
    }

    function rawWindow(t) {
        var ws = t.workspace
        var mon = t.monitor
        if (!mon && ws) mon = ws.monitor
        return {
            title: t.title || (t.wayland && t.wayland.title) || "",
            appId: (t.wayland && t.wayland.appId) || "",
            workspace: ws ? ws.id : null,
            workspaceName: ws ? String(ws.name || "") : null,
            monitor: mon ? String(mon.name || "") : null,
            urgent: t.urgent === true,
            ipc: t.lastIpcObject || {}
        }
    }

    // App name and icon for an app id, as the switcher finds them.
    property var iconCache: ({})

    function lookup(appId) {
        var entry = null
        try {
            entry = appId !== "" ? DesktopEntries.heuristicLookup(appId) : null
        } catch (e) {
            entry = null
        }
        var icon = ""
        try {
            if (entry && entry.icon) icon = String(entry.icon).charAt(0) === "/" ? IconResolver.resolve(String(entry.icon)) : IconResolver.byName(entry.icon)
            if (icon === "" && appId !== "") icon = IconResolver.byName(appId)
            if (icon === "" && appId !== "") icon = IconResolver.byName(appId.toLowerCase())
            if (icon === "") icon = IconResolver.byName("application-x-executable") || Qt.resolvedUrl("../../assets/icons/imac.png")
        } catch (e2) {
            icon = ""
        }
        return { icon: String(icon || ""), name: entry && entry.name ? Model.text(entry.name, 80) : "" }
    }

    function decorate(rec) {
        var key = "k:" + rec.appId
        var hit = root.iconCache[key]
        if (!hit) {
            hit = root.lookup(rec.appId)
            root.iconCache[key] = hit
        }
        rec.icon = hit.icon
        rec.name = hit.name !== "" ? hit.name : (rec.appId !== "" ? rec.appId : rec.title)
    }

    // One reading of Hyprland as plain records. `full` adds names, icons and
    // the toplevel objects; without it this is a count (state() while closed).
    function gather(primary, full) {
        var i
        var monitors = []
        var mv = root.values(Hyprland.monitors)
        for (i = 0; i < mv.length; i++) {
            try {
                var m = mv[i]
                if (!m) continue
                var mi = m.lastIpcObject || {}
                var mr = Model.monitorRecord({
                    name: m.name, id: m.id, x: m.x, y: m.y, width: m.width, height: m.height, scale: m.scale,
                    transform: mi.transform, focused: m.focused === true,
                    activeWorkspace: m.activeWorkspace ? m.activeWorkspace.id : 0
                })
                if (mr) monitors.push(mr)
            } catch (e) {
            }
        }
        monitors = Model.orderMonitors(monitors, primary)
        var names = []
        for (i = 0; i < monitors.length; i++) names.push(monitors[i].name)

        var active = root.activeAddress()
        var windows = []
        var tv = root.values(Hyprland.toplevels)
        for (i = 0; i < tv.length; i++) {
            try {
                var t = tv[i]
                if (!t) continue
                var rec = Model.windowRecord(root.rawWindow(t), Guard.normalizeAddress(String(t.address || "")), { minimizedName: Guard.MINIMIZED })
                if (!rec) continue
                if (full) {
                    root.decorate(rec)
                    rec.toplevel = t
                } else {
                    rec.name = rec.appId
                }
                rec.active = active !== "" && rec.address === active
                windows.push(rec)
            } catch (e2) {
            }
        }
        // Quickshell only learns the focused window from the next focus event;
        // until then the head of Hyprland's focus history stands in for it,
        // provided it is on the workspace in front.
        if (active === "") {
            var front = root.currentWorkspaceId()
            var head = -1
            for (i = 0; i < windows.length; i++) {
                if (windows[i].minimized || windows[i].workspace !== front) continue
                if (head < 0 || windows[i].focusRank < windows[head].focusRank) head = i
            }
            if (head >= 0 && windows[head].focusRank < Model.UNKNOWN_RANK) windows[head].active = true
        }
        windows = Model.orderWindows(windows, names)

        var raw = []
        var wv = root.values(Hyprland.workspaces)
        for (i = 0; i < wv.length; i++) {
            try {
                var w = wv[i]
                if (!w) continue
                raw.push({
                    id: w.id, name: String(w.name || ""), monitor: w.monitor ? String(w.monitor.name || "") : "",
                    active: w.active === true, focused: w.focused === true, urgent: w.urgent === true,
                    hasFullscreen: w.hasFullscreen === true
                })
            } catch (e3) {
            }
        }
        var workspaces = Model.workspaceRecords(raw, windows, monitors, {
            primary: primary, slots: root.workspaceSlots, minimapLimit: 14, allowNew: true
        })

        var byId = {}
        for (i = 0; i < workspaces.length; i++) byId["w" + workspaces[i].id] = workspaces[i]
        for (i = 0; i < windows.length; i++) {
            var home = windows[i].minimized ? null : byId["w" + windows[i].workspace]
            windows[i].workspaceLabel = home ? home.label : ""
        }
        return { monitors: monitors, windows: windows, workspaces: workspaces, groups: Model.groupRecords(windows) }
    }

    function rebuild() {
        var snap = root.gather(root.screenName, true)
        var sig = Model.signature(snap.windows, snap.workspaces)
        if (sig === root.signature && snap.windows.length === root.windows.length && snap.workspaces.length === root.workspaces.length) return
        root.signature = sig
        root.monitors = snap.monitors
        root.byAddress = Model.indexByAddress(snap.windows)
        root.workspaces = snap.workspaces
        root.groups = snap.groups
        root.windows = snap.windows
        root.tally = Model.counts(snap.windows, snap.workspaces, snap.groups, snap.monitors)
        root.revision++
        root.reconcile()
    }

    function census() {
        try {
            var snap = root.gather(root.focusedMonitorName(), false)
            return Model.counts(snap.windows, snap.workspaces, snap.groups, snap.monitors)
        } catch (e) {
            return { windows: 0, minimized: 0, workspaces: 0, groups: 0, monitors: 0 }
        }
    }

    function refreshHyprland() {
        try {
            Hyprland.refreshMonitors()
            Hyprland.refreshWorkspaces()
            Hyprland.refreshToplevels()
        } catch (e) {
        }
    }

    // Something structural changed (the watchers in OverviewWindow call this):
    // take a new snapshot soon. Throttled, never polled.
    function touch() {
        if (root.opened && !rebuildTimer.running) rebuildTimer.start()
    }

    // Something cosmetic changed (a title): no hurry.
    function touchSoft() {
        if (root.opened && !rebuildTimer.running && !softTimer.running) softTimer.start()
    }

    // Windows moved: ask Hyprland for the new geometry, and let the still
    // previews be taken again once things have settled.
    function scheduleRefresh() {
        if (!root.opened) return
        refreshTimer.restart()
        captureTimer.restart()
    }

    readonly property var layoutEvents: ({
        openwindow: true, closewindow: true, movewindow: true, movewindowv2: true,
        changefloatingmode: true, fullscreen: true, pin: true, minimized: true,
        togglegroup: true, moveintogroup: true, moveoutofgroup: true,
        workspace: true, workspacev2: true, createworkspace: true, createworkspacev2: true,
        destroyworkspace: true, destroyworkspacev2: true, moveworkspace: true, moveworkspacev2: true,
        renameworkspace: true, activespecial: true, activespecialv2: true,
        monitoradded: true, monitoraddedv2: true, monitorremoved: true, monitorremovedv2: true
    })

    function hyprEvent(name) {
        if (root.layoutEvents[name] === true) root.scheduleRefresh()
    }

    Timer { id: rebuildTimer; interval: 30; onTriggered: if (root.opened) root.rebuild() }
    Timer { id: softTimer; interval: 220; onTriggered: if (root.opened) root.rebuild() }
    Timer { id: refreshTimer; interval: 90; onTriggered: if (root.opened) root.refreshHyprland() }
    Timer { id: captureTimer; interval: 420; onTriggered: if (root.opened) root.captureEpoch++ }

    Connections {
        target: root.opened ? Hyprland : null
        ignoreUnknownSignals: true
        function onRawEvent(event) { root.hyprEvent(event.name) }
        function onActiveToplevelChanged() { root.touch() }
        function onFocusedWorkspaceChanged() { root.touch() }
        function onFocusedMonitorChanged() { root.touch() }
    }

    Connections {
        target: root.opened ? Hyprland.toplevels : null
        ignoreUnknownSignals: true
        function onValuesChanged() { root.touch() }
    }

    Connections {
        target: root.opened ? Hyprland.workspaces : null
        ignoreUnknownSignals: true
        function onValuesChanged() { root.touch() }
    }

    Connections {
        target: root.opened ? Hyprland.monitors : null
        ignoreUnknownSignals: true
        function onValuesChanged() { root.touch() }
    }

    // The desktop entries finished loading: names and icons may be better now.
    Connections {
        target: root.opened ? DesktopEntries : null
        ignoreUnknownSignals: true
        function onApplicationsChanged() {
            root.iconCache = ({})
            root.touch()
        }
    }

    // ====================================================================
    // Selection
    // ====================================================================
    function focusedStripIndex() {
        var i
        for (i = 0; i < root.workspaces.length; i++) {
            if (root.workspaces[i].focused === true) return i
        }
        for (i = 0; i < root.workspaces.length; i++) {
            if (root.workspaces[i].active === true && root.workspaces[i].primary === true) return i
        }
        return root.workspaces.length > 0 ? 0 : -1
    }

    // After the snapshot, the filter or the view changed: put every selection
    // back on something that exists, and the keyboard in a zone that has items.
    function reconcile() {
        var ws = root.workspaces
        if (ws.length === 0) root.stripKey = 0
        else if (root.stripIndex < 0) root.stripKey = ws[Math.min(root.lastStrip, ws.length - 1)].id

        var gs = root.visibleGroups
        if (root.view === "groups") {
            if (gs.length === 0) root.railKey = ""
            else if (root.railIndex < 0) root.railKey = gs[Math.min(root.lastRail, gs.length - 1)].key
        }

        var items = root.gridItems
        if (items.length === 0) root.gridKey = ""
        else if (root.gridIndex < 0) root.gridKey = items[Math.min(root.lastGrid, items.length - 1)].address

        if (root.picking !== null) {
            root.zone = "strip"
        } else if (root.zone === "rail" && (root.view !== "groups" || gs.length === 0)) {
            root.zone = items.length > 0 ? "grid" : "strip"
        } else if (root.zone === "grid" && items.length === 0) {
            root.zone = root.view === "groups" && gs.length > 0 ? "rail" : "strip"
        }
    }

    function selectStrip(index) {
        var n = root.workspaces.length
        if (n === 0) return
        root.stripKey = root.workspaces[Math.max(0, Math.min(n - 1, index))].id
        root.zone = "strip"
    }

    function selectRail(index) {
        var gs = root.visibleGroups
        if (gs.length === 0) return
        var g = gs[Math.max(0, Math.min(gs.length - 1, index))]
        if (g.key !== root.railKey) {
            root.railKey = g.key
            root.gridKey = g.windows.length > 0 ? g.windows[0].address : ""
        }
        if (root.picking === null) root.zone = "rail"
    }

    function selectGrid(index) {
        var items = root.gridItems
        if (items.length === 0) return
        root.gridKey = items[Math.max(0, Math.min(items.length - 1, index))].address
        if (root.picking === null) root.zone = "grid"
    }

    // Moves the keyboard to another zone, arriving somewhere sensible.
    function enterZone(zone) {
        if (root.picking !== null) return
        var i
        if (zone === "strip") {
            if (root.workspaces.length === 0) return
            // On the desktop of the window that was selected, else the one in front.
            var w = root.zone === "grid" ? root.selectedWindow : null
            var at = w && !w.minimized ? Model.indexOfWorkspace(root.workspaces, w.workspace) : -1
            if (at < 0) at = root.focusedStripIndex()
            if (at >= 0) root.stripKey = root.workspaces[at].id
            root.zone = "strip"
        } else if (zone === "grid") {
            var items = root.gridItems
            if (items.length === 0) return
            if (root.zone === "strip" && root.view === "windows") {
                // On the first window of the desktop that was selected.
                for (i = 0; i < items.length; i++) {
                    if (!items[i].minimized && items[i].workspace === root.stripKey) {
                        root.gridKey = items[i].address
                        break
                    }
                }
            }
            if (root.gridIndex < 0) root.gridKey = items[0].address
            root.zone = "grid"
        } else if (zone === "rail") {
            if (root.view !== "groups" || root.visibleGroups.length === 0) return
            if (root.railIndex < 0) root.selectRail(0)
            root.zone = "rail"
        }
    }

    // An arrow key. `next` is what the grid on screen says lies in that
    // direction from the selected card (-1 at its edge); the grid knows the
    // geometry, this decides what the key means.
    function navigate(direction, next) {
        root.keyboardUsed()
        var n
        if (root.zone === "strip" || root.picking !== null) {
            n = root.workspaces.length
            if (n === 0) return
            if (direction === "left") root.selectStrip(Math.max(0, root.stripIndex - 1))
            else if (direction === "right") root.selectStrip(Math.min(n - 1, root.stripIndex + 1))
            else if (direction === "down" && root.picking === null) root.enterZone(root.view === "groups" ? "rail" : "grid")
            return
        }
        if (root.zone === "rail") {
            if (direction === "up") {
                if (root.railIndex > 0) root.selectRail(root.railIndex - 1)
                else root.enterZone("strip")
            } else if (direction === "down") {
                root.selectRail(root.railIndex + 1)
            } else if (direction === "right") {
                root.enterZone("grid")
            }
            return
        }
        if (typeof next === "number" && next >= 0) root.selectGrid(next)
        else if (direction === "up") root.enterZone("strip")
        else if (direction === "left" && root.view === "groups") root.enterZone("rail")
    }

    // Tab and Shift+Tab: the next or previous item of the zone, wrapping.
    function cycle(step) {
        root.keyboardUsed()
        var n
        if (root.zone === "strip" || root.picking !== null) {
            n = root.workspaces.length
            if (n > 0) root.selectStrip((Math.max(0, root.stripIndex) + step + n) % n)
        } else if (root.zone === "rail") {
            n = root.visibleGroups.length
            if (n > 0) root.selectRail((Math.max(0, root.railIndex) + step + n) % n)
        } else {
            n = root.gridItems.length
            if (n > 0) root.selectGrid((Math.max(0, root.gridIndex) + step + n) % n)
        }
    }

    // Home and End.
    function jump(last) {
        root.keyboardUsed()
        if (root.zone === "strip" || root.picking !== null) root.selectStrip(last ? root.workspaces.length - 1 : 0)
        else if (root.zone === "rail") root.selectRail(last ? root.visibleGroups.length - 1 : 0)
        else root.selectGrid(last ? root.gridItems.length - 1 : 0)
    }

    // The pointer only selects once it has really moved: one resting where a
    // card appears also gets a motion event, and must not take the selection
    // from the keyboard (as in the switcher).
    property bool pointerArmed: false
    property real pointerX: -1
    property real pointerY: -1

    function pointerMoved(x, y) {
        if (root.pointerArmed) return true
        if (root.pointerX < 0) {
            root.pointerX = x
            root.pointerY = y
            return false
        }
        if (Math.abs(x - root.pointerX) + Math.abs(y - root.pointerY) < 8) return false
        root.pointerArmed = true
        return true
    }

    function keyboardUsed() {
        root.pointerArmed = false
        root.pointerX = -1
        root.pointerY = -1
    }

    // The pointer is over the card at `index` of the grid (scene coordinates).
    function hoverGrid(index, x, y) {
        if (root.drag !== null || root.picking !== null || !root.pointerMoved(x, y)) return
        var items = root.gridItems
        if (index < 0 || index >= items.length) return
        if (items[index].address !== root.gridKey) root.gridKey = items[index].address
        root.zone = "grid"
    }

    // The pointer is over the workspace tile `id`; 0 when it left the tiles.
    function hoverStrip(id, x, y) {
        if (id === 0) {
            // Not at once: the pointer may only be crossing the gap to the
            // next tile, and the cards must not flicker for that.
            if (root.hoverWorkspace !== 0) hoverTimer.restart()
            return
        }
        if (root.drag !== null || !root.pointerMoved(x, y)) return
        var at = Model.indexOfWorkspace(root.workspaces, id)
        if (at < 0) return
        hoverTimer.stop()
        if (root.picking !== null) {
            // While choosing a desktop the choice follows the pointer.
            root.stripKey = id
            return
        }
        root.hoverWorkspace = root.workspaces[at].isNew === true ? 0 : id
    }

    Timer { id: hoverTimer; interval: 140; onTriggered: root.hoverWorkspace = 0 }

    // ====================================================================
    // Filter
    // ====================================================================
    function setQuery(text) {
        var q = String(text || "")
        if (q === root.query) return
        root.query = q
        if (root.view === "groups") {
            var gm = root.groupMatch
            if (gm.active && gm.best >= 0) root.selectRail(gm.best)
        } else {
            var wm = root.windowMatch
            if (wm.active && wm.best >= 0) {
                root.gridKey = wm.items[wm.best].address
                root.zone = "grid"
            }
        }
        root.reconcile()
    }

    // The text of a key press. True when it went into the filter.
    function typeText(text) {
        if (root.picking !== null || root.drag !== null) return false
        var next = Filter.append(root.query, text, Filter.MAX_QUERY)
        if (next === root.query) return false
        root.keyboardUsed()
        root.setQuery(next)
        return true
    }

    function backspace() {
        if (root.query === "") return false
        root.keyboardUsed()
        root.setQuery(Filter.backspace(root.query))
        return true
    }

    function clearQuery() {
        root.setQuery("")
    }

    // ====================================================================
    // Opening and closing
    // ====================================================================
    function show(view) {
        var want = view === "groups" || view === "windows" ? view : ""
        if (root.opened) {
            if (want !== "") root.setView(want)
            return
        }
        var s = root.pickScreen()
        if (!s) return
        exitTimer.stop()
        releaseTimer.stop()
        // An activation still waiting to be confirmed belongs to the last time.
        confirmTimer.stop()
        root.pendingAddress = ""
        root.screen = s
        root.screenName = String(s.name || "")
        root.query = ""
        root.picking = null
        root.returnZone = "grid"
        root.drag = null
        root.dropTarget = 0
        root.hoverWorkspace = 0
        root.dismissToast()
        root.keyboardUsed()
        root.view = want !== "" ? want : root.defaultView
        if (root.captureState !== "ok") {
            root.captureState = "unknown"
            root.captureFailures = 0
        }
        root.probeLimit = 2
        root.signature = ""
        root.rebuild()
        root.selectInitial()
        root.present = true
        root.opened = true
        // The geometry Quickshell holds may be old; the answer arrives through
        // the watchers and gives a second, exact snapshot.
        root.refreshHyprland()
    }

    function selectInitial() {
        var i
        var at = root.focusedStripIndex()
        root.stripKey = at >= 0 ? root.workspaces[at].id : 0
        var active = null
        for (i = 0; i < root.windows.length; i++) {
            if (root.windows[i].active === true) {
                active = root.windows[i]
                break
            }
        }
        if (root.view === "groups") {
            var gs = root.visibleGroups
            var g = active ? Model.indexOfKey(gs, active.groupKey) : -1
            if (g < 0 && gs.length > 0) g = 0
            root.railKey = g >= 0 ? gs[g].key : ""
            if (g >= 0 && gs[g].windows.length > 0) root.gridKey = active && gs[g].key === active.groupKey ? active.address : gs[g].windows[0].address
            else root.gridKey = ""
            root.zone = gs.length > 0 ? "rail" : "strip"
        } else {
            var items = root.visibleWindows
            root.gridKey = active ? active.address : (items.length > 0 ? items[0].address : "")
            root.zone = items.length > 0 ? "grid" : "strip"
        }
        root.reconcile()
    }

    function setView(view) {
        var v = view === "groups" ? "groups" : "windows"
        if (root.view === v) return
        if (root.drag !== null) root.endDrag(false)
        if (root.picking !== null) root.cancelPick()
        var w = root.selectedWindow
        root.view = v
        if (v === "groups") {
            // Stay with the app of the window that was selected.
            var gs = root.visibleGroups
            var at = w ? Model.indexOfKey(gs, w.groupKey) : -1
            if (at < 0 && gs.length > 0) at = 0
            root.railKey = at >= 0 ? gs[at].key : ""
            if (at >= 0 && gs[at].windows.length > 0) root.gridKey = w && gs[at].key === w.groupKey ? w.address : gs[at].windows[0].address
            else root.gridKey = ""
            root.zone = "rail"
        } else {
            if (w) root.gridKey = w.address
            root.zone = "grid"
        }
        root.reconcile()
    }

    function toggleView() {
        root.setView(root.view === "groups" ? "windows" : "groups")
    }

    function close() {
        if (!root.opened) return
        if (root.drag !== null) root.endDrag(false)
        root.picking = null
        root.opened = false
        rebuildTimer.stop()
        softTimer.stop()
        refreshTimer.stop()
        captureTimer.stop()
        toastTimer.stop()
        hoverTimer.stop()
        exitTimer.interval = Math.max(0, root.look.exit)
        exitTimer.restart()
    }

    function toggle() {
        if (root.opened) root.close()
        else root.show("")
    }

    // The exit animation is over: drop the surface.
    function vanish() {
        if (root.opened) return
        root.present = false
        releaseTimer.restart()
        root.maybeConfirm()
    }

    // A moment later, once the surface and its items are gone: let go of every
    // Hyprland object. Closed, the module holds no window, no record, no timer.
    function release() {
        if (root.opened || root.present) return
        root.windows = []
        root.byAddress = ({})
        root.workspaces = []
        root.groups = []
        root.monitors = []
        root.tally = ({ windows: 0, minimized: 0, workspaces: 0, groups: 0, monitors: 0 })
        root.signature = ""
        root.iconCache = ({})
        root.stripKey = 0
        root.railKey = ""
        root.gridKey = ""
        root.query = ""
        root.toast = null
        root.undoMoves = []
        root.captureActive = 0
        root.captureLive = 0
    }

    // Escape: one step back.
    function back() {
        if (root.drag !== null) root.endDrag(false)
        else if (root.picking !== null) root.cancelPick()
        else if (root.query !== "") root.clearQuery()
        else root.close()
    }

    Timer { id: exitTimer; interval: 180; onTriggered: root.vanish() }
    Timer { id: releaseTimer; interval: 80; onTriggered: root.release() }

    // ====================================================================
    // Acting on Hyprland. guard.js builds every string; send() is the one
    // place a string leaves, and it checks each once more.
    // ====================================================================
    function send(plan) {
        var sent = 0
        if (!plan) return sent
        for (var i = 0; i < plan.length; i++) {
            if (!Guard.isSafeDispatch(plan[i])) {
                console.warn("tahoe-overview: refused a dispatch that did not pass validation")
                continue
            }
            try {
                Hyprland.dispatch(plan[i])
                sent++
            } catch (e) {
                console.warn("tahoe-overview: dispatch failed")
            }
        }
        return sent
    }

    // A plan that changes the focus waits until the overlay has let go of the
    // keyboard: Hyprland refuses to focus a window while a layer holds it.
    property var pending: []
    property string pendingAddress: ""
    property bool flushed: true

    function commit(plan, address) {
        if (!plan || plan.length === 0) {
            root.close()
            return
        }
        root.pending = plan
        root.pendingAddress = address || ""
        root.flushed = false
        root.close()
        activateTimer.restart()
    }

    function flush() {
        var plan = root.pending
        root.pending = []
        root.flushed = true
        root.send(plan)
        root.maybeConfirm()
    }

    function maybeConfirm() {
        if (root.flushed && !root.present && root.pendingAddress !== "") confirmTimer.restart()
    }

    // Once the surface is gone: if the window asked for did not get the focus
    // (the request came while the layer still held the keyboard), ask again.
    function confirm() {
        var address = root.pendingAddress
        root.pendingAddress = ""
        if (address === "" || root.opened) return
        if (root.activeAddress() === address || !root.exists(address)) return
        root.send([Guard.focusWindow(address), Guard.raiseWindow(address)])
    }

    Timer { id: activateTimer; interval: 60; onTriggered: root.flush() }
    Timer { id: confirmTimer; interval: 90; onTriggered: root.confirm() }

    // Brings a window to the front and closes the overview. A minimized window
    // comes back onto the workspace in front first.
    function activateWindow(w) {
        if (!w) return
        var address = Guard.normalizeAddress(String(w.address || ""))
        if (address === "" || !root.exists(address)) {
            root.touch()
            return
        }
        root.commit(Guard.activateWindowPlan(address, w.minimized === true, root.currentWorkspaceId()), address)
    }

    // Goes to a workspace and closes the overview.
    function activateWorkspace(ws) {
        if (!ws) return
        var id = Guard.workspaceId(ws.id)
        if (id === 0) return
        if (ws.isNew === true && !root.canCreate) {
            root.notify(root.tr("A new desktop opens on the display that has the focus"), false)
            return
        }
        // Asking for the workspace already in front would toggle back to the
        // previous one where workspace_back_and_forth is set.
        if (ws.focused === true) {
            root.close()
            return
        }
        root.commit([Guard.focusWorkspace(id)], "")
    }

    // Brings the most recent window of an app to the front.
    function activateGroup(group) {
        if (!group || !group.windows || group.windows.length === 0) return
        root.activateWindow(group.windows[0])
    }

    // Return: whatever is selected.
    function activate() {
        if (root.picking !== null) root.commitPick(root.selectedWorkspace)
        else if (root.zone === "strip") root.activateWorkspace(root.selectedWorkspace)
        else if (root.zone === "rail") root.activateGroup(root.stageGroup)
        else root.activateWindow(root.selectedWindow)
    }

    // The workspace of the overlay's monitor the user calls `label` ("1".."10").
    function workspaceBySlot(label) {
        for (var i = 0; i < root.workspaces.length; i++) {
            var ws = root.workspaces[i]
            if (ws.primary === true && ws.isNew !== true && ws.label === label) return ws
        }
        return null
    }

    // Whether moving `list` to `ws` would do anything, and may be done.
    function accepts(ws, list) {
        if (!ws || !list || list.length === 0) return false
        var id = Guard.workspaceId(ws.id)
        if (id === 0) return false
        var useful = false
        var local = false
        for (var i = 0; i < list.length; i++) {
            var w = list[i]
            if (!w) continue
            if (w.minimized === true || w.workspace !== id) useful = true
            if (w.monitor === root.screenName) local = true
        }
        if (!useful) return false
        // Hyprland creates a workspace on the monitor of the first window sent
        // to it, so a new desktop here needs a window from this monitor.
        return ws.isNew === true ? local : true
    }

    function canDrop(ws) {
        return root.cargo !== null && root.accepts(ws, root.cargo)
    }

    // Moves windows to a workspace without following them. The overview stays
    // open and offers to undo. This is the only thing that rearranges windows,
    // and only ever from a drop or from a desktop the user chose.
    function moveWindows(list, ws) {
        if (!root.opened || !ws || !list || list.length === 0) return false
        var entries = []
        for (var i = 0; i < list.length; i++) {
            if (list[i]) entries.push({ address: list[i].address, workspace: list[i].workspace, monitor: list[i].monitor })
        }
        var plan = Guard.movePlan(entries, ws.id, { create: ws.isNew === true, monitor: root.screenName })
        if (plan.dispatches.length === 0) {
            if (plan.reason === "needs-local-window") root.notify(root.tr("A new desktop starts with a window from this display"), false)
            else if (plan.reason === "nothing-to-move") root.notify(root.tr("Already on %1").arg(root.desktopName(ws)), false)
            return false
        }
        if (root.send(plan.dispatches) === 0) return false
        var undoable = []
        for (var j = 0; j < plan.moved.length; j++) {
            if (Guard.isWorkspaceId(plan.moved[j].from)) undoable.push(plan.moved[j])
        }
        var n = plan.moved.length
        var text = n === 1 ? root.tr("Moved 1 window to %1").arg(root.desktopName(ws))
                           : root.tr("Moved %1 windows to %2").arg(n).arg(root.desktopName(ws))
        root.notify(text, undoable.length > 0)
        root.undoMoves = undoable
        root.scheduleRefresh()
        return true
    }

    // Sends the windows of the last move back where they were.
    function undo() {
        var moves = root.undoMoves
        if (!root.opened || !moves || moves.length === 0) return false
        var plan = Guard.undoPlan(moves)
        root.undoMoves = []
        if (plan.dispatches.length === 0 || root.send(plan.dispatches) === 0) {
            root.dismissToast()
            return false
        }
        root.notify(plan.restored === 1 ? root.tr("Moved 1 window back") : root.tr("Moved %1 windows back").arg(plan.restored), false)
        root.scheduleRefresh()
        return true
    }

    // ---- Choosing a desktop (keyboard and button path of the same move) ----
    // kind "window": the selected card. kind "group": every window of the
    // selected app that is on a desktop (minimized ones stay where they are).
    // Anything else: the group when the keyboard is on the app groups, else
    // the window.
    function beginPick(kind) {
        if (!root.opened || root.drag !== null || root.picking !== null || root.workspaces.length === 0) return false
        var want = kind === "group" || kind === "window" ? kind : (root.view === "groups" && root.zone !== "grid" ? "group" : "window")
        var list = []
        var name = ""
        if (want === "group") {
            var g = root.stageGroup
            if (!g) return false
            for (var i = 0; i < g.windows.length; i++) {
                if (g.windows[i].minimized !== true) list.push(g.windows[i])
            }
            name = g.name
        } else {
            var w = root.selectedWindow
            if (!w) return false
            list.push(w)
            name = w.name
        }
        if (list.length === 0) {
            root.notify(root.tr("No windows to move"), false)
            return false
        }
        root.returnZone = root.zone === "strip" ? (root.view === "groups" ? "rail" : "grid") : root.zone
        root.hoverWorkspace = 0
        root.picking = { kind: want, windows: list, name: String(name || ""), count: list.length }
        // Start on the desktop in front, unless everything is there already.
        var start = root.focusedStripIndex()
        if (start < 0 || !root.accepts(root.workspaces[start], list)) {
            start = -1
            for (var k = 0; k < root.workspaces.length; k++) {
                if (root.accepts(root.workspaces[k], list)) {
                    start = k
                    break
                }
            }
        }
        if (start >= 0) root.stripKey = root.workspaces[start].id
        root.zone = "strip"
        return true
    }

    function cancelPick() {
        if (root.picking === null) return
        root.picking = null
        root.zone = root.returnZone
        root.reconcile()
    }

    function commitPick(ws) {
        var p = root.picking
        if (p === null) return false
        if (!ws || !root.accepts(ws, p.windows)) return false
        root.picking = null
        root.zone = root.returnZone
        var ok = root.moveWindows(p.windows, ws)
        root.reconcile()
        return ok
    }

    // ---- Dragging (pointer path of the same move) --------------------------
    function beginDrag(list, name, icon, x, y) {
        if (!root.opened || root.picking !== null || !list || list.length === 0) return false
        root.hoverWorkspace = 0
        root.dropTarget = 0
        root.dragX = x
        root.dragY = y
        root.drag = { windows: list, name: String(name || ""), icon: String(icon || ""), count: list.length }
        return true
    }

    function moveDrag(x, y) {
        if (root.drag === null) return
        root.dragX = x
        root.dragY = y
    }

    // A workspace tile says the dragged windows are (or are no longer) over it.
    function setDropTarget(id, inside) {
        if (root.drag === null) return
        if (inside) root.dropTarget = id
        else if (root.dropTarget === id) root.dropTarget = 0
    }

    function endDrag(commit) {
        var d = root.drag
        if (d === null) return false
        var at = Model.indexOfWorkspace(root.workspaces, root.dropTarget)
        root.drag = null
        root.dropTarget = 0
        if (commit !== true || at < 0) return false
        return root.moveWindows(d.windows, root.workspaces[at])
    }

    // ---- Messages -----------------------------------------------------------
    function notify(text, undo) {
        if (undo !== true) root.undoMoves = []
        root.toast = { text: String(text || ""), undo: undo === true }
        toastTimer.restart()
    }

    function dismissToast() {
        toastTimer.stop()
        root.toast = null
        root.undoMoves = []
    }

    Timer { id: toastTimer; interval: 6000; onTriggered: root.dismissToast() }

    // ---- Previews (called by WindowThumbnail) ----------------------------
    function captureStarted() {
        root.captureActive++
    }

    function captureStopped() {
        root.captureActive = Math.max(0, root.captureActive - 1)
    }

    function adjustLiveCaptures(delta) {
        root.captureLive = Math.max(0, root.captureLive + delta)
    }

    function captureGotFrame() {
        if (root.captureState !== "ok") root.captureState = "ok"
    }

    function captureTimedOut() {
        if (root.captureState !== "unknown") return
        root.captureFailures++
        if (root.captureFailures >= 2) root.captureState = "unsupported"
    }

    // The compositor refused one window before its first frame (a hidden
    // member of a group, say). That says nothing about the others: let one
    // more card try, up to a few.
    function captureRefused() {
        if (root.captureState === "unknown" && root.probeLimit < 6) root.probeLimit++
    }

    // ====================================================================
    // IPC
    // ====================================================================
    // Counts and modes only: no title, no app, no address, no typed text.
    function report() {
        var t = root.opened ? root.tally : root.census()
        return {
            opened: root.opened,
            visible: root.present,
            view: root.view,
            zone: root.zone,
            mode: root.drag !== null ? "drag" : (root.picking !== null ? "pick" : (root.query !== "" ? "filter" : "browse")),
            pick: root.picking !== null ? root.picking.kind : "",
            queryLength: root.query.length,
            counts: {
                windows: t.windows,
                minimized: t.minimized,
                workspaces: t.workspaces,
                groups: t.groups,
                monitors: t.monitors,
                shownWindows: root.opened ? root.gridItems.length : 0,
                shownGroups: root.opened && root.view === "groups" ? root.visibleGroups.length : 0
            },
            selection: { strip: root.stripIndex, rail: root.railIndex, grid: root.gridIndex },
            thumbnails: {
                enabled: root.thumbnails,
                live: root.liveThumbnails,
                limit: root.maxThumbnails,
                support: root.captureState,
                active: root.captureActive,
                liveNow: root.captureLive
            },
            undo: root.undoMoves.length,
            toast: root.toast !== null
        }
    }

    IpcHandler {
        target: "overview"

        function toggle(): void { root.toggle() }
        function open(): void { root.show("") }
        function close(): void { root.close() }
        // The windows grouped by app (opens the overview, or switches its view).
        function groups(): void { root.show("groups") }
        function windows(): void { root.show("windows") }
        function state(): string { return JSON.stringify(root.report()) }
    }

    Component.onCompleted: {
        // The first lookup only starts the scan of the desktop entries.
        try { DesktopEntries.heuristicLookup("tahoe-overview-warmup") } catch (e) {}
    }

    Loader {
        active: root.present
        sourceComponent: OverviewWindow { controller: root }
    }
}
