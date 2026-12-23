pragma Singleton
pragma ComponentBehavior: Bound

// tahoe-shell's NotifService (written 2026-12-23). It keeps the name and a few
// member names of lickintosh's src/ui/topbar/statusarea/notifcenter/NotifService.qml
// (GPL-3.0-or-later) so ported views need fewer edits, but shares no behaviour:
//
//   lickintosh's NotifService IS the notification daemon (NotificationServer).
//   Here the daemon is the Omarchy shell and must stay so. This singleton only
//   READS what Omarchy has stored, and asks Omarchy to act through its IPC.
//   It never owns org.freedesktop.Notifications.
//
// Sources (internal Omarchy formats, so everything is parsed defensively: a
// missing or malformed file gives an empty list, never an exception):
//   ~/.local/state/omarchy/notifications/live.json     notifications on screen
//   ~/.local/state/omarchy/notifications/history.json  closed ones, newest first
//   ~/.local/state/omarchy/notifications/quiet.json    {"dnd": bool}
//   `omarchy-shell notifications isDnd`                 prints on/off

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    reloadableId: "notifService"

    readonly property string stateDir: {
        var o = Quickshell.env("TAHOE_OMARCHY_STATE")
        return (o ? o : Quickshell.env("HOME") + "/.local/state/omarchy") + "/notifications"
    }

    // ---- Do Not Disturb ----------------------------------------------------
    // Read-only mirror of Omarchy's state. Change it with toggleDnd()/setDnd().
    property bool dndEnabled: false

    function refreshDnd() {
        if (!dndProc.running) dndProc.running = true
    }

    function toggleDnd() {
        root._act(["toggleDnd"])
    }

    function setDnd(on) {
        root._act(["setDnd", on ? "true" : "false"])
    }

    // ---- Notifications -----------------------------------------------------
    // Each entry is a plain object:
    //   key       string  Omarchy's id for the notification
    //   app       string  application name ("" when the sender gave none)
    //   appIcon   string  icon name or path, as sent
    //   summary   string
    //   body      string
    //   urgency   int     0 low, 1 normal, 2 critical
    //   ts        real    seconds since the epoch
    //   time      real    the same in milliseconds, for new Date(time)
    //   live      bool    true while it is still on screen
    //   closedReason string  "" while live
    //   glyph     string  Omarchy's Nerd Font glyph for it, often ""
    property var live: []      // on screen now, newest first
    property var history: []   // closed, newest first
    // Both, live first, no key twice.
    readonly property var notifications: {
        var seen = {}
        var out = []
        var all = root.live.concat(root.history)
        for (var i = 0; i < all.length; i++) {
            if (seen[all[i].key]) continue
            seen[all[i].key] = true
            out.push(all[i])
        }
        return out
    }

    readonly property int liveCount: root.live.length
    readonly property int count: root.notifications.length
    // lickintosh's name for the unread badge.
    readonly property int trackedCount: root.liveCount
    readonly property bool loaded: root._liveLoaded && root._historyLoaded

    // Emitted for a notification that appears in live.json after startup.
    signal incoming(var entry)

    readonly property var systemApps: ["NetworkManager", "udisks", "udisks2", "systemd", "polkit", "upower", "gnome-power-manager"]

    function isSystemNotif(n) {
        if (!n) return false
        return n.urgency === 2 || root.systemApps.indexOf(n.app) !== -1
    }

    // [{ appName, items: [entry, ...] }], in order of first appearance.
    function groupByApp(list) {
        var keys = []
        var groups = {}
        for (var i = 0; i < list.length; i++) {
            var n = list[i]
            var key = root.appLabel(n)
            if (!groups[key]) { groups[key] = []; keys.push(key) }
            groups[key].push(n)
        }
        return keys.map(function(k) { return { appName: k, items: groups[k] } })
    }

    // A name to show for the sender. Omarchy often stores app "" with the
    // desktop id in appIcon ("com.mitchellh.ghostty").
    function appLabel(n) {
        if (!n) return ""
        if (n.app) return n.app
        var entry = n.appIcon ? DesktopEntries.heuristicLookup(n.appIcon) : null
        if (entry && entry.name) return entry.name
        return n.summary || "Notification"
    }

    readonly property var systemGroupsList: root.groupByApp(root.notifications.filter(function(n) { return root.isSystemNotif(n) }))
    readonly property var appGroupsList: root.groupByApp(root.notifications.filter(function(n) { return !root.isSystemNotif(n) }))

    // Set by the notification centre while it is open.
    property bool centerOpened: false

    // ---- Actions, all through Omarchy --------------------------------------
    // Closes every notification on screen. History is Omarchy's and stays.
    function dismissAll() { root._act(["dismissAll"]) }

    // Closes the on-screen notification(s) whose summary contains this text.
    function dismiss(entry) {
        if (entry && entry.summary) root._act(["dismiss", String(entry.summary)])
    }

    function dismissGroup(items) {
        if (!items) return
        for (var i = 0; i < items.length; i++)
            if (items[i].live) root.dismiss(items[i])
    }

    // Omarchy's own history panel.
    function showHistory() { root._act(["showHistory"]) }

    function openAppOptions(entry) {
        if (!entry) return
        var de = DesktopEntries.heuristicLookup(entry.appIcon || entry.app || "")
        if (de) de.execute()
    }

    function reload() {
        liveFile.reload()
        historyFile.reload()
        quietFile.reload()
    }

    // ---- Internals ---------------------------------------------------------
    property bool _liveLoaded: false
    property bool _historyLoaded: false
    property var _knownLive: ({})

    function _str(v) { return typeof v === "string" ? v : (v === undefined || v === null ? "" : String(v)) }

    function _parse(text, isLive) {
        var out = []
        try {
            var data = JSON.parse(text && String(text).trim() !== "" ? text : "[]")
            if (!Array.isArray(data)) return out
            for (var i = 0; i < data.length; i++) {
                var n = data[i]
                if (!n || typeof n !== "object") continue
                var ts = Number(n.ts)
                if (!isFinite(ts)) ts = 0
                var urgency = Number(n.urgency)
                out.push({
                    key: root._str(n.key) || ((isLive ? "live" : "hist") + "_" + i + "_" + ts),
                    app: root._str(n.app),
                    appIcon: root._str(n.appIcon),
                    summary: root._str(n.summary),
                    body: root._str(n.body),
                    urgency: isFinite(urgency) ? urgency : 1,
                    ts: ts,
                    time: ts * 1000,
                    live: isLive,
                    closedReason: root._str(n.closed_reason),
                    glyph: root._str(n.glyph)
                })
            }
            out.sort(function(a, b) { return b.ts - a.ts })
        } catch (e) {
            return []
        }
        return out
    }

    function _setLive(list) {
        var known = {}
        var fresh = []
        for (var i = 0; i < list.length; i++) {
            known[list[i].key] = true
            if (root._liveLoaded && !root._knownLive[list[i].key]) fresh.push(list[i])
        }
        root._knownLive = known
        root.live = list
        root._liveLoaded = true
        for (var j = 0; j < fresh.length; j++) root.incoming(fresh[j])
    }

    function _act(args) {
        var p = actComponent.createObject(root, { command: ["omarchy-shell", "-q", "notifications"].concat(args) })
        p.running = true
    }

    Component {
        id: actComponent
        Process {
            id: act
            onExited: {
                root.refreshDnd()
                root.reload()
                act.destroy()
            }
        }
    }

    FileView {
        id: liveFile
        path: root.stateDir + "/live.json"
        printErrors: false
        watchChanges: true
        onFileChanged: liveFile.reload()
        onLoaded: root._setLive(root._parse(liveFile.text(), true))
        onLoadFailed: root._setLive([])
    }

    FileView {
        id: historyFile
        path: root.stateDir + "/history.json"
        printErrors: false
        watchChanges: true
        onFileChanged: historyFile.reload()
        onLoaded: { root.history = root._parse(historyFile.text(), false); root._historyLoaded = true }
        onLoadFailed: { root.history = []; root._historyLoaded = true }
    }

    FileView {
        id: quietFile
        path: root.stateDir + "/quiet.json"
        printErrors: false
        watchChanges: true
        onFileChanged: quietFile.reload()
        onLoaded: {
            try {
                var q = JSON.parse(quietFile.text())
                if (q && typeof q.dnd === "boolean") root.dndEnabled = q.dnd
            } catch (e) {
            }
        }
    }

    // The shell's own answer wins over the file. No -q here: -q prints nothing.
    Process {
        id: dndProc
        running: true
        command: ["omarchy-shell", "notifications", "isDnd"]
        stdout: StdioCollector {
            onStreamFinished: {
                var v = text.trim()
                if (v === "on" || v === "true") root.dndEnabled = true
                else if (v === "off" || v === "false") root.dndEnabled = false
            }
        }
    }

    // Safety net for a lost file watch (a file replaced rather than rewritten).
    Timer {
        interval: 20000
        running: true
        repeat: true
        onTriggered: root.reload()
    }
}
