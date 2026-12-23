// SPDX-License-Identifier: GPL-3.0-or-later
// Derived from lickintosh src/ui/switcher/WindowSwitcher.qml (GPL-3.0-or-later), modified 2026-12-23 for tahoe-shell.
//
// The Alt+Tab switcher. Changes from lickintosh:
//   - lists every window (most recently used first) instead of one icon per
//     app; `switcher.groupByApp` brings the per-app strip back;
//   - the order is Hyprland's own focus history (`hyprctl clients -j`,
//     focusHistoryID), kept current from focus events in between;
//   - windows minimized by Omarchy (workspace special:minimized) are listed
//     dimmed and come back to the workspace in front on commit;
//   - the overlay takes no keyboard focus. Every key is a Hyprland bind on a
//     global shortcut: Tab, Shift+Tab, the release of ALT (`switcher-commit`)
//     and Escape (`switcher-cancel`). An overlay that grabs the keyboard
//     cannot see a release that happens before it has focus (a quick Alt+Tab
//     tap), and on this desktop the grab itself makes fcitx5 let go of the
//     keys it was holding for the window underneath, which Hyprland then
//     reports as a release of ALT while ALT is still down (tested).
//     `switcher.grabKeyboard` brings lickintosh's exclusive overlay back
//     (arrows, Return and Escape then work without binds);
//   - the overlay appears after `switcher.showDelay` ms, so a quick tap
//     switches without flashing it.
//
// Keys, to be bound in Hyprland:
//   global  <appid>:switcher-next | switcher-prev | switcher-commit | switcher-cancel
//   ipc     switcher next | prev | commit | cancel | state
// <appid> is "tahoe", or $TAHOE_SWITCHER_APPID (development instances).
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.components.glass
import qs.components
import qs.services

Scope {
    id: root

    readonly property string appid: Quickshell.env("TAHOE_SWITCHER_APPID") || "tahoe"
    readonly property string minimizedWorkspace: "special:minimized"
    // TAHOE_SWITCHER_DEBUG=1 logs every step with where it came from.
    readonly property bool debug: (Quickshell.env("TAHOE_SWITCHER_DEBUG") || "") !== ""
    function trace(what) {
        if (root.debug) console.log("[switcher] " + what + " opened=" + root.opened + " shown=" + root.shown + " index=" + root.index + " n=" + root.items.length)
    }

    // Logical state. `opened` is true from the first Tab to commit/cancel;
    // `shown` follows a little later and creates the overlay.
    property bool opened: false
    property bool shown: false
    property var items: []
    property int index: 0
    // Window addresses ("0x…"), most recently focused first.
    property var mru: []
    property var pending: null

    readonly property var cfg: ShellConfig.options && ShellConfig.options.switcher ? ShellConfig.options.switcher : null
    readonly property bool groupByApp: !!(cfg && cfg.groupByApp === true)
    readonly property int showDelay: cfg && cfg.showDelay !== undefined ? Math.max(0, cfg.showDelay) : 120
    readonly property bool grab: !!(cfg && cfg.grabKeyboard === true)
    // The overlay has the keyboard (grab mode only).
    property bool focused: false

    // The release of ALT as Hyprland saw it. Once a grabbing overlay has the
    // keyboard it sees the release itself, and what Hyprland reports at that
    // point is the input method dropping its keys, not the user.
    function released(how) {
        if (root.grab && root.focused) {
            root.trace("ignored " + how)
            return
        }
        root.trace(how)
        root.commit()
    }

    function normalize(address) {
        var a = String(address || "").toLowerCase()
        if (a === "") return ""
        return a.indexOf("0x") === 0 ? a : "0x" + a
    }

    function toplevels() {
        try {
            return Hyprland.toplevels.values || []
        } catch (e) {
            return []
        }
    }

    // Quickshell only learns the focused window from the next focus event, so
    // until one arrives the head of Hyprland's focus history stands in for
    // it, provided it is on the workspace in front (otherwise nothing is
    // focused: an empty workspace).
    property bool sawFocus: false

    function activeAddress() {
        try {
            var t = Hyprland.activeToplevel
            if (t) return root.normalize(t.address)
            if (root.sawFocus || root.mru.length === 0) return ""
            var front = Hyprland.focusedWorkspace
            var vals = root.toplevels()
            for (var i = 0; i < vals.length; i++) {
                if (vals[i] && root.normalize(vals[i].address) === root.mru[0])
                    return front && vals[i].workspace && vals[i].workspace.id === front.id ? root.mru[0] : ""
            }
            return ""
        } catch (e) {
            return ""
        }
    }

    function track() {
        if (root.opened || root.pending) return
        var a = Hyprland.activeToplevel ? root.normalize(Hyprland.activeToplevel.address) : ""
        if (a === "" || root.mru[0] === a) return
        var list = [a]
        for (var i = 0; i < root.mru.length && list.length < 200; i++) {
            if (root.mru[i] !== a) list.push(root.mru[i])
        }
        root.mru = list
    }

    // Hyprland's focus history is the authority; events only keep it current.
    function seed(text) {
        var clients
        try {
            clients = JSON.parse(text)
        } catch (e) {
            return
        }
        if (!Array.isArray(clients) || root.opened) return
        clients = clients.filter(function(c) { return c && c.address && c.focusHistoryID >= 0 })
        clients.sort(function(a, b) { return a.focusHistoryID - b.focusHistoryID })
        root.mru = clients.map(function(c) { return root.normalize(c.address) })
    }

    function describe(t) {
        var ipc = t.lastIpcObject || {}
        var appId = (t.wayland && t.wayland.appId) || ipc.class || ipc.initialClass || ""
        var title = t.title || (t.wayland && t.wayland.title) || ipc.title || ""
        var ws = t.workspace
        var wsName = ws ? String(ws.name || "") : String((ipc.workspace && ipc.workspace.name) || "")
        var wsId = ws ? ws.id : ((ipc.workspace && ipc.workspace.id) || 0)
        return {
            addr: root.normalize(t.address),
            appId: appId,
            title: title,
            wsId: wsId,
            minimized: wsName === root.minimizedWorkspace,
            // Scratchpads and other special workspaces have their own toggles.
            listed: wsName === root.minimizedWorkspace || wsName.indexOf("special:") !== 0
        }
    }

    function decorate(w) {
        var entry = null
        try {
            entry = w.appId !== "" ? DesktopEntries.heuristicLookup(w.appId) : null
        } catch (e) {
            entry = null
        }
        var icon = entry && entry.icon ? IconResolver.byName(entry.icon) : ""
        if (icon === "" && w.appId !== "") icon = IconResolver.byName(w.appId)
        if (icon === "" && w.appId !== "") icon = IconResolver.byName(w.appId.toLowerCase())
        if (icon === "") icon = IconResolver.generic()
        w.icon = icon || ""
        w.name = entry && entry.name ? entry.name : (w.appId !== "" ? w.appId : w.title)
        w.count = 1
        return w
    }

    function build() {
        var all = []
        var byAddr = {}
        var vals = root.toplevels()
        for (var i = 0; i < vals.length; i++) {
            var t = vals[i]
            if (!t || !t.address) continue
            var w = root.describe(t)
            if (!w.listed || (w.appId === "" && w.title === "")) continue
            all.push(w)
            byAddr[w.addr] = w
        }

        var order = []
        var used = {}
        function take(addr) {
            if (byAddr[addr] && !used[addr]) {
                used[addr] = true
                order.push(byAddr[addr])
            }
        }
        take(root.activeAddress())
        for (var m = 0; m < root.mru.length; m++) take(root.mru[m])
        for (var j = 0; j < all.length; j++) take(all[j].addr)

        var out = []
        var seen = {}
        for (var k = 0; k < order.length; k++) {
            var o = order[k]
            if (root.groupByApp && o.appId !== "") {
                if (seen[o.appId] !== undefined) {
                    out[seen[o.appId]].count++
                    continue
                }
                seen[o.appId] = out.length
            }
            out.push(root.decorate(o))
        }
        return out
    }

    function exists(addr) {
        var vals = root.toplevels()
        for (var i = 0; i < vals.length; i++) {
            if (vals[i] && root.normalize(vals[i].address) === addr) return true
        }
        return false
    }

    property double lastStep: 0
    readonly property int stepInterval: 70

    function step(direction) {
        var fresh = !root.opened
        if (!root.opened) {
            var list = root.build()
            if (list.length === 0) return
            root.items = list
            // The focused window sits first, so the first Tab lands on the
            // previous one. With nothing focused (or a scratchpad in front),
            // the first Tab lands on the first entry.
            root.index = list[0].addr === root.activeAddress() ? 0 : (direction >= 0 ? -1 : 0)
            root.opened = true
            if (root.showDelay > 0) showTimer.restart()
            else root.shown = true
        }
        var n = root.items.length
        if (n === 0) return
        // A held Tab repeats at the keyboard's rate (25 ms here), far too
        // fast to stop on an icon; the first step is never held back.
        var now = Date.now()
        if (!fresh && now - root.lastStep < root.stepInterval) return
        root.lastStep = now
        root.index = (root.index + (direction >= 0 ? 1 : n - 1) + n) % n
        idleTimer.restart()
    }

    function close() {
        idleTimer.stop()
        showTimer.stop()
        root.opened = false
        root.shown = false
        root.focused = false
        reseedTimer.restart()
    }

    function cancel() {
        if (!root.opened) return
        root.close()
    }

    function commit() {
        if (!root.opened) return
        var target = root.items[root.index]
        var wasShown = root.shown
        root.close()
        if (!target || target.addr === "") return
        root.pending = target
        // A grabbing overlay holds the keyboard; let it go before focus moves.
        if (wasShown && root.grab) focusTimer.restart()
        else root.activate()
    }

    function activate() {
        var t = root.pending
        root.pending = null
        // Closed while the switcher was up: nothing to do, focus falls back
        // to where it was.
        if (!t || !root.exists(t.addr)) return
        root.trace("activate " + t.addr)
        var target = 'window = "address:' + t.addr + '"'
        if (t.minimized) {
            var ws = Hyprland.focusedWorkspace
            if (ws && ws.id > 0) Hyprland.dispatch('hl.dsp.window.move({ workspace = "' + ws.id + '", ' + target + ' })')
        }
        Hyprland.dispatch('hl.dsp.focus({ ' + target + ' })')
        Hyprland.dispatch('hl.dsp.window.alter_zorder({ mode = "top", ' + target + ' })')
    }

    Timer { id: focusTimer; interval: 40; onTriggered: root.activate() }
    Timer { id: showTimer; interval: root.showDelay; onTriggered: if (root.opened) root.shown = true }
    // A missed ALT release must not leave the keyboard grabbed for good.
    Timer { id: idleTimer; interval: 6000; onTriggered: { root.trace("idle commit"); root.commit() } }
    Timer { id: reseedTimer; interval: 400; onTriggered: if (!root.opened && !clients.running) clients.running = true }

    Process {
        id: clients
        command: ["hyprctl", "clients", "-j"]
        stdout: StdioCollector { onStreamFinished: root.seed(text) }
    }

    // A window closed while the strip is up leaves it.
    function prune() {
        if (!root.opened) return
        var kept = root.items.filter(function(w) { return root.exists(w.addr) })
        if (kept.length === root.items.length) return
        if (kept.length === 0) {
            root.cancel()
            return
        }
        var current = root.items[root.index]
        var at = current ? kept.indexOf(current) : -1
        root.items = kept
        root.index = at >= 0 ? at : Math.min(root.index, kept.length - 1)
    }

    Connections {
        target: Hyprland.toplevels
        ignoreUnknownSignals: true
        function onValuesChanged() { root.prune() }
    }

    Connections {
        target: Hyprland
        ignoreUnknownSignals: true
        function onActiveToplevelChanged() {
            root.sawFocus = true
            root.track()
        }
    }

    Component.onCompleted: {
        // The first lookup only starts the scan of the desktop entries.
        try { DesktopEntries.heuristicLookup("tahoe-switcher-warmup") } catch (e) {}
        root.track()
        clients.running = true
    }

    IpcHandler {
        target: "switcher"
        function next(): void { root.trace("ipc next"); root.step(1) }
        function prev(): void { root.trace("ipc prev"); root.step(-1) }
        function commit(): void { root.trace("ipc commit"); root.commit() }
        function cancel(): void { root.trace("ipc cancel"); root.cancel() }
        function state(): string {
            return JSON.stringify({
                opened: root.opened,
                shown: root.shown,
                index: root.index,
                appid: root.appid,
                items: (root.opened ? root.items : root.build()).map(function(w) {
                    return { addr: w.addr, app: w.appId, name: w.name, title: w.title, ws: w.wsId, minimized: w.minimized, count: w.count, icon: w.icon }
                })
            })
        }
    }

    // The compositor reads this local marker synchronously on Tab. Clear it
    // on unload. A dead PID also triggers native cycling after a shell crash.
    FileView {
        id: switcherPid
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/" + root.appid + "-switcher.pid"
        printErrors: false
        blockWrites: true
        Component.onCompleted: switcherPid.setText(String(Quickshell.processId))
        Component.onDestruction: switcherPid.setText("")
    }

    GlobalShortcut {
        appid: root.appid
        name: "switcher-next"
        description: "Next window"
        onPressed: { root.trace("global next"); root.step(1) }
    }

    GlobalShortcut {
        appid: root.appid
        name: "switcher-prev"
        description: "Previous window"
        onPressed: { root.trace("global prev"); root.step(-1) }
    }

    // Bound to the release of ALT. A release bind delivers "released", a
    // press bind "pressed"; both mean the same here.
    GlobalShortcut {
        appid: root.appid
        name: "switcher-commit"
        description: "Switch to the selected window"
        onPressed: root.released("global commit (pressed)")
        onReleased: root.released("global commit (released)")
    }

    GlobalShortcut {
        appid: root.appid
        name: "switcher-cancel"
        description: "Close the window switcher"
        onPressed: { root.trace("global cancel"); root.cancel() }
    }

    Loader {
        active: root.shown

        sourceComponent: PanelWindow {
            id: win

            screen: {
                var focused = Hyprland.focusedMonitor
                if (focused) {
                    var s = Quickshell.screens.find(function(sc) { return sc.name === focused.name })
                    if (s) return s
                }
                return Quickshell.screens[0]
            }

            readonly property int count: root.items.length
            readonly property real maxWidth: Math.max(240, (screen ? screen.width : 1200) - 120)
            readonly property real cell: Math.max(64, Math.min(96, (maxWidth - 40) / Math.max(1, count)))
            readonly property real iconSize: cell * 0.7
            readonly property real stripWidth: Math.min(count * cell, maxWidth - 40)

            WlrLayershell.namespace: "tahoe-switcher"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: root.grab ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
            exclusionMode: ExclusionMode.Ignore
            color: "transparent"
            implicitWidth: Math.max(360, stripWidth + 40)
            implicitHeight: cell + 78

            GlassBackdrop { id: backdrop; element: "switcher" }

            Item {
                id: panel
                anchors.fill: parent
                focus: true
                opacity: 0
                scale: 0.96

                property bool hoverArmed: false
                property real hoverX: -1
                property real hoverY: -1

                onActiveFocusChanged: root.focused = root.grab && activeFocus

                Component.onCompleted: {
                    if (root.grab) forceActiveFocus()
                    opacity = 1
                    scale = 1
                }

                Behavior on opacity { NumberAnimation { duration: ShellConfig.options.appearance.reduceMotion ? 0 : 120; easing.type: Easing.OutCubic } }
                Behavior on scale { NumberAnimation { duration: ShellConfig.options.appearance.reduceMotion ? 0 : 140; easing.type: Easing.OutCubic } }

                Keys.onPressed: function(event) {
                    root.trace("key press " + event.key)
                    if (event.key === Qt.Key_Tab) root.step(1)
                    else if (event.key === Qt.Key_Backtab) root.step(-1)
                    else if (event.key === Qt.Key_Right) root.step(1)
                    else if (event.key === Qt.Key_Left) root.step(-1)
                    else if (event.key === Qt.Key_Escape) root.cancel()
                    else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) root.commit()
                    else return
                    event.accepted = true
                }

                Keys.onReleased: function(event) {
                    root.trace("key release " + event.key)
                    if (event.key === Qt.Key_Alt || event.key === Qt.Key_Meta) {
                        root.commit()
                        event.accepted = true
                    }
                }

                BoxGlass {
                    anchors.fill: parent
                    backdrop: backdrop
                    radius: 30
                    color: Theme.isLight ? "#30ffffff" : "#30000000"
                    light: "#55ffffff"
                    rimSize: 0.014
                    rimStrength: 1.1
                }

                ListView {
                    id: strip
                    anchors.top: parent.top
                    anchors.topMargin: 18
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: win.stripWidth
                    height: win.cell
                    orientation: ListView.Horizontal
                    interactive: false
                    clip: contentWidth > width
                    model: root.items
                    currentIndex: root.index
                    highlightFollowsCurrentItem: true
                    highlightMoveDuration: 120
                    highlight: Item {
                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: 3
                            radius: 20
                            color: Theme.isLight ? "#26000000" : "#33ffffff"
                        }
                    }

                    delegate: Item {
                        id: cellItem
                        required property var modelData
                        required property int index
                        width: win.cell
                        height: win.cell

                        Image {
                            anchors.centerIn: parent
                            width: win.iconSize
                            height: win.iconSize
                            source: cellItem.modelData.icon || ""
                            sourceSize.width: 128
                            sourceSize.height: 128
                            fillMode: Image.PreserveAspectFit
                            asynchronous: false
                            smooth: true
                            opacity: cellItem.modelData.minimized ? 0.5 : 1
                        }

                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            // Only a pointer that has really moved selects. One
                            // resting where the strip appears also gets a
                            // motion event, and must not change the selection.
                            onPositionChanged: function(mouse) {
                                var p = mapToItem(panel, mouse.x, mouse.y)
                                if (!panel.hoverArmed) {
                                    if (panel.hoverX < 0) {
                                        panel.hoverX = p.x
                                        panel.hoverY = p.y
                                        return
                                    }
                                    if (Math.abs(p.x - panel.hoverX) + Math.abs(p.y - panel.hoverY) < 8) return
                                    panel.hoverArmed = true
                                }
                                if (root.index !== cellItem.index) {
                                    root.index = cellItem.index
                                    idleTimer.restart()
                                }
                            }
                            onClicked: {
                                root.index = cellItem.index
                                root.commit()
                            }
                        }
                    }
                }

                CFText {
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 18
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: parent.width - 40
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                    maximumLineCount: 1
                    textFormat: Text.PlainText
                    font.pixelSize: 15
                    text: {
                        var a = root.items[root.index]
                        if (!a) return ""
                        if (a.count > 1) return a.name + "  (" + a.count + ")"
                        if (root.groupByApp || !a.title || a.title === a.name) return a.name
                        return a.name + " — " + a.title
                    }
                }
            }
        }
    }
}
