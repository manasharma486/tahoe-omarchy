// SPDX-License-Identifier: GPL-3.0-or-later
// Data model of the window overview: shapes raw compositor data (plain objects
// gathered by QML) into the plain records the UI shows: windows, monitors,
// workspaces and app groups. Pure and stateless; it never talks to the
// compositor. Titles, app ids and names are untrusted text: they are only
// cleaned with text() and compared, and never used as bare object keys.
.pragma library

var MINIMIZED = "special:minimized";
var UNKNOWN_RANK = 1000000;     // focus rank of a window whose focus history is unknown
var DEFAULT_ASPECT = 1.6;

// True for a non-null object (arrays included).
function _isObject(value) {
    return value !== null && typeof value === "object";
}

// A property of an object; undefined when `owner` is not an object or the
// read fails.
function _get(owner, key) {
    if (owner === null || typeof owner !== "object") {
        return undefined;
    }
    try {
        return owner[key];
    } catch (e) {
        return undefined;
    }
}

// True for a finite number.
function _isNumber(value) {
    return typeof value === "number" && isFinite(value);
}

// True for a finite number without a fraction.
function _isInteger(value) {
    return typeof value === "number" && isFinite(value) && Math.floor(value) === value;
}

// True for a finite number above zero.
function _isPositive(value) {
    return typeof value === "number" && isFinite(value) && value > 0;
}

// A string as it is, anything else as "".
function _string(value) {
    return typeof value === "string" ? value : "";
}

// A name given by the caller (a monitor), cleaned like the names in the
// records; "" when it is not a string.
function _cleanName(value) {
    return typeof value === "string" ? text(value) : "";
}

// Ordering of two numbers or of two strings: -1, 0 or 1.
function _compare(a, b) {
    if (a < b) {
        return -1;
    }
    if (a > b) {
        return 1;
    }
    return 0;
}

// A fraction rounded to 4 decimals.
function _round4(value) {
    return Math.round(value * 10000) / 10000;
}

// The two entries of a list of exactly two finite numbers, else null.
function _pair(value) {
    var a;
    var b;
    if (!_isObject(value) || _get(value, "length") !== 2) {
        return null;
    }
    a = _get(value, 0);
    b = _get(value, 1);
    if (!_isNumber(a) || !_isNumber(b)) {
        return null;
    }
    return [a, b];
}

// Display-safe plain text from an untrusted value: one line without control
// or invisible formatting characters, at most `max` UTF-16 code units (200
// when `max` is not a positive finite number). null and undefined give "".
function text(value, max) {
    var limit = 200;
    var s;
    var last;
    if (value === null || value === undefined) {
        return "";
    }
    if (typeof value === "string") {
        s = value;
    } else {
        try {
            s = String(value);
        } catch (e) {
            return "";
        }
    }
    if (typeof max === "number" && isFinite(max) && max > 0) {
        limit = Math.floor(max);
    }
    s = s.replace(/[\t\r\n]/g, " ");
    s = s.replace(/[\u0000-\u001f\u007f-\u009f\u200b-\u200f\u202a-\u202e\u2066-\u2069\ufeff]/g, "");
    s = s.trim();
    if (s.length > limit) {
        s = s.slice(0, limit);
    }
    // Never end on half a surrogate pair.
    if (s.length > 0) {
        last = s.charCodeAt(s.length - 1);
        if (last >= 0xD800 && last <= 0xDBFF) {
            s = s.slice(0, s.length - 1);
        }
    }
    return s.trim();
}

// `value` when it is a finite number, else `fallback`. Strings are not
// converted.
function number(value, fallback) {
    return (typeof value === "number" && isFinite(value)) ? value : fallback;
}

// width / height kept within 0.5 .. 2.6; without a usable size `fallback`
// when that is a finite number above zero, else DEFAULT_ASPECT.
function aspectOf(width, height, fallback) {
    var ratio;
    if (_isPositive(width) && _isPositive(height)) {
        ratio = width / height;
        if (ratio < 0.5) {
            return 0.5;
        }
        if (ratio > 2.6) {
            return 2.6;
        }
        return ratio;
    }
    if (_isPositive(fallback)) {
        return fallback;
    }
    return DEFAULT_ASPECT;
}

// The record of one window, or null when it is not to be listed. `raw` is
// { title, appId, workspace, workspaceName, monitor, urgent, ipc } as gathered
// by QML, `address` the validated canonical address, `options`
// { minimizedName }. name, icon, workspaceLabel and active are left for the
// caller to fill in.
function windowRecord(raw, address, options) {
    var minimizedName = MINIMIZED;
    var x = 0;
    var y = 0;
    var width = 0;
    var height = 0;
    var custom;
    var ipc;
    var appId;
    var title;
    var ipcWorkspace;
    var id;
    var name;
    var minimized;
    var special;
    var at;
    var size;
    var fullscreen;
    var rank;

    if (!_isObject(raw) || typeof address !== "string" || address === "") {
        return null;
    }
    ipc = _get(raw, "ipc");
    if (!_isObject(ipc)) {
        ipc = {};
    }
    if (_get(ipc, "mapped") === false) {
        return null;
    }

    appId = text(_get(raw, "appId"));
    if (appId === "") {
        appId = text(_get(ipc, "class"));
    }
    if (appId === "") {
        appId = text(_get(ipc, "initialClass"));
    }
    title = text(_get(raw, "title"));
    if (title === "") {
        title = text(_get(ipc, "title"));
    }
    if (appId === "" && title === "") {
        return null;
    }

    ipcWorkspace = _get(ipc, "workspace");
    id = _get(raw, "workspace");
    if (!_isNumber(id)) {
        id = _get(ipcWorkspace, "id");
    }
    if (!_isNumber(id)) {
        id = 0;
    }
    name = _get(raw, "workspaceName");
    if (typeof name !== "string") {
        name = _get(ipcWorkspace, "name");
    }
    name = text(_string(name));

    custom = _get(options, "minimizedName");
    if (typeof custom === "string" && custom !== "") {
        minimizedName = custom;
    }
    minimized = (name === minimizedName);
    special = (name.indexOf("special") === 0 || id < 0);
    if (!minimized && (special || !_isInteger(id) || id < 1)) {
        return null;
    }

    at = _pair(_get(ipc, "at"));
    if (at !== null) {
        x = at[0];
        y = at[1];
    }
    size = _pair(_get(ipc, "size"));
    if (size !== null && size[0] >= 0 && size[1] >= 0) {
        width = size[0];
        height = size[1];
    }
    fullscreen = _get(ipc, "fullscreen");
    rank = _get(ipc, "focusHistoryID");

    return {
        address: address,
        appId: appId,
        title: title,
        name: "",
        icon: "",
        workspace: minimized ? 0 : id,
        workspaceName: name,
        workspaceLabel: "",
        monitor: text(_get(raw, "monitor")),
        minimized: minimized,
        floating: _get(ipc, "floating") === true,
        fullscreen: fullscreen === true || (typeof fullscreen === "number" && fullscreen > 0),
        pinned: _get(ipc, "pinned") === true,
        xwayland: _get(ipc, "xwayland") === true,
        urgent: _get(raw, "urgent") === true,
        active: false,
        x: x,
        y: y,
        width: width,
        height: height,
        aspect: aspectOf(width, height, DEFAULT_ASPECT),
        focusRank: (_isInteger(rank) && rank >= 0) ? rank : UNKNOWN_RANK,
        groupKey: appId !== "" ? appId.toLowerCase() : "win:" + address
    };
}

// The record of one monitor, or null without a name. `raw` is { name, id, x,
// y, width, height, scale, transform, focused, activeWorkspace }; the size
// arrives in physical pixels and leaves in layout pixels, as the monitor is
// rotated.
function monitorRecord(raw) {
    var name;
    var scale;
    var width;
    var height;
    var transform;
    var swap;
    var active;
    if (!_isObject(raw)) {
        return null;
    }
    name = text(_get(raw, "name"));
    if (name === "") {
        return null;
    }
    scale = _get(raw, "scale");
    if (!_isPositive(scale)) {
        scale = 1;
    }
    width = Math.round(number(_get(raw, "width"), 0) / scale);
    height = Math.round(number(_get(raw, "height"), 0) / scale);
    if (!_isPositive(width)) {
        width = 0;
    }
    if (!_isPositive(height)) {
        height = 0;
    }
    transform = _get(raw, "transform");
    if (_isInteger(transform) && Math.abs(transform % 2) === 1) {
        swap = width;
        width = height;
        height = swap;
    }
    active = _get(raw, "activeWorkspace");
    return {
        name: name,
        id: number(_get(raw, "id"), -1),
        x: number(_get(raw, "x"), 0),
        y: number(_get(raw, "y"), 0),
        width: width,
        height: height,
        focused: _get(raw, "focused") === true,
        activeWorkspace: (_isInteger(active) && active >= 1) ? active : 0
    };
}

// Sort order of orderMonitors(): the primary monitor, then x, y and name.
function _byMonitor(a, b) {
    return _compare(a.first, b.first) || _compare(a.x, b.x) || _compare(a.y, b.y)
        || _compare(a.name, b.name) || _compare(a.index, b.index);
}

// The monitor records in display order: the one named `primary` first, then
// the others by x, y and name. Anything that is not an object is dropped.
function orderMonitors(monitors, primary) {
    var first = _cleanName(primary);
    var entries = [];
    var out = [];
    var i;
    var item;
    var name;
    if (!Array.isArray(monitors)) {
        return [];
    }
    for (i = 0; i < monitors.length; i++) {
        item = monitors[i];
        if (_isObject(item)) {
            name = _string(_get(item, "name"));
            entries.push({
                item: item,
                index: i,
                first: (first !== "" && name === first) ? 0 : 1,
                x: number(_get(item, "x"), 0),
                y: number(_get(item, "y"), 0),
                name: name
            });
        }
    }
    entries.sort(_byMonitor);
    for (i = 0; i < entries.length; i++) {
        out.push(entries[i].item);
    }
    return out;
}

// The block of `slots` consecutive ids most of a monitor's workspaces lie in
// (block 0 is 1..slots); -1 when `slots` is not an integer >= 1. Among equally
// frequent blocks the one of `activeId` wins, else the lowest. Without usable
// ids: the block of `activeId`, else 0.
function homeBlock(ids, activeId, slots) {
    var tally = {};
    var blocks = [];
    var activeBlock = -1;
    var best = -1;
    var bestCount = 0;
    var i;
    var id;
    var block;
    var count;
    if (!_isInteger(slots) || slots < 1) {
        return -1;
    }
    if (_isInteger(activeId) && activeId >= 1) {
        activeBlock = Math.floor((activeId - 1) / slots);
    }
    if (Array.isArray(ids)) {
        for (i = 0; i < ids.length; i++) {
            id = ids[i];
            if (_isInteger(id) && id >= 1) {
                block = Math.floor((id - 1) / slots);
                if (!tally.hasOwnProperty("b" + block)) {
                    tally["b" + block] = 0;
                    blocks.push(block);
                }
                tally["b" + block] += 1;
            }
        }
    }
    if (blocks.length === 0) {
        return activeBlock >= 0 ? activeBlock : 0;
    }
    for (i = 0; i < blocks.length; i++) {
        block = blocks[i];
        count = tally["b" + block];
        if (count > bestCount) {
            best = block;
            bestCount = count;
        } else if (count === bestCount) {
            if (block === activeBlock || (best !== activeBlock && block < best)) {
                best = block;
            }
        }
    }
    return best;
}

// What the user calls a workspace: its position 1..slots inside `block` when
// the id lies in that block, else the id itself; "" for an unusable id.
function workspaceLabel(id, block, slots) {
    if (!_isInteger(id) || id < 1) {
        return "";
    }
    if (_isInteger(slots) && slots >= 1 && _isInteger(block) && block >= 0
            && Math.floor((id - 1) / slots) === block) {
        return String((id - 1) % slots + 1);
    }
    return String(id);
}

// The id a new workspace would get: the first id of `block` that is not in
// `taken`, or with plain numbering (`slots` not an integer >= 1) one more than
// the largest id taken. 0 when there is none or it would pass 2147483647.
function nextFreeWorkspace(taken, block, slots) {
    var limit = 2147483647;
    var list = Array.isArray(taken) ? taken : [];
    var seen = {};
    var largest = 0;
    var i;
    var id;
    var candidate;
    for (i = 0; i < list.length; i++) {
        id = list[i];
        if (_isInteger(id) && id >= 1) {
            seen["i" + id] = true;
            if (id > largest) {
                largest = id;
            }
        }
    }
    if (!_isInteger(slots) || slots < 1) {
        return largest + 1 <= limit ? largest + 1 : 0;
    }
    if (!_isInteger(block) || block < 0) {
        return 0;
    }
    for (i = 1; i <= slots; i++) {
        candidate = block * slots + i;
        if (candidate > limit) {
            return 0;
        }
        if (seen["i" + candidate] !== true) {
            return candidate;
        }
    }
    return 0;
}

// The layout of one workspace as fractions (0..1) of its monitor, for a
// schematic thumbnail: at most `limit` rectangles (12 by default), tiled
// windows before floating ones, each clipped to the monitor.
function minimap(windows, monitor, limit) {
    var max = (_isInteger(limit) && limit >= 1) ? limit : 12;
    var mw = _get(monitor, "width");
    var mh = _get(monitor, "height");
    var tiled = [];
    var floating = [];
    var mx;
    var my;
    var i;
    var w;
    var width;
    var height;
    var x0;
    var y0;
    var x1;
    var y1;
    var rect;
    if (!Array.isArray(windows) || !_isPositive(mw) || !_isPositive(mh)) {
        return [];
    }
    mx = number(_get(monitor, "x"), 0);
    my = number(_get(monitor, "y"), 0);
    for (i = 0; i < windows.length; i++) {
        w = windows[i];
        width = _get(w, "width");
        height = _get(w, "height");
        if (_get(w, "minimized") === false && _isPositive(width) && _isPositive(height)) {
            x0 = (number(_get(w, "x"), 0) - mx) / mw;
            y0 = (number(_get(w, "y"), 0) - my) / mh;
            x1 = x0 + width / mw;
            y1 = y0 + height / mh;
            if (x0 < 0) {
                x0 = 0;
            }
            if (y0 < 0) {
                y0 = 0;
            }
            if (x1 > 1) {
                x1 = 1;
            }
            if (y1 > 1) {
                y1 = 1;
            }
            // Written so that a NaN (from sizes beyond any real monitor) fails too.
            if (x1 - x0 >= 0.02 && y1 - y0 >= 0.02) {
                rect = {
                    address: _string(_get(w, "address")),
                    x: _round4(x0),
                    y: _round4(y0),
                    width: _round4(x1 - x0),
                    height: _round4(y1 - y0),
                    floating: _get(w, "floating") === true,
                    active: _get(w, "active") === true
                };
                if (rect.floating) {
                    floating.push(rect);
                } else {
                    tiled.push(rect);
                }
            }
        }
    }
    return tiled.concat(floating).slice(0, max);
}

// The sort keys of one window record, read once and made comparable. `names`
// lists the monitor names in display order.
function _windowKeys(w, index, names) {
    var monitor = _get(w, "monitor");
    var place = typeof monitor === "string" ? names.indexOf(monitor) : -1;
    return {
        item: w,
        index: index,
        hidden: _get(w, "minimized") === true ? 1 : 0,
        monitor: place < 0 ? names.length : place,
        workspace: number(_get(w, "workspace"), 0),
        x: number(_get(w, "x"), 0),
        y: number(_get(w, "y"), 0),
        rank: number(_get(w, "focusRank"), UNKNOWN_RANK),
        address: _string(_get(w, "address"))
    };
}

// Sort order by place: monitor, workspace, x, y, address.
function _byPlace(a, b) {
    return _compare(a.monitor, b.monitor) || _compare(a.workspace, b.workspace)
        || _compare(a.x, b.x) || _compare(a.y, b.y)
        || _compare(a.address, b.address) || _compare(a.index, b.index);
}

// Sort order by focus: shown before minimized, focus rank, address.
function _byFocus(a, b) {
    return _compare(a.hidden, b.hidden) || _compare(a.rank, b.rank)
        || _compare(a.address, b.address) || _compare(a.index, b.index);
}

// The window records in display order: the shown ones by monitor (in the
// order of `monitorNames`, unknown monitors last), workspace, x, y and
// address, then the minimized ones by focus rank and address.
function orderWindows(windows, monitorNames) {
    var names = Array.isArray(monitorNames) ? monitorNames : [];
    var shown = [];
    var hidden = [];
    var out = [];
    var i;
    var keys;
    if (!Array.isArray(windows)) {
        return [];
    }
    for (i = 0; i < windows.length; i++) {
        if (_isObject(windows[i])) {
            keys = _windowKeys(windows[i], i, names);
            if (keys.hidden === 1) {
                hidden.push(keys);
            } else {
                shown.push(keys);
            }
        }
    }
    shown.sort(_byPlace);
    hidden.sort(_byFocus);
    for (i = 0; i < shown.length; i++) {
        out.push(shown[i].item);
    }
    for (i = 0; i < hidden.length; i++) {
        out.push(hidden[i].item);
    }
    return out;
}

// Steps 1 and 2 of workspaceRecords(): the workspaces to list, those the
// compositor reports first, then those only known from a shown window. Every
// entry carries the shown window records on it.
function _workspaceEntries(rawWorkspaces, windows) {
    var raws = Array.isArray(rawWorkspaces) ? rawWorkspaces : [];
    var wins = Array.isArray(windows) ? windows : [];
    var known = {};
    var entries = [];
    var i;
    var item;
    var id;
    var name;
    for (i = 0; i < raws.length; i++) {
        item = raws[i];
        id = _get(item, "id");
        name = _cleanName(_get(item, "name"));
        if (_isInteger(id) && id >= 1 && name.indexOf("special") !== 0
                && !known.hasOwnProperty("i" + id)) {
            known["i" + id] = {
                id: id,
                name: name,
                monitor: text(_get(item, "monitor")),
                active: _get(item, "active") === true,
                focused: _get(item, "focused") === true,
                urgent: _get(item, "urgent") === true,
                hasFullscreen: _get(item, "hasFullscreen") === true,
                windows: [],
                rank: 0
            };
            entries.push(known["i" + id]);
        }
    }
    for (i = 0; i < wins.length; i++) {
        item = wins[i];
        id = _get(item, "workspace");
        if (_get(item, "minimized") === false && _isInteger(id) && id >= 1) {
            if (!known.hasOwnProperty("i" + id)) {
                known["i" + id] = {
                    id: id,
                    name: "",
                    monitor: text(_get(item, "monitor")),
                    active: false,
                    focused: false,
                    urgent: false,
                    hasFullscreen: false,
                    windows: [],
                    rank: 0
                };
                entries.push(known["i" + id]);
            }
            known["i" + id].windows.push(item);
        }
    }
    return entries;
}

// Sort order of the workspace strip: monitor rank, then id (ids are unique).
function _byStrip(a, b) {
    return _compare(a.rank, b.rank) || _compare(a.id, b.id);
}

// A lookup map from "k:" + name to the index of the first monitor record
// with that name.
function _monitorPlaces(monitors) {
    var places = {};
    var i;
    var name;
    for (i = 0; i < monitors.length; i++) {
        name = _get(monitors[i], "name");
        if (typeof name === "string" && name !== "" && !places.hasOwnProperty("k:" + name)) {
            places["k:" + name] = i;
        }
    }
    return places;
}

// The home block of one monitor. `info` holds the ids of its workspaces and
// the id of the active one (0 when none is marked) or is null without
// workspaces; `screen` is its monitor record or null.
function _homeOf(info, screen, slots) {
    var ids = info === null ? [] : info.ids;
    var active = info === null ? 0 : info.active;
    if (active === 0) {
        active = _get(screen, "activeWorkspace");
    }
    return homeBlock(ids, active, slots);
}

// The workspace strip: one record per listed workspace, ordered by monitor
// (as in `monitors`, unknown monitors last) and id, with the placeholder for
// a new workspace after the last one of the primary monitor. `options` is
// { primary, slots, minimapLimit, allowNew }.
function workspaceRecords(rawWorkspaces, windows, monitors, options) {
    var mons = Array.isArray(monitors) ? monitors : [];
    var primary = _cleanName(_get(options, "primary"));
    var slots = _get(options, "slots");
    var limit = _get(options, "minimapLimit");
    var entries = _workspaceEntries(rawWorkspaces, windows);
    var places = _monitorPlaces(mons);
    var perMonitor = {};
    var ids = [];
    var out = [];
    var last = -1;
    var i;
    var key;
    var entry;
    var info;
    var screen;
    var free;

    for (i = 0; i < entries.length; i++) {
        entry = entries[i];
        key = "k:" + entry.monitor;
        entry.rank = places.hasOwnProperty(key) ? places[key] : mons.length;
        ids.push(entry.id);
    }
    entries.sort(_byStrip);

    // Per monitor: the ids of its workspaces and the id of its active one.
    for (i = 0; i < entries.length; i++) {
        entry = entries[i];
        key = "k:" + entry.monitor;
        if (!perMonitor.hasOwnProperty(key)) {
            perMonitor[key] = { ids: [], active: 0, home: null };
        }
        info = perMonitor[key];
        info.ids.push(entry.id);
        if (entry.active && info.active === 0) {
            info.active = entry.id;
        }
    }

    for (i = 0; i < entries.length; i++) {
        entry = entries[i];
        key = "k:" + entry.monitor;
        screen = places.hasOwnProperty(key) ? mons[places[key]] : null;
        info = perMonitor[key];
        if (info.home === null) {
            info.home = _homeOf(info, screen, slots);
        }
        out.push({
            id: entry.id,
            name: entry.name !== "" ? entry.name : String(entry.id),
            label: workspaceLabel(entry.id, info.home, slots),
            monitor: entry.monitor,
            primary: primary !== "" && entry.monitor === primary,
            active: entry.active,
            focused: entry.focused,
            urgent: entry.urgent,
            hasFullscreen: entry.hasFullscreen,
            windows: entry.windows.length,
            isNew: false,
            minimap: minimap(entry.windows, screen, limit),
            aspect: aspectOf(_get(screen, "width"), _get(screen, "height"), DEFAULT_ASPECT)
        });
        if (primary !== "" && entry.monitor === primary) {
            last = i;
        }
    }

    if (_get(options, "allowNew") !== false && primary !== "") {
        key = "k:" + primary;
        screen = places.hasOwnProperty(key) ? mons[places[key]] : null;
        info = perMonitor.hasOwnProperty(key) ? perMonitor[key] : null;
        free = nextFreeWorkspace(ids, info !== null ? info.home : _homeOf(null, screen, slots), slots);
        if (free > 0) {
            out = out.slice(0, last + 1).concat([{
                id: free,
                name: String(free),
                label: "+",
                monitor: primary,
                primary: true,
                active: false,
                focused: false,
                urgent: false,
                hasFullscreen: false,
                windows: 0,
                isNew: true,
                minimap: [],
                aspect: aspectOf(_get(screen, "width"), _get(screen, "height"), DEFAULT_ASPECT)
            }], out.slice(last + 1));
        }
    }
    return out;
}

// One app group out of the sort keys of its windows (see _windowKeys): the
// shown windows first, then by focus rank and address.
function _groupOf(key, entries) {
    var sorted = entries.slice(0);
    var list = [];
    var seen = {};
    var workspaces = [];
    var name = "";
    var icon = "";
    var minimized = 0;
    var urgent = false;
    var active = false;
    var first;
    var rank;
    var appId;
    var i;
    var w;
    var value;
    sorted.sort(_byFocus);
    first = sorted[0].item;
    rank = sorted[0].rank;
    for (i = 0; i < sorted.length; i++) {
        w = sorted[i].item;
        list.push(w);
        value = _get(w, "name");
        if (name === "" && typeof value === "string") {
            name = value;
        }
        value = _get(w, "icon");
        if (icon === "" && typeof value === "string") {
            icon = value;
        }
        if (sorted[i].hidden === 1) {
            minimized += 1;
        } else {
            value = _get(w, "workspace");
            if (_isInteger(value) && value >= 1 && !seen.hasOwnProperty("i" + value)) {
                seen["i" + value] = true;
                workspaces.push(value);
            }
        }
        if (_get(w, "urgent") === true) {
            urgent = true;
        }
        if (_get(w, "active") === true) {
            active = true;
        }
        if (sorted[i].rank < rank) {
            rank = sorted[i].rank;
        }
    }
    workspaces.sort(_compare);
    appId = _string(_get(first, "appId"));
    if (name === "") {
        name = appId;
    }
    if (name === "") {
        name = _string(_get(first, "title"));
    }
    return {
        key: key,
        appId: appId,
        name: name,
        icon: icon,
        windows: list,
        count: list.length,
        minimized: minimized,
        workspaces: workspaces,
        urgent: urgent,
        active: active,
        rank: rank
    };
}

// Sort order of the app groups: focus rank, name without case, key.
function _byGroup(a, b) {
    return _compare(a.rank, b.rank) || _compare(a.name.toLowerCase(), b.name.toLowerCase())
        || _compare(a.key, b.key);
}

// The window records grouped by app (groupKey), the most recently focused
// app first. Records without a group key are left out.
function groupRecords(windows) {
    var places = {};
    var keys = [];
    var buckets = [];
    var out = [];
    var i;
    var key;
    if (!Array.isArray(windows)) {
        return [];
    }
    for (i = 0; i < windows.length; i++) {
        key = _get(windows[i], "groupKey");
        if (typeof key === "string" && key !== "") {
            if (!places.hasOwnProperty("k:" + key)) {
                places["k:" + key] = keys.length;
                keys.push(key);
                buckets.push([]);
            }
            buckets[places["k:" + key]].push(_windowKeys(windows[i], i, []));
        }
    }
    for (i = 0; i < keys.length; i++) {
        out.push(_groupOf(keys[i], buckets[i]));
    }
    out.sort(_byGroup);
    return out;
}

// How many windows, minimized windows, workspaces (without the placeholder
// for a new one), app groups and monitors there are. Non-arrays count as 0.
function counts(windows, workspaces, groups, monitors) {
    var minimized = 0;
    var listed = 0;
    var i;
    if (Array.isArray(windows)) {
        for (i = 0; i < windows.length; i++) {
            if (_get(windows[i], "minimized") === true) {
                minimized += 1;
            }
        }
    }
    if (Array.isArray(workspaces)) {
        for (i = 0; i < workspaces.length; i++) {
            if (_get(workspaces[i], "isNew") !== true) {
                listed += 1;
            }
        }
    }
    return {
        windows: Array.isArray(windows) ? windows.length : 0,
        minimized: minimized,
        workspaces: listed,
        groups: Array.isArray(groups) ? groups.length : 0,
        monitors: Array.isArray(monitors) ? monitors.length : 0
    };
}

// A lookup map from address to window record; the first record of an address
// wins. Only canonical "0x..." addresses become keys, so that no key can
// collide with a member of Object.prototype.
function indexByAddress(windows) {
    var map = {};
    var i;
    var address;
    if (!Array.isArray(windows)) {
        return map;
    }
    for (i = 0; i < windows.length; i++) {
        address = _get(windows[i], "address");
        if (typeof address === "string" && address.indexOf("0x") === 0
                && !map.hasOwnProperty(address)) {
            map[address] = windows[i];
        }
    }
    return map;
}

// The index of the first object in `list` whose `field` is `value`, else -1.
function _indexWhere(list, field, value) {
    var i;
    if (!Array.isArray(list)) {
        return -1;
    }
    for (i = 0; i < list.length; i++) {
        if (_get(list[i], field) === value) {
            return i;
        }
    }
    return -1;
}

// The index of the window record with this address, else -1.
function indexOfAddress(windows, address) {
    if (typeof address !== "string" || address === "") {
        return -1;
    }
    return _indexWhere(windows, "address", address);
}

// The index of the app group with this key, else -1.
function indexOfKey(groups, key) {
    if (typeof key !== "string" || key === "") {
        return -1;
    }
    return _indexWhere(groups, "key", key);
}

// The index of the workspace record with this id, else -1.
function indexOfWorkspace(workspaces, id) {
    if (!_isNumber(id)) {
        return -1;
    }
    return _indexWhere(workspaces, "id", id);
}

// One field of signature(): a type letter and the value, the separators
// escaped, so that two different values never give the same text.
function _field(value) {
    if (typeof value === "string") {
        return "s" + value.replace(/\u0003/g, "\u0003c").replace(/\u0001/g, "\u0003a")
            .replace(/\u0002/g, "\u0003b");
    }
    if (typeof value === "number") {
        return "n" + String(value);
    }
    if (value === true) {
        return "t";
    }
    if (value === false) {
        return "f";
    }
    return "u";
}

// The named fields of one record as signature fields.
function _fields(record, names) {
    var out = [];
    var i;
    for (i = 0; i < names.length; i++) {
        out.push(_field(_get(record, names[i])));
    }
    return out;
}

// A string that changes whenever anything the UI shows of the windows and
// workspaces changes, so that the caller can skip a redundant update. Fields
// are joined with U+0001 and records with U+0002.
function signature(windows, workspaces) {
    var windowFields = ["address", "appId", "title", "name", "icon", "workspace",
        "workspaceLabel", "monitor", "minimized", "floating", "fullscreen", "pinned", "urgent",
        "active", "x", "y", "width", "height", "focusRank"];
    var workspaceFields = ["id", "label", "monitor", "primary", "active", "focused", "urgent",
        "hasFullscreen", "windows", "isNew", "aspect"];
    var rectFields = ["address", "x", "y", "width", "height", "floating", "active"];
    var records = [];
    var i;
    var j;
    var fields;
    var rects;
    if (Array.isArray(windows)) {
        for (i = 0; i < windows.length; i++) {
            records.push(["w"].concat(_fields(windows[i], windowFields)).join("\u0001"));
        }
    }
    if (Array.isArray(workspaces)) {
        for (i = 0; i < workspaces.length; i++) {
            fields = ["s"].concat(_fields(workspaces[i], workspaceFields));
            rects = _get(workspaces[i], "minimap");
            if (!Array.isArray(rects)) {
                rects = [];
            }
            fields.push("n" + rects.length);
            for (j = 0; j < rects.length; j++) {
                fields = fields.concat(_fields(rects[j], rectFields));
            }
            records.push(fields.join("\u0001"));
        }
    }
    return records.join("\u0002");
}

// Node.js (the tests) reads the public names from here. QML has no module
// object and skips this block.
if (typeof module !== "undefined" && module.exports) {
    module.exports = {
        MINIMIZED: MINIMIZED,
        UNKNOWN_RANK: UNKNOWN_RANK,
        DEFAULT_ASPECT: DEFAULT_ASPECT,
        text: text,
        number: number,
        aspectOf: aspectOf,
        windowRecord: windowRecord,
        monitorRecord: monitorRecord,
        orderMonitors: orderMonitors,
        homeBlock: homeBlock,
        workspaceLabel: workspaceLabel,
        nextFreeWorkspace: nextFreeWorkspace,
        minimap: minimap,
        orderWindows: orderWindows,
        workspaceRecords: workspaceRecords,
        groupRecords: groupRecords,
        counts: counts,
        indexByAddress: indexByAddress,
        indexOfAddress: indexOfAddress,
        indexOfKey: indexOfKey,
        indexOfWorkspace: indexOfWorkspace,
        signature: signature
    };
}
