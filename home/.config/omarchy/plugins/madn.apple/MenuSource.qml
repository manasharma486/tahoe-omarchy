import QtQuick
import Quickshell
import Quickshell.Io
// UPDATE-SAFETY: the one hard import of an Omarchy internal in this plugin.
// If this file moves, this component fails to load; BarWidget.qml loads it
// through a Loader and falls back to its fixed rows. Fix the path here.
import "file:///usr/share/omarchy/shell/plugins/menu/MenuModel.js" as Model

// Omarchy's menu tree, read with Omarchy's own model. Everything that touches
// MenuModel.js or the packaged omarchy-menu.jsonc is kept in this file, so the
// Apple menu itself survives either of them moving or changing shape.
Item {
  id: source
  visible: false

  readonly property string omarchyPath: Quickshell.env("OMARCHY_PATH") || "/usr/share/omarchy"
  property string defaultsPath: omarchyPath + "/default/omarchy/omarchy-menu.jsonc"
  property var defaults: []
  property var overrides: []
  property var guards: ({w:{}, c:{}, d:{}})
  property bool warned: false

  // The functions this plugin calls. One missing means the model changed
  // shape, and the menu shows its fixed rows rather than half a tree.
  readonly property var needed: ["mergeMenuSources", "keepMenuRows", "guardScript", "altVariantIds",
    "matchesQuery", "isVisible", "altVariant", "displayRow", "parentPathFor", "searchScore", "pathFor"]
  readonly property bool usable: {
    for (var i = 0; i < needed.length; ++i) {
      if (typeof Model[needed[i]] !== "function") {
        console.warn("madn.apple: MenuModel.js no longer has " + needed[i] + "(); showing the fixed menu only")
        return false
      }
    }
    return true
  }
  readonly property var tree: {
    var empty = {items: {}, itemOrder: []}
    if (!usable) return empty
    try {
      var merged = Model.mergeMenuSources(defaults, overrides)
      return merged && merged.items && Array.isArray(merged.itemOrder) ? merged : empty
    } catch (e) { complain(e); return empty }
  }
  onTreeChanged: Qt.callLater(refresh)

  function complain(error) {
    if (warned) return
    warned = true
    console.warn("madn.apple: Omarchy menu model failed, showing the fixed menu only: " + error)
  }
  function keep(previous, text, required) {
    if (!usable) return []
    try { return Model.keepMenuRows(previous, text, required) || [] }
    catch (e) { complain(e); return [] }
  }

  FileView {
    path: source.defaultsPath
    watchChanges: true
    onFileChanged: reload()
    onLoaded: source.defaults = source.keep(source.defaults, text(), true)
    onLoadFailed: console.warn("madn.apple: cannot read " + source.defaultsPath + "; showing the fixed menu only")
  }
  FileView {
    path: Qt.resolvedUrl("../../extensions/omarchy-menu.jsonc")
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: source.overrides = source.keep(source.overrides, text(), false)
    onLoadFailed: source.overrides = []
  }

  // Keep the same visibility, installed-state and checkmark tests as Omarchy.
  function refresh() {
    if (!usable || !defaults.length || guard.running) return
    var script = ""
    try { script = Model.guardScript(tree.items) } catch (e) { complain(e) }
    if (!script) return
    guard.command = ["bash", "-lc", script]
    guard.running = true
  }
  Process {
    id: guard
    stdout: StdioCollector {
      onStreamFinished: {
        var result = {w:{}, c:{}, d:{}}
        var lines = text.split("\n")
        for (var i = 0; i < lines.length; ++i) {
          var hit = lines[i].match(/^(.+):([wcd]):([01])$/)
          if (hit) result[hit[2]][hit[1]] = hit[3] === "1"
        }
        if (Object.keys(result.w).length) source.guards = result
      }
    }
  }

  // The rows under parentId, or every match for query, as display rows.
  function rows(parentId, query, altHeld) {
    var out = []
    if (!usable) return out
    try {
      var all = tree.items, ids = tree.itemOrder
      var hidden = Model.altVariantIds(all, ids)
      for (var i = 0; i < ids.length; ++i) {
        var e = all[ids[i]]
        if (!e || e.id === "root" || (!query && (e.parent !== parentId || hidden[e.id]))) continue
        if (query && !Model.matchesQuery(e, query, true)) continue
        if (!Model.isVisible(all, ids, guards.w, e)) continue
        if (!query && altHeld) e = Model.altVariant(all, guards.w, guards.d, e) || e
        var row = Model.displayRow(all, ids, guards.c, guards.d, e,
            query ? Model.parentPathFor(all, e.id) : "", query ? Model.searchScore(all, e, query) : i)
        if (row && typeof row.label === "string") out.push(row)
      }
      if (query) out.sort(function(a,b) { return a.score - b.score })
    } catch (e2) { complain(e2); return [] }
    return out
  }
  function pathFor(id) {
    if (!usable) return ""
    try { return String(Model.pathFor(tree.items, id) || "") } catch (e) { complain(e); return "" }
  }
}
