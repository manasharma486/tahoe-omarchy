// SPDX-License-Identifier: GPL-3.0-or-later
// Test cases for modules/overview/model.js. `L` is the library object and
// `t` the tester: t.group(name), t.eq(actual, expected, label), t.ok(value,
// label) and t.near(actual, expected, tolerance, label).

function run(L, t) {
    var bad = [null, undefined, "x", {}, []];
    var pair = "\ud83d\ude00";
    var zero = { windows: 0, minimized: 0, workspaces: 0, groups: 0, monitors: 0 };
    var geo = ["x", "y", "width", "height", "aspect"];
    var state = ["active", "focused", "urgent", "hasFullscreen"];
    var evil = {
        toString: function () {
            throw new Error("no text");
        }
    };
    var monA;
    var monB;
    var monC;
    var full;
    var r;
    var list;
    var same;
    var many;
    var i;
    var w1;
    var w2;
    var w3;
    var w4;
    var order;
    var d;
    var d2;
    var ws;
    var ws2;
    var groups;
    var map;
    var sig;
    var junk;

    // The result of fn(a, b, c, d), or "threw" when it raises.
    function attempt(fn, a, b, c, d) {
        try {
            return fn(a, b, c, d);
        } catch (e) {
            return "threw";
        }
    }

    // fn called once per hostile value, passed in every argument position.
    function sweep(fn) {
        var out = [];
        var i;
        for (i = 0; i < bad.length; i++) {
            out.push(attempt(fn, bad[i], bad[i], bad[i], bad[i]));
        }
        return out;
    }

    // `value` `count` times in a list.
    function times(value, count) {
        var out = [];
        var i;
        for (i = 0; i < count; i++) {
            out.push(value);
        }
        return out;
    }

    // `piece` repeated `count` times.
    function repeat(piece, count) {
        var out = "";
        var i;
        for (i = 0; i < count; i++) {
            out += piece;
        }
        return out;
    }

    // The integers from..to.
    function span(from, to) {
        var out = [];
        var i;
        for (i = from; i <= to; i++) {
            out.push(i);
        }
        return out;
    }

    // Field `key` of every entry of a list; null for a missing entry.
    function column(list, key) {
        var out = [];
        var i;
        if (!Array.isArray(list)) {
            return "malformed";
        }
        for (i = 0; i < list.length; i++) {
            out.push(list[i] ? list[i][key] : null);
        }
        return out;
    }

    // The named fields of one record; "none" without a record.
    function pick(record, names) {
        var out = [];
        var i;
        if (record === null || typeof record !== "object") {
            return "none";
        }
        for (i = 0; i < names.length; i++) {
            out.push(record[names[i]]);
        }
        return out;
    }

    // A raw window as QML gathers it, on workspace `ws` named `wsName` of
    // monitor "DP-1".
    function raw(appId, title, ws, wsName, ipc) {
        return { title: title, appId: appId, workspace: ws, workspaceName: wsName, monitor: "DP-1", urgent: false,
            ipc: ipc };
    }

    // Field `key` of the record of a window whose ipc object says `key`: value.
    function flag(key, value) {
        var ipc = {};
        var record;
        ipc[key] = value;
        record = L.windowRecord(raw("app", "t", 1, "1", ipc), "0xaa");
        return record ? record[key] : "none";
    }

    // The focus rank of the record of a window with this focusHistoryID.
    function rankOf(value) {
        var record = L.windowRecord(raw("app", "t", 1, "1", { focusHistoryID: value }), "0xab");
        return record ? record.focusRank : "none";
    }

    // x, y, width, height and aspect of the record of a window with this
    // position and size in its ipc object.
    function geometry(at, size) {
        return pick(L.windowRecord(raw("app", "t", 1, "1", { at: at, size: size }), "0xac"), geo);
    }

    // [width, height] of the record of a 1920x1080 monitor.
    function sizeOf(transform, scale) {
        return pick(L.monitorRecord({ name: "M", width: 1920, height: 1080, scale: scale, transform: transform }),
            ["width", "height"]);
    }

    // A window record with the keys windowRecord() gives it; workspace 0 is
    // a minimized window.
    function rec(address, appId, workspace, monitor, x, y, width, height, rank) {
        return {
            address: address,
            appId: appId,
            title: appId + " window",
            name: "",
            icon: "",
            workspace: workspace,
            workspaceName: workspace > 0 ? String(workspace) : "special:minimized",
            workspaceLabel: "",
            monitor: monitor,
            minimized: workspace === 0,
            floating: false,
            fullscreen: false,
            pinned: false,
            xwayland: false,
            urgent: false,
            active: false,
            x: x,
            y: y,
            width: width,
            height: height,
            aspect: 1.6,
            focusRank: rank,
            groupKey: appId.toLowerCase()
        };
    }

    // A monitor record as monitorRecord() makes it.
    function mon(name, x, y, width, height, activeWorkspace) {
        return { name: name, id: 0, x: x, y: y, width: width, height: height, focused: false,
            activeWorkspace: activeWorkspace };
    }

    // A raw workspace as QML gathers it.
    function rawWs(id, name, monitor, active) {
        return { id: id, name: name, monitor: monitor, active: active === true, focused: false, urgent: false,
            hasFullscreen: false };
    }

    // One rectangle of a minimap.
    function rect(address, x, y, width, height, floating, active) {
        return { address: address, x: x, y: y, width: width, height: height, floating: floating, active: active };
    }

    // The two-monitor desktop, made of fresh objects on every call: "A"
    // (primary, 1600x800 at 0,0) owns block 0 and "B" (800x800 at 1600,0)
    // block 1. Workspace 14 is only known from its window, "0xe" is minimized.
    function desktop() {
        var out = {};
        out.monitors = [mon("A", 0, 0, 1600, 800, 2), mon("B", 1600, 0, 800, 800, 11)];
        out.windows = [
            rec("0xa", "firefox", 1, "A", 0, 0, 800, 800, 2),
            rec("0xb", "kitty", 1, "A", 800, 0, 800, 800, 0),
            rec("0xc", "kitty", 11, "B", 1600, 0, 800, 400, 1),
            rec("0xd", "mpv", 14, "B", 1600, 0, 800, 800, 3),
            rec("0xe", "kitty", 0, "A", 0, 0, 800, 800, 4)
        ];
        out.windows[0].name = "Firefox";
        out.windows[0].icon = "firefox-icon";
        out.windows[1].active = true;
        out.windows[2].name = "Kitty Terminal";
        out.windows[4].icon = "kitty-icon";
        out.raws = [
            rawWs(11, "11", "B", true),
            rawWs(2, "2", "A", true),
            rawWs(1, "1", "A", false),
            rawWs(-98, "special:minimized", "A", false),
            rawWs(5, "special:odd", "A", false),
            rawWs(2, "dup", "B", false),
            null,
            "junk",
            { id: "7" },
            rawWs(13, "web", "B", false)
        ];
        out.raws[1].focused = true;
        out.raws[1].hasFullscreen = true;
        out.raws[2].urgent = true;
        out.options = { primary: "A", slots: 10, minimapLimit: 6 };
        return out;
    }

    // The strip of a desktop.
    function strip(desk) {
        return L.workspaceRecords(desk.raws, desk.windows, desk.monitors, desk.options);
    }

    // The window at `index` of an app group; undefined when there is none.
    function member(group, index) {
        return group && Array.isArray(group.windows) ? group.windows[index] : undefined;
    }

    // True when the signature changes with field `key` of the window "0xb".
    function windowChange(key, value) {
        var desk = desktop();
        desk.windows[1][key] = value;
        return L.signature(desk.windows, ws) !== sig;
    }

    // True when the signature changes with field `key` of the first workspace.
    function stripChange(key, value) {
        var desk = desktop();
        var records = strip(desk);
        if (!records[0]) {
            return "no record";
        }
        records[0][key] = value;
        return L.signature(desk.windows, records) !== sig;
    }

    t.group("constants");
    t.eq([L.MINIMIZED, L.UNKNOWN_RANK, L.DEFAULT_ASPECT], ["special:minimized", 1000000, 1.6], "constants");

    t.group("text");
    t.eq([L.text("  hello\tworld\r\n "), L.text("one\ntwo"), L.text("a\u0000b\u001fc\u007fd\u0080e\u009ff\u001b[0m")],
        ["hello world", "one two", "abcdef[0m"], "text controls");
    t.eq([L.text("\u202eevil\u202c"), L.text("a\u200bb\u200fc\ufeffd\u2066e\u2069f\u202ag")], ["evil", "abcdefg"],
        "text bidi");
    t.eq([L.text("caf\u00e9 \u4e2d\u6587 " + pair), L.text("a\u00a0b\u200ac\u2065d\u206ae")],
        ["caf\u00e9 \u4e2d\u6587 " + pair, "a\u00a0b\u200ac\u2065d\u206ae"], "text kept");
    t.eq([L.text(repeat("a", 250)).length, L.text("abcdef", 3), L.text("ab cd", 3), L.text("abcdef", 2.9),
        L.text("abc", 0), L.text("abc", -1), L.text("abc", "2"), L.text("abc", NaN), L.text("abc", Infinity)],
        [200, "abc", "ab", "ab", "abc", "abc", "abc", "abc", "abc"], "text cap");
    t.eq([L.text("ab" + pair, 3), L.text("ab" + pair, 4), L.text(pair, 1), L.text("ab\ud83d"), L.text("\ude00ab")],
        ["ab", "ab" + pair, "", "ab", "\ude00ab"], "text surrogate");
    t.eq([L.text(null), L.text(undefined), L.text(""), L.text(" \t\n "), L.text(42), L.text(0), L.text(true),
        L.text(evil)], ["", "", "", "", "42", "0", "true", ""], "text non-strings");

    t.group("number and aspectOf");
    t.eq([L.number(5, 1), L.number(0, 1), L.number(-2.5, 1), L.number("5", 1), L.number(NaN, 1),
        L.number(Infinity, 1), L.number(null, 1)], [5, 0, -2.5, 1, 1, 1, 1], "number");
    t.eq([L.aspectOf(1600, 800), L.aspectOf(100, 1000), L.aspectOf(5000, 1000), L.aspectOf(300, 600)],
        [2, 0.5, 2.6, 0.5], "aspect clamp");
    t.near(L.aspectOf(1920, 1080), 1.7778, 0.0001, "aspect ratio");
    t.eq([L.aspectOf(0, 100, 1.3), L.aspectOf(0, 100, 0), L.aspectOf("16", 9), L.aspectOf(NaN, 1, -2),
        L.aspectOf(100, 0, Infinity), L.aspectOf(-4, -2)], [1.3, 1.6, 1.6, 1.6, 1.6, 1.6], "aspect fallback");

    t.group("windowRecord");
    full = { "class": "firefox", initialClass: "firefox", title: "old title", at: [100, 50], size: [800, 400],
        workspace: { id: 3, name: "3" }, floating: true, fullscreen: 0, pinned: true, xwayland: true, mapped: true,
        hidden: false, focusHistoryID: 2 };
    r = L.windowRecord({ title: "Mozilla Firefox", appId: "firefox", workspace: 3, workspaceName: "3",
        monitor: "DP-1", urgent: true, ipc: full }, "0xa1");
    t.eq(r, { address: "0xa1", appId: "firefox", title: "Mozilla Firefox", name: "", icon: "", workspace: 3,
        workspaceName: "3", workspaceLabel: "", monitor: "DP-1", minimized: false, floating: true, fullscreen: false,
        pinned: true, xwayland: true, urgent: true, active: false, x: 100, y: 50, width: 800, height: 400, aspect: 2,
        focusRank: 2, groupKey: "firefox" }, "record regular");
    r = L.windowRecord(raw("Org.Gnome.Notes", "Notes", -98, "special:minimized",
        { at: [10, 20], size: [300, 600], fullscreen: 2, focusHistoryID: 0 }), "0xa2");
    t.eq(pick(r, ["appId", "workspace", "workspaceName", "minimized", "fullscreen", "aspect", "focusRank", "groupKey"]),
        ["Org.Gnome.Notes", 0, "special:minimized", true, true, 0.5, 0, "org.gnome.notes"], "record minimized");
    t.eq([pick(L.windowRecord(raw("app", "t", -50, "special:dock", {}), "0xa3", { minimizedName: "special:dock" }),
            ["minimized", "workspace"]),
        L.windowRecord(raw("app", "t", -98, "special:minimized", {}), "0xa3", { minimizedName: "special:dock" }),
        pick(L.windowRecord(raw("app", "t", -98, "special:minimized", {}), "0xa3", { minimizedName: "" }),
            ["minimized"]),
        pick(L.windowRecord(raw("app", "t", 6, "hidden", {}), "0xa3", { minimizedName: "hidden" }),
            ["minimized", "workspace"])],
        [[true, 0], null, [true], [true, 0]], "record minimized name");
    t.eq([L.windowRecord(raw("app", "t", -99, "special:scratch", {}), "0xa4"),
        L.windowRecord(raw("app", "t", 4, "special:scratch", {}), "0xa4"),
        L.windowRecord(raw("app", "t", null, null, { workspace: { id: -97, name: "special:magic" } }), "0xa4"),
        L.windowRecord(raw("app", "t", 4, "special", {}), "0xa4")],
        [null, null, null, null], "record scratchpad");
    t.eq([L.windowRecord(raw("app", "t", -5, "odd", {}), "0xa5"), L.windowRecord(raw("app", "t", 0, "", {}), "0xa5"),
        L.windowRecord(raw("app", "t", 2.5, "2", {}), "0xa5"), L.windowRecord(raw("app", "t", null, null, {}), "0xa5"),
        L.windowRecord(raw("app", "t", "3", "3", {}), "0xa5"),
        L.windowRecord(raw("app", "t", NaN, "3", { workspace: "3" }), "0xa5")],
        [null, null, null, null, null, null], "record no workspace");
    t.eq([L.windowRecord(raw("app", "t", 1, "1", { mapped: false }), "0xa6"),
        pick(L.windowRecord(raw("app", "t", 1, "1", { mapped: 0, hidden: true }), "0xa6"), ["workspace"]),
        pick(L.windowRecord(raw("app", "t", 1, "1", { mapped: true }), "0xa6"), ["workspace"])],
        [null, [1], [1]], "record unmapped");
    t.eq([L.windowRecord(raw("", "", 1, "1", {}), "0xa7"),
        L.windowRecord(raw("\u200b", " \u0007\n", 1, "1", { "class": "\u202e", initialClass: null, title: "\t" }),
            "0xa7"),
        L.windowRecord(raw(null, null, 1, "1", null), "0xa7"),
        pick(L.windowRecord(raw("", "Popup", 1, "1", {}), "0xa7"), ["appId", "title", "groupKey"]),
        pick(L.windowRecord(raw("app", "", 1, "1", {}), "0xa7"), ["appId", "title", "groupKey"])],
        [null, null, null, ["", "Popup", "win:0xa7"], ["app", "", "app"]], "record nameless");
    t.eq([L.windowRecord(raw("app", "t", 1, "1", {}), ""), L.windowRecord(raw("app", "t", 1, "1", {}), null),
        L.windowRecord(raw("app", "t", 1, "1", {}), 161), L.windowRecord(raw("app", "t", 1, "1", {})),
        L.windowRecord(null, "0xa8"), L.windowRecord("app", "0xa8"), L.windowRecord(undefined, "0xa8")],
        [null, null, null, null, null, null, null], "record bad arguments");
    r = L.windowRecord({ title: "", appId: "", workspace: null, workspaceName: null, monitor: null, urgent: "yes",
        ipc: { "class": "", initialClass: "Kitty", title: "zsh", workspace: { id: 12, name: "12" } } }, "0xa9");
    t.eq([pick(r, ["appId", "title", "workspace", "workspaceName", "monitor", "urgent", "groupKey"]),
        pick(L.windowRecord(raw(null, null, 1, "1", { "class": "Foot", initialClass: "footclient", title: "~" }),
            "0xa9"), ["appId", "title"]),
        pick(L.windowRecord(raw("org.app", "t", 2, "2", { "class": "Other", title: "ipc",
            workspace: { id: 7, name: "7" } }), "0xa9"), ["appId", "title", "workspace", "workspaceName"])],
        [["Kitty", "zsh", 12, "12", "", false, "kitty"], ["Foot", "~"], ["org.app", "t", 2, "2"]],
        "record ipc fallbacks");
    t.eq([flag("fullscreen", 0), flag("fullscreen", 1), flag("fullscreen", 2), flag("fullscreen", true),
        flag("fullscreen", false), flag("fullscreen", "1"), flag("fullscreen", -1), flag("fullscreen", NaN),
        flag("floating", true), flag("floating", 1), flag("pinned", true), flag("pinned", "true"),
        flag("xwayland", true), flag("xwayland", null)],
        [false, true, true, true, false, false, false, false, true, false, true, false, true, false], "record flags");
    t.eq([rankOf(0), rankOf(7), rankOf(-1), rankOf(1.5), rankOf("3"), rankOf(undefined), rankOf(null),
        rankOf(Infinity)], [0, 7, 1000000, 1000000, 1000000, 1000000, 1000000, 1000000], "record focus rank");
    t.eq([pick(L.windowRecord(raw("app", "t", 1, "1", {}), "0xac"), geo), geometry([5], [100, -5]),
        geometry([1, "2"], [1, 2, 3]), geometry([-30, 40.5], [0, 0]), geometry("ab", [NaN, 10]),
        geometry([7, 8], [1920, 1080]), geometry([0, 0], [100, 1000])],
        [[0, 0, 0, 0, 1.6], [0, 0, 0, 0, 1.6], [0, 0, 0, 0, 1.6], [-30, 40.5, 0, 0, 1.6], [0, 0, 0, 0, 1.6],
            [7, 8, 1920, 1080, 1920 / 1080], [0, 0, 100, 1000, 0.5]], "record geometry");
    r = L.windowRecord({ title: "\u202eevil\u0007 title\n", appId: " My\tApp ", workspace: 1, workspaceName: "1",
        monitor: " DP-1\u0000 ", urgent: false, ipc: {} }, "0xad");
    t.eq([pick(r, ["title", "appId", "monitor", "groupKey"]),
        pick(L.windowRecord(raw("app", repeat("t", 300), 1, "1", {}), "0xad"), ["title"])],
        [["evil title", "My App", "DP-1", "my app"], [repeat("t", 200)]], "record cleaned text");
    t.eq([pick(L.windowRecord(raw("__proto__", "constructor", 1, "1", {}), "0xae"), ["appId", "title", "groupKey"]),
        pick(attempt(L.windowRecord, { title: evil, appId: "app", workspace: 1, workspaceName: "1", monitor: evil,
            urgent: false, ipc: { title: evil, at: evil, size: evil, workspace: evil, focusHistoryID: evil } },
            "0xae"), ["appId", "title", "monitor", "x", "width", "focusRank"])],
        [["__proto__", "constructor", "__proto__"], ["app", "", "", 0, 0, 1000000]], "record hostile text");

    t.group("monitorRecord");
    t.eq(L.monitorRecord({ name: "DP-1", id: 0, x: 0, y: 0, width: 3840, height: 2160, scale: 1.5, transform: 0,
        focused: true, activeWorkspace: 3 }),
        { name: "DP-1", id: 0, x: 0, y: 0, width: 2560, height: 1440, focused: true, activeWorkspace: 3 },
        "monitor scale");
    t.eq([sizeOf(0, 1), sizeOf(1, 1), sizeOf(2, 1), sizeOf(3, 1), sizeOf(5, 1), sizeOf(7, 2), sizeOf(4, 1),
        sizeOf(1.5, 1), sizeOf("1", 1)],
        [[1920, 1080], [1080, 1920], [1920, 1080], [1080, 1920], [1080, 1920], [540, 960], [1920, 1080],
            [1920, 1080], [1920, 1080]], "monitor transform");
    t.eq([sizeOf(0, 0), sizeOf(0, -2), sizeOf(0, "2"), sizeOf(0, NaN), sizeOf(0, 1.25),
        pick(L.monitorRecord({ name: "M", width: 1366, height: 768, scale: 1.5 }), ["width", "height"])],
        [[1920, 1080], [1920, 1080], [1920, 1080], [1920, 1080], [1536, 864], [911, 512]], "monitor scale fallback");
    t.eq([L.monitorRecord({ name: " eDP-1\n" }), L.monitorRecord({ name: "" }), L.monitorRecord({ name: "\u0000" }),
        L.monitorRecord({ id: 1 }), L.monitorRecord(null),
        pick(L.monitorRecord({ name: "M", id: "1", x: "5", y: NaN, width: -100, height: Infinity, focused: 1,
            activeWorkspace: 2.5 }), ["id", "x", "y", "width", "height", "focused", "activeWorkspace"]),
        pick(L.monitorRecord({ name: "M", id: 4, x: -1920, y: 300.5, activeWorkspace: -3 }),
            ["id", "x", "y", "activeWorkspace"])],
        [{ name: "eDP-1", id: -1, x: 0, y: 0, width: 0, height: 0, focused: false, activeWorkspace: 0 }, null, null,
            null, null, [-1, 0, 0, 0, 0, false, 0], [4, -1920, 300.5, 0]], "monitor defaults");

    t.group("orderMonitors");
    monA = mon("A", 0, 0, 1600, 800, 2);
    monB = mon("B", 1600, 0, 800, 800, 11);
    monC = mon("C", 0, 800, 1600, 800, 21);
    list = [monB, null, monC, monA];
    t.eq([column(L.orderMonitors(list, "B"), "name"), column(L.orderMonitors(list, "C"), "name"),
        column(L.orderMonitors(list, "none"), "name"), column(L.orderMonitors(list), "name"), column(list, "name")],
        [["B", "A", "C"], ["C", "A", "B"], ["A", "C", "B"], ["A", "C", "B"], ["B", null, "C", "A"]],
        "monitors order");
    same = [mon("b", 0, 0, 1, 1, 0), mon("a", 0, 0, 1, 1, 0), mon("a", 0, 0, 2, 2, 0), mon("c", -5, 9, 3, 3, 0)];
    t.eq([column(L.orderMonitors(same, ""), "name"), column(L.orderMonitors(same, ""), "width"),
        L.orderMonitors(null, "A"), L.orderMonitors({ length: 1 }, "A"), L.orderMonitors("AB", "A"),
        L.orderMonitors([null, 5, "x"], "A")],
        [["c", "a", "a", "b"], [3, 1, 2, 1], [], [], [], []], "monitors ties");
    t.ok(L.orderMonitors(list, "B")[0] === monB, "monitors same objects");

    t.group("homeBlock");
    t.eq([L.homeBlock([1, 2, 3, 11], 11, 10), L.homeBlock([21, 22, 5], 5, 10), L.homeBlock([10, 11, 12], 0, 10),
        L.homeBlock([7, 7, 12], 12, 10)], [0, 2, 1, 0], "home majority");
    t.eq([L.homeBlock([1, 2, 11, 12], 12, 10), L.homeBlock([11, 12, 1, 2], 1, 10), L.homeBlock([1, 2, 11, 12], 25, 10),
        L.homeBlock([11, 12, 1, 2], 0, 10), L.homeBlock([21, 11, 31], 31, 10), L.homeBlock([31, 21, 11], null, 10),
        L.homeBlock([11, 1], 11, 10)], [1, 0, 0, 0, 3, 1, 1], "home ties");
    t.eq([L.homeBlock([], 13, 10), L.homeBlock([], 0, 10), L.homeBlock(["x", -4, 2.5, 0], 23, 10),
        L.homeBlock(null, null, 10), L.homeBlock([1], 1, 0), L.homeBlock([1], 1, 2.5), L.homeBlock([1], 1, "10"),
        L.homeBlock([5, 6], 5, 1)], [1, 0, 2, 0, -1, -1, -1, 4], "home defaults");

    t.group("workspaceLabel");
    t.eq([L.workspaceLabel(13, 1, 10), L.workspaceLabel(20, 1, 10), L.workspaceLabel(11, 1, 10),
        L.workspaceLabel(10, 0, 10), L.workspaceLabel(1, 0, 10), L.workspaceLabel(13, 0, 10),
        L.workspaceLabel(3, 1, 10), L.workspaceLabel(13, -1, 0), L.workspaceLabel(13, 1, 0),
        L.workspaceLabel(13, -1, 10), L.workspaceLabel(13, 1, 2.5), L.workspaceLabel(13, "1", 10),
        L.workspaceLabel(0, 0, 10), L.workspaceLabel(-2, 0, 10), L.workspaceLabel(2.5, 0, 10),
        L.workspaceLabel("3", 0, 10), L.workspaceLabel(NaN, 0, 10), L.workspaceLabel(null, 0, 0)],
        ["3", "10", "1", "10", "1", "13", "3", "13", "13", "13", "13", "13", "", "", "", "", "", ""], "label");

    t.group("nextFreeWorkspace");
    t.eq([L.nextFreeWorkspace([1, 2, 3], 0, 10), L.nextFreeWorkspace([11, 12, 14, 3], 1, 10),
        L.nextFreeWorkspace([], 2, 10), L.nextFreeWorkspace([2, 3], 0, 10), L.nextFreeWorkspace(span(1, 10), 0, 10),
        L.nextFreeWorkspace(span(1, 9), 0, 10), L.nextFreeWorkspace(null, 0, 10),
        L.nextFreeWorkspace([], 214748364, 10), L.nextFreeWorkspace([], 214748365, 10),
        L.nextFreeWorkspace([1], -1, 10), L.nextFreeWorkspace([1], 0.5, 10), L.nextFreeWorkspace([1], "0", 10)],
        [4, 13, 21, 1, 0, 10, 1, 2147483641, 0, 0, 0, 0], "free in block");
    t.eq([L.nextFreeWorkspace([3, 7, 5], -1, 0), L.nextFreeWorkspace([], -1, 0),
        L.nextFreeWorkspace(["9", -3, 2.5, 0], 0, 0), L.nextFreeWorkspace([4], 3, -1),
        L.nextFreeWorkspace([4], 0, 2.5), L.nextFreeWorkspace([4], 0, null),
        L.nextFreeWorkspace([2147483647], -1, 0), L.nextFreeWorkspace([2147483646], -1, 0)],
        [8, 1, 1, 5, 5, 5, 0, 2147483647], "free plain");

    t.group("minimap");
    w1 = rec("0x1", "a", 1, "A", 0, 0, 800, 800, 0);
    w2 = rec("0x2", "b", 1, "A", 800, 0, 800, 400, 1);
    w3 = rec("0x3", "c", 1, "A", 1200, 600, 800, 400, 2);
    w3.floating = true;
    w3.active = true;
    w4 = rec("0x4", "d", 1, "A", -400, -200, 800, 400, 3);
    t.eq(L.minimap([w3, w1, w2, w4], monA),
        [rect("0x1", 0, 0, 0.5, 1, false, false), rect("0x2", 0.5, 0, 0.5, 0.5, false, false),
            rect("0x4", 0, 0, 0.25, 0.25, false, false), rect("0x3", 0.75, 0.75, 0.25, 0.25, true, true)],
        "minimap layout");
    many = [];
    for (i = 0; i < 14; i++) {
        many.push(rec("0x" + i, "a", 1, "A", 0, 0, 800, 800, i));
    }
    t.eq([column(L.minimap([w3, w1, w2, w4], monA, 2), "address"),
        column(L.minimap([w3, w1, w2, w4], monA, 3), "address"),
        column(L.minimap([w3, w1, w2, w4], monA, 0), "address"), L.minimap(many, monA).length,
        L.minimap(many, monA, 2.5).length, L.minimap(many, monA, 14).length],
        [["0x1", "0x2"], ["0x1", "0x2", "0x4"], ["0x1", "0x2", "0x4", "0x3"], 12, 12, 14], "minimap limit");
    t.eq(L.minimap([rec("0x5", "e", 0, "A", 0, 0, 800, 800, 4), rec("0x6", "f", 1, "A", 1600, 0, 800, 400, 5),
        rec("0x7", "g", 1, "A", 0, 0, 16, 400, 6), rec("0x8", "h", 1, "A", 0, 0, 0, 400, 7),
        rec("0x9", "i", 1, "A", 0, 0, 32, 16, 8), null, "x", {}], monA),
        [rect("0x9", 0, 0, 0.02, 0.02, false, false)], "minimap skips");
    t.eq([L.minimap([rec("0xc", "k", 11, "B", 2000, 400, 400, 400, 0)], monB),
        L.minimap([rec("0xd", "m", 1, "R", 400, 0, 400, 200, 0)], mon("R", 0, 0, 1200, 600, 1)),
        L.minimap([w1], null), L.minimap([w1], mon("Z", 0, 0, 0, 800, 0)), L.minimap([w1], mon("Z", 0, 0, 1600, -1, 0)),
        L.minimap(null, monA), L.minimap(w1, monA)],
        [[rect("0xc", 0.5, 0.5, 0.5, 0.5, false, false)], [rect("0xd", 0.3333, 0, 0.3333, 0.3333, false, false)], [],
            [], [], [], []], "minimap monitor");

    t.group("orderWindows");
    order = [
        rec("0x6", "f", 0, "A", 0, 0, 100, 100, 5),
        rec("0x1", "a", 2, "A", 0, 0, 100, 100, 0),
        rec("0x2", "b", 11, "B", 100, 0, 100, 100, 0),
        rec("0x60", "f", 0, "A", 0, 0, 100, 100, 5),
        rec("0x3", "c", 11, "B", 0, 50, 100, 100, 0),
        rec("0x5", "e", 1, "C", 0, 0, 100, 100, 0),
        rec("0x4", "d", 11, "B", 0, 0, 100, 100, 0),
        rec("0x7", "g", 0, "B", 0, 0, 100, 100, 1),
        rec("0x8", "h", 1, "A", 500, 0, 100, 100, 0),
        rec("0x40", "d", 11, "B", 0, 0, 100, 100, 0)
    ];
    t.eq(column(L.orderWindows(order, ["B", "A"]), "address"),
        ["0x4", "0x40", "0x3", "0x2", "0x8", "0x1", "0x5", "0x7", "0x6", "0x60"], "windows order");
    t.eq([column(L.orderWindows(order, null), "address"), column(order, "address")[0],
        L.orderWindows(order, ["B", "A"])[0] === order[6], L.orderWindows(null, ["A"]), L.orderWindows("ab", ["A"]),
        L.orderWindows([null, 3, "w"], ["A"])],
        [["0x5", "0x8", "0x1", "0x4", "0x40", "0x3", "0x2", "0x7", "0x6", "0x60"], "0x6", true, [], [], []],
        "windows order fallback");

    t.group("workspaceRecords");
    d = desktop();
    ws = strip(d);
    t.eq([column(ws, "id"), column(ws, "label"), column(ws, "name"), column(ws, "windows"), column(ws, "monitor")],
        [[1, 2, 3, 11, 13, 14], ["1", "2", "+", "1", "3", "4"], ["1", "2", "3", "11", "web", "14"],
            [2, 0, 0, 1, 0, 1], ["A", "A", "A", "B", "B", "B"]], "strip order");
    t.eq([column(ws, "primary"), column(ws, "isNew"), column(ws, "aspect"), pick(ws[1], state), pick(ws[3], state)],
        [[true, true, true, false, false, false], [false, false, true, false, false, false], [2, 2, 2, 1, 1, 1],
            [true, true, false, true], [true, false, false, false]], "strip flags");
    t.eq(ws[0], { id: 1, name: "1", label: "1", monitor: "A", primary: true, active: false, focused: false,
        urgent: true, hasFullscreen: false, windows: 2, isNew: false,
        minimap: [rect("0xa", 0, 0, 0.5, 1, false, false), rect("0xb", 0.5, 0, 0.5, 1, false, true)], aspect: 2 },
        "strip record");
    t.eq(ws[2], { id: 3, name: "3", label: "+", monitor: "A", primary: true, active: false, focused: false,
        urgent: false, hasFullscreen: false, windows: 0, isNew: true, minimap: [], aspect: 2 }, "strip placeholder");
    t.eq(column(ws, "minimap").slice(1),
        [[], [], [rect("0xc", 0, 0, 1, 0.5, false, false)], [], [rect("0xd", 0, 0, 1, 1, false, false)]],
        "strip minimaps");
    d = desktop();
    d.options.allowNew = false;
    d.options.minimapLimit = 1;
    ws = strip(d);
    t.eq([column(ws, "id"), column(ws, "isNew"), column(column(ws, "minimap")[0], "address"),
        column(L.workspaceRecords(d.raws, d.windows, d.monitors, { primary: "", slots: 10 }), "id"),
        column(L.workspaceRecords(d.raws, d.windows, d.monitors, { slots: 10 }), "primary"),
        column(L.workspaceRecords(d.raws, d.windows, d.monitors, null), "label")],
        [[1, 2, 11, 13, 14], times(false, 5), ["0xa"], [1, 2, 11, 13, 14], times(false, 5),
            ["1", "2", "11", "13", "14"]], "strip without new");
    d = desktop();
    d.options.slots = 0;
    ws = strip(d);
    t.eq([column(ws, "id"), column(ws, "label")], [[1, 2, 15, 11, 13, 14], ["1", "2", "+", "11", "13", "14"]],
        "strip plain numbering");
    d = desktop();
    d.options.primary = "C";
    ws = strip(d);
    ws2 = L.workspaceRecords(d.raws, d.windows, [mon("C", -1000, 0, 1000, 2000, 21)].concat(d.monitors), d.options);
    t.eq([column(ws, "id"), column(ws, "primary"), pick(ws[0], ["monitor", "label", "aspect"]), column(ws2, "id"),
        pick(ws2[0], ["monitor", "isNew", "aspect"])],
        [[3, 1, 2, 11, 13, 14], [true, false, false, false, false, false], ["C", "+", 1.6], [21, 1, 2, 11, 13, 14],
            ["C", true, 0.5]], "strip empty primary");
    list = [];
    for (i = 1; i <= 10; i++) {
        list.push(rawWs(i, String(i), "A", i === 4));
    }
    ws = L.workspaceRecords(list, [], [monA], { primary: "A", slots: 10 });
    t.eq([ws.length, column(ws, "isNew").indexOf(true), column(ws, "label"), column(ws, "active").indexOf(true)],
        [10, -1, ["1", "2", "3", "4", "5", "6", "7", "8", "9", "10"], 3], "strip full block");
    ws = L.workspaceRecords([rawWs(15, "15", "A", false), rawWs(4, "4", "Z", false), rawWs(2, null, "A", false),
        rawWs(1, "", "A", false), rawWs(12, "12", "B", false)], [], [monA, monB], { primary: "A", slots: 10 });
    t.eq([column(ws, "id"), column(ws, "label"), column(ws, "name"), column(ws, "aspect")],
        [[1, 2, 15, 3, 12, 4], ["1", "2", "15", "+", "2", "4"], ["1", "2", "15", "3", "12", "4"],
            [2, 2, 2, 2, 1, 1.6]], "strip strays");
    ws = L.workspaceRecords([rawWs(1, "1", "A", false), rawWs(12, "12", "A", true)], [], [monA],
        { primary: "A", slots: 10 });
    ws2 = L.workspaceRecords([rawWs(1, "1", "A", false), rawWs(12, "12", "A", false)], [], [monA],
        { primary: "A", slots: 10 });
    t.eq([column(ws, "label"), column(ws, "id"), column(ws2, "label"), column(ws2, "id")],
        [["1", "2", "+"], [1, 12, 11], ["1", "12", "+"], [1, 12, 2]], "strip home tie");
    ws = L.workspaceRecords([], [rec("0x1", "a", 7, "B", 1600, 0, 800, 800, 0),
        rec("0x2", "b", 7, "A", 0, 0, 800, 800, 1), rec("0x3", "c", 0, "A", 0, 0, 800, 800, 2)], [monA, monB],
        { primary: "A", slots: 10, allowNew: false });
    t.eq(ws, [{ id: 7, name: "7", label: "7", monitor: "B", primary: false, active: false, focused: false,
        urgent: false, hasFullscreen: false, windows: 2, isNew: false,
        minimap: [rect("0x1", 0, 0, 1, 1, false, false)], aspect: 1 }], "strip from windows");

    t.group("groupRecords");
    d = desktop();
    groups = L.groupRecords(d.windows);
    t.eq([column(groups, "key"), column(groups, "name"), column(groups, "count"), column(groups, "rank"),
        pick(groups[1], ["appId", "icon", "minimized", "workspaces", "urgent", "active"]),
        pick(groups[2], ["name", "icon", "workspaces"])],
        [["kitty", "firefox", "mpv"], ["Kitty Terminal", "Firefox", "mpv"], [3, 1, 1], [0, 2, 3],
            ["firefox", "firefox-icon", 0, [1], false, false], ["mpv", "", [14]]], "groups order");
    t.eq(groups[0], { key: "kitty", appId: "kitty", name: "Kitty Terminal", icon: "kitty-icon",
        windows: [d.windows[1], d.windows[2], d.windows[4]], count: 3, minimized: 1, workspaces: [1, 11],
        urgent: false, active: true, rank: 0 }, "group record");
    t.ok(member(groups[0], 0) === d.windows[1] && member(groups[0], 2) === d.windows[4], "group same objects");
    list = [rec("0x1", "Term", 0, "A", 0, 0, 100, 100, 0), rec("0x2", "term", 3, "A", 0, 0, 100, 100, 5),
        rec("0x1f", "TERM", 2, "A", 0, 0, 100, 100, 5), rec("0x3", "term", 3, "A", 0, 0, 100, 100, 9)];
    list[3].urgent = true;
    groups = L.groupRecords(list);
    t.eq([groups.length, pick(groups[0], ["key", "appId", "name", "count", "minimized", "workspaces", "urgent",
        "active", "rank"]), column(pick(groups[0], ["windows"])[0], "address")],
        [1, ["term", "TERM", "TERM", 4, 1, [2, 3], true, false, 0], ["0x1f", "0x2", "0x3", "0x1"]],
        "group inner order");
    list = [rec("0x1", "Zed", 1, "A", 0, 0, 100, 100, 7), rec("0x2", "alpha", 1, "A", 0, 0, 100, 100, 7),
        rec("0x3", "Beta", 1, "A", 0, 0, 100, 100, 7), rec("0x4", "beta2", 1, "A", 0, 0, 100, 100, 7)];
    list[3].name = "beta";
    groups = L.groupRecords(list);
    t.eq([column(groups, "key"), column(groups, "name")],
        [["alpha", "beta", "beta2", "zed"], ["alpha", "Beta", "beta", "Zed"]], "groups ties");
    list = [L.windowRecord(raw("", "Popup", 1, "1", {}), "0x9"), L.windowRecord(raw("", "Other", 1, "1", {}), "0xa"),
        null, {}, { groupKey: 5 }, { groupKey: "" }];
    groups = L.groupRecords(list);
    t.eq([column(groups, "key"), column(groups, "name"), column(groups, "appId"), column(groups, "rank")],
        [["win:0xa", "win:0x9"], ["Other", "Popup"], ["", ""], [1000000, 1000000]], "groups without class");

    t.group("counts and indexes");
    d = desktop();
    ws = strip(d);
    groups = L.groupRecords(d.windows);
    t.eq([L.counts(d.windows, ws, groups, d.monitors), L.counts(null, "x", {}, 5),
        L.counts([null, {}, { minimized: 1 }, { minimized: true }], [null, { isNew: true }, { isNew: 1 }], [], [1])],
        [{ windows: 5, minimized: 1, workspaces: 5, groups: 3, monitors: 2 }, zero,
            { windows: 4, minimized: 1, workspaces: 2, groups: 0, monitors: 1 }], "counts");
    t.eq([L.indexOfAddress(d.windows, "0xc"), L.indexOfAddress(d.windows, "0xzz"), L.indexOfAddress(d.windows, ""),
        L.indexOfAddress(d.windows, null), L.indexOfAddress([null, {}, { address: "0x1" }], "0x1"),
        L.indexOfKey(groups, "mpv"), L.indexOfKey(groups, "kitty"), L.indexOfKey(groups, "Kitty"),
        L.indexOfKey(groups, ""), L.indexOfKey(groups, undefined)],
        [2, -1, -1, -1, 2, 2, 0, -1, -1, -1], "index of address and key");
    t.eq([L.indexOfWorkspace(ws, 11), L.indexOfWorkspace(ws, 3), L.indexOfWorkspace(ws, 99),
        L.indexOfWorkspace(ws, "11"), L.indexOfWorkspace(ws, NaN), L.indexOfWorkspace([{ id: undefined }], undefined)],
        [3, 2, -1, -1, -1, -1], "index of workspace");
    map = L.indexByAddress(d.windows.concat([null, { address: "__proto__" }, { address: 5 },
        { address: "0xa", title: "second" }]));
    t.eq([Object.keys(map).sort(), map["0xc"] === d.windows[2], map["0xa"] === d.windows[0], ({}).title],
        [["0xa", "0xb", "0xc", "0xd", "0xe"], true, true, undefined], "index by address");

    t.group("signature");
    d = desktop();
    ws = strip(d);
    sig = L.signature(d.windows, ws);
    d2 = desktop();
    ws2 = strip(d2);
    t.eq([typeof sig, sig === L.signature(d2.windows, ws2), sig === L.signature(d.windows, ws),
        String(sig).indexOf("\u0001") > 0, String(sig).indexOf("\u0002") > 0, L.signature([], []),
        L.signature(null, undefined)], ["string", true, true, true, true, "", ""], "signature equal");
    t.eq([windowChange("address", "0xbb"), windowChange("appId", "Kitty"), windowChange("title", "other"),
        windowChange("name", "Kitty!"), windowChange("icon", "i"), windowChange("workspace", 2),
        windowChange("workspaceLabel", "1"), windowChange("monitor", "B"), windowChange("minimized", true),
        windowChange("floating", true), windowChange("fullscreen", true), windowChange("pinned", true),
        windowChange("urgent", true), windowChange("active", false), windowChange("x", 801), windowChange("y", 1),
        windowChange("width", 799), windowChange("height", 799), windowChange("focusRank", 9)], times(true, 19),
        "signature window fields");
    t.eq([stripChange("id", 9), stripChange("label", "x"), stripChange("monitor", "B"), stripChange("primary", false),
        stripChange("active", true), stripChange("focused", true), stripChange("urgent", false),
        stripChange("hasFullscreen", true), stripChange("windows", 3), stripChange("isNew", true),
        stripChange("aspect", 1.5), stripChange("minimap", [])], times(true, 12), "signature workspace fields");
    if (ws2[0] && ws2[0].minimap && ws2[0].minimap[1]) {
        ws2[0].minimap[1].x = 0.6;
    }
    t.eq([L.signature(d.windows, ws2) !== sig, L.signature(d.windows.slice(1), ws) !== sig,
        L.signature([d.windows[1], d.windows[0]].concat(d.windows.slice(2)), ws) !== sig,
        L.signature(d.windows, ws.slice(1)) !== sig,
        L.signature([{ workspace: 1 }], []) !== L.signature([{ workspace: "1" }], []),
        L.signature([{ title: "a", name: "b" }], []) !== L.signature([{ title: "a\u0001sb", name: "" }], []),
        L.signature([{ title: "a" }, { title: "b" }], []) !== L.signature([{ title: "a\u0002b" }], []),
        L.signature([null], []) !== L.signature([], [null])], times(true, 8), "signature differences");

    t.group("arguments");
    d = desktop();
    d2 = desktop();
    L.orderMonitors(d.monitors, "B");
    L.orderWindows(d.windows, ["B", "A"]);
    strip(d);
    L.groupRecords(d.windows);
    L.minimap(d.windows, d.monitors[0], 3);
    L.counts(d.windows, [], [], d.monitors);
    L.indexByAddress(d.windows);
    L.signature(d.windows, []);
    t.eq([d.monitors, d.windows, d.raws, d.options], [d2.monitors, d2.windows, d2.raws, d2.options],
        "arguments untouched");

    t.group("hostile input");
    t.eq([sweep(L.text), sweep(L.number), sweep(L.aspectOf), sweep(L.windowRecord), sweep(L.monitorRecord)],
        [["", "", "x", "[object Object]", ""], [null, undefined, "x", {}, []], times(1.6, 5), times(null, 5),
            times(null, 5)], "hostile scalars and records");
    t.eq([sweep(L.orderMonitors), sweep(L.orderWindows), sweep(L.minimap), sweep(L.groupRecords),
        sweep(L.workspaceRecords)], times(times([], 5), 5), "hostile lists");
    t.eq([sweep(L.homeBlock), sweep(L.workspaceLabel), sweep(L.nextFreeWorkspace)],
        [times(-1, 5), times("", 5), times(1, 5)], "hostile ids");
    t.eq([sweep(L.counts), sweep(L.indexByAddress), sweep(L.indexOfAddress), sweep(L.indexOfKey),
        sweep(L.indexOfWorkspace), sweep(L.signature)],
        [times(zero, 5), times({}, 5), times(-1, 5), times(-1, 5), times(-1, 5), times("", 5)], "hostile lookups");
    junk = [null, undefined, 5, "x", {}, [], { address: 7, groupKey: 3, workspace: "1", minimized: "no", name: 4 }];
    t.eq([attempt(L.orderWindows, junk, junk), attempt(L.orderMonitors, junk, "A"), attempt(L.groupRecords, junk),
        attempt(L.minimap, junk, { width: 100, height: 100 }, 5), attempt(L.indexByAddress, junk),
        attempt(L.counts, junk, junk, junk, junk), attempt(L.homeBlock, junk, junk, 10),
        attempt(L.nextFreeWorkspace, junk, 0, 10), attempt(L.signature, junk, junk) !== "threw",
        column(attempt(L.workspaceRecords, junk, junk, junk, { primary: "A", slots: 10 }), "id")],
        [[junk[4], junk[5], junk[6]], [junk[4], junk[5], junk[6]], [], [], {},
            { windows: 7, minimized: 0, workspaces: 7, groups: 7, monitors: 7 }, 0, 1, true, [1]],
        "hostile elements");
    list = [L.windowRecord(raw("__proto__", "one", 1, "1", {}), "0x1"),
        L.windowRecord(raw("constructor", "two", 1, "1", {}), "0x2"),
        L.windowRecord(raw("__proto__", "three", 1, "1", {}), "0x3"),
        L.windowRecord(raw("toString", "four", 1, "1", {}), "0x4"),
        L.windowRecord(raw("hasOwnProperty", "five", 1, "1", {}), "0x5")];
    groups = L.groupRecords(list);
    t.eq([column(groups, "key"), column(groups, "count"), column(groups, "name"),
        L.indexOfKey(groups, "constructor"), L.indexOfKey(groups, "valueOf")],
        [["__proto__", "constructor", "hasownproperty", "tostring"], [2, 1, 1, 1],
            ["__proto__", "constructor", "hasOwnProperty", "toString"], 1, -1], "hostile prototype keys");
    ws = L.workspaceRecords([rawWs(1, "1", "__proto__", true), rawWs(2, "2", "constructor", false)],
        [rec("0x1", "a", 1, "__proto__", 0, 0, 50, 50, 0)],
        [mon("__proto__", 0, 0, 100, 100, 1), mon("constructor", 100, 0, 100, 100, 2)],
        { primary: "__proto__", slots: 10 });
    t.eq([column(ws, "id"), column(ws, "monitor"), column(ws, "primary"), column(ws, "windows"), ({}).ids,
        ({}).home], [[1, 3, 2], ["__proto__", "__proto__", "constructor"], [true, true, false], [1, 0, 0],
        undefined, undefined], "hostile monitor names");
}

if (typeof module !== "undefined" && module.exports) {
    module.exports = { run: run };
}
