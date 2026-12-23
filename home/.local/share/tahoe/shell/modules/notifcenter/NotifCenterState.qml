pragma Singleton
pragma ComponentBehavior: Bound

// SPDX-License-Identifier: GPL-3.0-or-later
// Part of tahoe-shell's notification centre, written 2026-12-23. It replaces the
// dismiss/clear half of lickintosh src/ui/topbar/statusarea/notifcenter/NotifService.qml
// (GPL-3.0-or-later), which could dismiss because it was the notification daemon.
//
// Here the daemon is the Omarchy shell and its history cannot be edited from
// outside (its IPC has no "clear history"), so "cleared" is local: this file
// remembers a "cleared before" timestamp and the keys dismissed one by one in
// <coreDir>/notifcenter.json and filters NotifService.notifications with them.
// Omarchy's own state files are never written.
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.services

Singleton {
    id: root

    reloadableId: "notifCenterState"

    readonly property string filePath: ShellConfig.coreDir + "/notifcenter.json"

    // Seconds since the epoch; anything at or before it is hidden.
    property alias clearedBefore: adapter.clearedBefore
    property alias dismissed: adapter.dismissed

    // True once the file has been read, or created on a first run. Nothing is
    // written before that, nor while the file cannot be read or is not a JSON
    // object: writing then would replace what is stored with the defaults.
    // Hiding and restoring still work while not ready, but only in memory, for
    // this session; a later successful read replaces them with the file's content.
    property bool ready: false

    // NotifService gives ts 0 to an entry without a usable time.
    function _timed(n) {
        return typeof n.ts === "number" && isFinite(n.ts) && n.ts > 0
    }

    readonly property var visibleList: {
        var all = NotifService.notifications
        var out = []
        if (!all || all.length === undefined) return out
        var cut = Number(root.clearedBefore) || 0
        var gone = {}
        var d = root.dismissed || []
        for (var i = 0; i < d.length; i++) gone[d[i]] = true
        for (var j = 0; j < all.length; j++) {
            var n = all[j]
            if (!n || gone[n.key]) continue
            // An entry without a time cannot be compared with the mark;
            // clearAll() hides those by key instead.
            if (cut > 0 && root._timed(n) && n.ts <= cut) continue
            out.push(n)
        }
        return out
    }

    readonly property int count: root.visibleList.length
    readonly property var systemGroups: NotifService.groupByApp(root.visibleList.filter(function(n) { return NotifService.isSystemNotif(n) }))
    readonly property var appGroups: NotifService.groupByApp(root.visibleList.filter(function(n) { return !NotifService.isSystemNotif(n) }))

    // A window was focused for a notification; the panel closes on it.
    signal activated()

    readonly property int hiddenCount: {
        var all = NotifService.notifications
        var total = all && all.length !== undefined ? all.length : 0
        return Math.max(0, total - root.count)
    }

    function restoreHidden() {
        root.clearedBefore = 0
        root.dismissed = []
    }

    function clearAll() {
        // The mark covers every entry with a time; the others go by key.
        var untimed = []
        var all = NotifService.notifications
        if (all && all.length !== undefined) {
            for (var i = 0; i < all.length; i++) {
                var n = all[i]
                if (n && n.key && !root._timed(n) && untimed.indexOf(n.key) === -1) untimed.push(n.key)
            }
        }
        root.clearedBefore = Date.now() / 1000
        root.dismissed = untimed
        // Also takes the toasts off the screen. They move to Omarchy's history
        // with their original time, so they stay hidden here.
        NotifService.dismissAll()
    }

    function dismiss(entry) {
        if (!entry || !entry.key) return
        root.dismissGroup([entry])
    }

    function dismissGroup(items) {
        if (!items || !items.length) return
        var list = (root.dismissed || []).slice()
        for (var i = 0; i < items.length; i++) {
            var n = items[i]
            if (!n || !n.key) continue
            if (list.indexOf(n.key) === -1) list.push(n.key)
            if (n.live) NotifService.dismiss(n)
        }
        root.dismissed = root._pruned(list)
    }

    // Keys Omarchy no longer holds need no remembering. Only prune against a
    // list that really loaded, or a failed read would bring everything back.
    // An empty history counts as not loaded: it may be a half-written read.
    function _pruned(list) {
        var all = NotifService.notifications
        var history = NotifService.history
        if (NotifService.loaded && history && history.length > 0 && all && all.length > 0) {
            var have = {}
            for (var i = 0; i < all.length; i++) if (all[i]) have[all[i].key] = true
            list = list.filter(function(k) { return have[k] === true })
        }
        return list.length > 400 ? list.slice(list.length - 400) : list
    }

    // "now", "5m", "3h", "Tue", "12 Dec".
    function ago(ms, nowMs) {
        if (!ms || !isFinite(ms) || ms <= 0) return ""
        var s = Math.max(0, (nowMs - ms) / 1000)
        if (s < 60) return I18n.tr("now")
        if (s < 3600) return Math.floor(s / 60) + "m"
        if (s < 86400) return Math.floor(s / 3600) + "h"
        var d = new Date(ms)
        if (s < 6 * 86400) return Qt.locale().toString(d, "ddd")
        return Qt.locale().toString(d, "d MMM")
    }

    // ---- Focus the sender's window, if one can be matched ---------------------
    property var _pending: null

    function activate(entry) {
        if (!entry || clientsProc.running) return
        root._pending = entry
        clientsProc.running = true
    }

    function _terms(entry) {
        var out = []
        function add(v) {
            v = String(v || "").trim().toLowerCase()
            if (v.length < 2 || v.indexOf("/") !== -1) return
            if (out.indexOf(v) === -1) out.push(v)
        }
        add(entry.appIcon)
        add(entry.app)
        var de = null
        try {
            de = DesktopEntries.heuristicLookup(entry.appIcon || entry.app || "")
        } catch (e) {
            de = null
        }
        if (de) { add(de.id); add(de.startupClass); add(de.name) }
        return out
    }

    function _tail(s) {
        var i = s.lastIndexOf(".")
        return i >= 0 ? s.slice(i + 1) : s
    }

    function _match(entry, clients) {
        var terms = root._terms(entry)
        if (!terms.length) return ""
        var best = null
        var bestScore = 0
        for (var i = 0; i < clients.length; i++) {
            var c = clients[i]
            if (!c || typeof c !== "object" || !c.address) continue
            var names = [String(c["class"] || "").toLowerCase(), String(c.initialClass || "").toLowerCase()]
            var score = 0
            for (var a = 0; a < names.length; a++) {
                var cls = names[a]
                if (cls === "") continue
                for (var b = 0; b < terms.length; b++) {
                    var t = terms[b]
                    if (cls === t) score = Math.max(score, 3)
                    else if (root._tail(cls) === t || root._tail(t) === cls) score = Math.max(score, 2)
                    else if (t.length >= 4 && cls.indexOf(t) !== -1) score = Math.max(score, 1)
                }
            }
            if (score === 0) continue
            var recent = typeof c.focusHistoryID === "number" ? c.focusHistoryID : 9999
            if (!best || score > bestScore || (score === bestScore && recent < best.recent)) {
                best = { address: String(c.address), recent: recent }
                bestScore = score
            }
        }
        return best ? best.address : ""
    }

    property string _focusAddr: ""

    Timer {
        id: focusTimer
        interval: 120
        onTriggered: {
            if (root._focusAddr === "") return
            Hyprland.dispatch('hl.dsp.focus({ window = "address:' + root._focusAddr + '" })')
            root._focusAddr = ""
        }
    }

    Process {
        id: clientsProc
        command: ["hyprctl", "clients", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                var entry = root._pending
                root._pending = null
                if (!entry) return
                var addr = ""
                try {
                    var clients = JSON.parse(text)
                    if (Array.isArray(clients)) addr = root._match(entry, clients)
                } catch (e) {
                    addr = ""
                }
                if (!/^0x[0-9a-fA-F]+$/.test(addr)) return
                // The panel holds the keyboard while open; were the window
                // focused first, Hyprland would hand focus back to the old
                // window when the panel lets go. So: close, then focus.
                root._focusAddr = addr
                root.activated()
                focusTimer.restart()
            }
        }
    }

    // ---- Stored state (same guards as ShellConfig) ----------------------------
    // The watch starts after the first read attempt: registered before the file
    // exists, it would miss every later change.
    property bool _watch: false

    // An empty file holds nothing to lose; anything else must be a JSON object
    // whose known fields have the stored types.
    function _usable(text) {
        var s = String(text === undefined || text === null ? "" : text).trim()
        if (s === "") return true
        try {
            var v = JSON.parse(s)
            if (v === null || typeof v !== "object" || Array.isArray(v)) return false
            if (v.clearedBefore !== undefined && !(typeof v.clearedBefore === "number" && isFinite(v.clearedBefore))) return false
            return v.dismissed === undefined || Array.isArray(v.dismissed)
        } catch (e) {
            return false
        }
    }

    // What is on disk right now: "ok", "missing" or "bad" ("" if the read gave
    // no answer, which also blocks the write).
    property string _disk: ""

    // Called before every write. The watch is debounced, so the file may have
    // been replaced by something unusable since the last read; that must not
    // be overwritten. A missing file is fine: there is nothing in it to lose.
    function _save() {
        root._disk = ""
        diskFile.reload()
        diskFile.waitForJob()
        if (root._disk === "ok" || root._disk === "missing") {
            stateFile.writeAdapter()
            return true
        }
        // Writing stops until the watch reads a usable file again.
        root._unreadable("not usable any more")
        return false
    }

    // The same file without the adapter, read synchronously by _save().
    FileView {
        id: diskFile
        path: root.filePath
        printErrors: false
        onLoaded: root._disk = root._usable(diskFile.text()) ? "ok" : "bad"
        onLoadFailed: function(error) {
            root._disk = error === FileViewError.FileNotFound ? "missing" : "bad"
        }
    }

    function _unreadable(why) {
        root.ready = false
        root._watch = true
        console.warn("NotifCenterState: cannot read " + root.filePath + " (" + why + "); leaving the file alone, changes stay in memory")
    }

    // Debounced: a file that is truncated and then written would otherwise be
    // read half-written.
    Timer {
        id: reloadTimer
        interval: 150
        onTriggered: stateFile.reload()
    }

    FileView {
        id: stateFile
        path: root.filePath
        printErrors: false
        atomicWrites: true
        watchChanges: root._watch
        onFileChanged: reloadTimer.restart()
        // Never write before the file was read (see `ready`). Only changes made
        // from QML are expected here, not a read (as the other state files
        // assume), so a reload does not start a write loop.
        onAdapterUpdated: if (root.ready) root._save()
        onSaveFailed: function(error) {
            // The change stays in memory; the next one tries to save again.
            console.warn("NotifCenterState: unable to save " + root.filePath + " (" + FileViewError.toString(error) + ")")
        }
        onLoaded: {
            // A file that is read but is not JSON leaves the adapter as it was
            // and must not be overwritten either. Also true for a reload: no
            // writing until the file reads well again.
            if (root._usable(stateFile.text())) {
                root.ready = true
                root._watch = true
            } else root._unreadable("not a JSON object")
        }
        onLoadFailed: function(error) {
            if (error === FileViewError.FileNotFound) {
                // First run, or the file was removed: write what is in memory.
                // Deferred, so the failed read is finished before the write starts.
                Qt.callLater(function() {
                    if (!root._save()) return
                    stateFile.waitForJob()
                    root.ready = true
                    root._watch = true
                })
            } else root._unreadable(FileViewError.toString(error))
        }

        JsonAdapter {
            id: adapter
            property real clearedBefore: 0
            property list<var> dismissed: []
        }
    }
}
