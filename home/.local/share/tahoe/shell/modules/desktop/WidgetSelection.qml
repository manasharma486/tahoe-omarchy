// SPDX-License-Identifier: GPL-3.0-or-later
// Selection and a drag are temporary. Only WidgetState commits a drop.
import QtQuick
import qs.services

QtObject {
    id: edit
    property var selected: []
    property string hoverGroup: ""
    property string anchor: ""
    property var original: null
    property var ids: []
    property var preview: []
    property real dx: 0
    property real dy: 0
    readonly property bool active: anchor !== ""
    readonly property var first: selected.length ? WidgetState.entryOf("desktop", selected[0]) : null
    readonly property bool wholeGroup: !!first && !!first.group && WidgetState.members([first.id]).length === selected.length

    function clear() {
        selected = []
        cancel()
    }

    function cancel() {
        anchor = ""
        ids = []
        preview = []
        original = null
        dx = 0
        dy = 0
    }

    function toggle(id) {
        if (WidgetState.locked(id)) return
        const cluster = WidgetState.members([id])
        selected = selected.includes(id) ? selected.filter(k => !cluster.includes(k))
                                         : selected.concat(cluster)
        DesktopFiles.clearSelection()
    }

    function begin(widget) {
        if (WidgetState.locked(widget.id)) return
        if (!selected.includes(widget.id)) selected = []
        const moving = WidgetState.members(selected.length ? selected : [widget.id])
        if (moving.some(k => WidgetState.locked(k))) return
        if (moving.some(k => !WidgetState.desktopView.some(w => w.id === k))) {
            // On a small screen the rest of this group may only be visible
            // after a resize. Never let a drag silently detach those members.
            WidgetState.noSpace()
            return
        }
        ids = moving
        original = widget
        anchor = widget.id
        update(0, 0)
    }

    function update(x, y) {
        if (!active) return
        dx = Math.round(x)
        dy = Math.round(y)
        preview = WidgetState.previewMove(anchor, original.x + dx, original.y + dy, ids) || []
    }

    function finish(id) {
        if (anchor !== id) return
        const target = preview
        cancel()
        if (target.length) WidgetState.commitMove(target)
    }

    function group() {
        if (wholeGroup) WidgetState.ungroup(first.id)
        else WidgetState.groupWidgets(selected)
        clear()
    }

    function entries(widget) {
        const locked = WidgetState.locked(widget.id)
        const group = !!widget.group
        const active = selected.includes(widget.id)
        const out = []
        if (!WidgetState.layoutLocked) {
            if (!locked) {
                out.push({ label: active ? (group ? "Deselect Group" : "Deselect Widget") :
                          (group ? "Select Group" : "Select Widget"), action: "select" })
                if (active && selected.length > 1 && !wholeGroup)
                    out.push({ label: "Group Selected (" + selected.length + ")", action: "group-selected" })
                if (group) out.push({ label: "Ungroup Widgets", action: "ungroup" })
            }
            out.push({ label: (locked ? "Unlock " : "Lock ") + (group ? "Group" : "Widget"), action: "lock" })
        }
        out.push({ label: WidgetState.layoutLocked ? "Unlock All Widgets" : "Lock All Widgets", action: "toggle-layout" })
        if (widget.type === "weather") out.push({ label: "Edit Location…", action: "weather-location" })
        out.push({separator: true})
        return out.concat(WidgetState.menuEntries("desktop", widget))
    }

    function action(id, name) {
        if (name === "select") { toggle(id); return }
        if (name === "toggle-layout") ShellConfig.setWidgetLock(!WidgetState.layoutLocked)
        else if (name === "weather-location") WeatherState.openSettings()
        else if (name === "lock") WidgetState.setLocked(id, !WidgetState.locked(id))
        else if (name === "group-selected") WidgetState.groupWidgets(selected)
        else if (name === "ungroup") WidgetState.ungroup(id)
        else WidgetState.applyAction("desktop", id, name)
        clear()
    }
}
