import QtQuick
import Quickshell
import Quickshell.Io
// UPDATE-SAFETY: the one hard import of an Omarchy internal in the palette.
// If this file moves, this component fails to load; CommandMenu.qml creates
// it at run time and falls back to a short built-in list. Fix the path here.
import "file:///usr/share/omarchy/shell/plugins/menu/MenuModel.js" as Model

// The installed Omarchy model parses both sources, evaluates settings and
// ranks matches. Extra Tahoe routes are local to this palette.
Scope {
    id: root
    signal dismissRequested()
    // False once the model or its menu file is found missing or reshaped;
    // CommandMenu.qml then shows its built-in list instead of this one.
    readonly property bool usable: shapeOk && !broken
    property bool broken: false
    property string defaultsPath: (Quickshell.env("OMARCHY_PATH") || "/usr/share/omarchy") + "/default/omarchy/omarchy-menu.jsonc"
    readonly property var needed: ["normalizeItem", "mergeMenuSources", "keepMenuRows", "guardScript", "altVariantIds",
        "matchesQuery", "isVisible", "altVariant", "displayRow", "parentPathFor", "searchScore"]
    readonly property bool shapeOk: {
        for (var i = 0; i < needed.length; ++i) {
            if (typeof Model[needed[i]] !== "function") {
                console.warn("tahoe menu: MenuModel.js no longer has " + needed[i] + "(); using the built-in list")
                return false
            }
        }
        return true
    }
    function fail(what, error) {
        if (!broken) console.warn("tahoe menu: " + what + " failed, using the built-in list: " + error)
        // Not from inside the binding that noticed it.
        Qt.callLater(function() { root.broken = true })
    }
    // The helper beside this file. Its install path is the only thing that is
    // ever quoted into a command string.
    readonly property string helper: Quickshell.shellDir + "/search/spotlight-sources"
    function quoted(s) { return "'" + String(s).replace(/'/g, "'\\''") + "'" }
    property string query: ""
    property bool altHeld: false
    property var defaults: []
    property var overrides: []
    property var trail: []
    property var guards: ({ w:{}, c:{}, d:{} })
    property var values: ({})
    readonly property bool loading: !defaults.length
    readonly property int depth: trail.length
    readonly property string branch: depth ? trail[depth - 1].target : "root"
    readonly property string breadcrumb: ["Omarchy"].concat(trail.map(function(part) { return part.label })).join("  /  ")
    readonly property var rows: buildRows(branch, query.trim())
    readonly property var tree: {
        var empty = { items: {}, itemOrder: [] }
        if (!shapeOk) return empty
        try { return buildTree() } catch (e) { fail("building the menu tree", e); return empty }
    }
    function buildTree() {
        var stock = defaults.slice()
        var additions = [
            Model.normalizeItem("tahoe-workspaces", { icon:"󱂬", label:"Workspaces", aliases:["workspace", "layouts"] }),
            Model.normalizeItem("tahoe-plugins", { icon:"󰐱", label:"Plugins", target:"setup.plugin" }),
            Model.normalizeItem("setup.plugin.manager", { icon:"󰐱", label:"Manage Plugins", aliases:["plugin manager"], action:"omarchy-shell shell summon io.github.6-nine.plugin-manager '{}'" }),
            Model.normalizeItem("tahoe-workspaces.dwindle", { icon:"󱓻", label:"Tiling", aliases:["tile workspace"], action:"omarchy-hyprland-workspace-layout-toggle dwindle" }),
            Model.normalizeItem("tahoe-workspaces.scrolling", { icon:"󰝥", label:"Scrolling", aliases:["sliding workspace"], action:"omarchy-hyprland-workspace-layout-toggle scrolling" }),
            Model.normalizeItem("tahoe-workspaces.floating", { icon:"󰔶", label:"Floating", aliases:["floating workspace"], action:"omarchy-hyprland-workspace-layout-toggle floating" }),
            Model.normalizeItem("tahoe-workspaces.default", { icon:"󰒓", label:"Default Layout", target:"appearance.workspace-layout" }),
            Model.normalizeItem("tahoe-workspaces.overview", { icon:"󰖲", label:"Show All Windows", aliases:["mission control", "overview", "expose"], action:quoted(helper) + " overview toggle" }),
            Model.normalizeItem("tahoe-workspaces.groups", { icon:"󰖲", label:"Window Groups", aliases:["window groups", "app windows"], action:quoted(helper) + " overview groups" }),
            // The ordinary windows search, kept beside the overview on purpose.
            Model.normalizeItem("tahoe-workspaces.search", { icon:"󰖲", label:"Search Windows", aliases:["find window", "filter windows"], action:"desktop-search windows" }),
            Model.normalizeItem("tahoe-quicklook", { icon:"󰈈", label:"Quick Look", aliases:["preview", "peek"], action:"tahoe-quicklook" }),
            Model.normalizeItem("tahoe-weather", { icon:"󰖕", label:"Weather Location…", aliases:["weather", "city", "forecast"], action:"tahoe-shell settings WeatherPage" })
        ]
        var before = stock.findIndex(function(e) { return e.id === "learn" })
        stock.splice(before < 0 ? stock.length : before, 0, ...additions)
        return Model.mergeMenuSources(stock, overrides, "Omarchy")
    }

    FileView {
        path: root.defaultsPath
        watchChanges: true
        onFileChanged: reload()
        onLoaded: root.defaults = root.keep(root.defaults, text(), true)
        onLoadFailed: root.fail("reading " + root.defaultsPath, "file not readable")
    }
    FileView {
        path: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/omarchy/extensions/omarchy-menu.jsonc"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.overrides = root.keep(root.overrides, text(), false)
        onLoadFailed: root.overrides = []
    }
    function keep(previous, text, required) {
        if (!shapeOk) return []
        try { return Model.keepMenuRows(previous, text, required) || [] }
        catch (e) { fail("parsing omarchy-menu.jsonc", e); return [] }
    }
    onTreeChanged: Qt.callLater(refresh)
    function refresh() {
        if (loading || !usable) return
        if (!statusRead.running) statusRead.running = true
        if (guard.running) { guard.pending = true; return }
        guard.pending = false
        var script = ""
        try { script = Model.guardScript(tree.items) } catch (e) { fail("building the guard script", e) }
        if (!script) return
        guard.collected = ""
        guard.command = ["bash", "-lc", script]
        guard.running = true
    }
    Process {
        id: guard
        property bool pending: false
        property string collected: ""
        stdout: SplitParser { onRead: function(line) { guard.collected += line + "\n" } }
        onExited: function(code, status) {
            // Keep the last complete state if a guard group is interrupted.
            if (code === 0 && status === 0) {
                var next = {w:{}, c:{}, d:{}}
                collected.split("\n").forEach(function(line) {
                    var hit = line.match(/^(.+):([wcd]):([01])$/)
                    if (hit) next[hit[2]][hit[1]] = hit[3] === "1"
                })
                root.guards = next
            }
            if (pending) Qt.callLater(root.refresh)
        }
    }
    Process {
        id: statusRead
        command: ["bash", "-c", "printf '%s\\n' \"$(omarchy-theme-current)\" \"$(omarchy-font-current)\" \"$(omarchy-icons-current)\" \"$(omarchy-hyprland-workspace-layout-current)\" \"$(omarchy-hyprland-workspace-layout-default)\""]
        stdout: StdioCollector {
            onStreamFinished: {
                var v = text.split("\n")
                var names = {dwindle:"Tiling", floating:"Floating", scrolling:"Scrolling"}
                root.values = {
                    "appearance":v[0], "appearance.theme":v[0], "appearance.font":v[1], "appearance.icons":v[2],
                    "tahoe-workspaces":names[v[3]], "appearance.workspace-layout":names[v[4]],
                    "tahoe-workspaces.default":names[v[4]], "tahoe-workspaces.overview":"⌘↑",
                    "apps":"⇧⌘Space", currentLayout:v[3]
                }
            }
        }
    }

    function buildRows(parentId, needle) {
        if (loading || !usable) return []
        try { return stockRows(parentId, needle) } catch (e) { fail("building the rows", e); return [] }
    }
    function stockRows(parentId, needle) {
        var all = tree.items, ids = tree.itemOrder, out = []
        var hidden = Model.altVariantIds(all, ids)
        for (var i = 0; i < ids.length; ++i) {
            var e = all[ids[i]]
            if (!e || e.id === "root") continue
            if (needle) {
                if (!Model.matchesQuery(e, needle, true)) continue
                if (e.id === "tahoe-plugins") continue
            } else if (e.parent !== parentId || hidden[e.id]) continue
            if (!Model.isVisible(all, ids, guards.w, e)) continue
            if (altHeld && !needle) e = Model.altVariant(all, guards.w, guards.d, e) || e
            var row = Model.displayRow(all, ids, guards.c, guards.d, e,
                    needle ? Model.parentPathFor(all, e.id) : "",
                    needle ? Model.searchScore(all, e, needle) : i)
            row.expandable = !row.provider && (row.kind === "menu" || row.kind === "link")
            row.value = values[e.id] || ""
            if (needle && e.parent === "appearance.workspace-layout") row.detail = "Default Workspace Layout"
            if (needle && e.parent === "tahoe-workspaces" && e.action && e.action.startsWith("omarchy-hyprland-workspace-layout-toggle ")) row.detail = "Current Workspace"
            if (e.id === "apps" && e.label === "Apps") row.label = "Applications"
            if (e.id === "tahoe-workspaces." + values.currentLayout) row.value = "✓"
            out.push(row)
        }
        if (needle) out.sort(function(a,b) { return a.score - b.score })
        return out
    }

    function reset() {
        altHeld = false
        trail = []
        query = ""
        refresh()
    }
    function back() {
        if (query) query = ""
        else if (depth) {
            var prior = trail[depth - 1]
            trail = trail.slice(0, -1)
            query = prior.query
        } else dismissRequested()
    }
    function activate(index) {
        var row = rows[index]
        if (!row || row.disabled) return
        if (row.expandable) {
            trail = trail.concat([{target:row.target, label:row.label, query:query}])
            query = ""
            return
        }
        // Only menu definitions provide command strings. Search input never
        // becomes a shell argument; the one quoted value in them is this
        // palette's own install path. Dynamic lists use Omarchy's own picker.
        var args
        if (row.provider === "apps") args = ["desktop-search"]
        else if (row.provider) args = ["omarchy-menu", "summon", row.target]
        else if (row.action) args = ["bash", "-lc", row.action]
        else return
        dismissRequested()
        Quickshell.execDetached(["env", "-u", "MALLOC_CONF"].concat(args))
    }
}
