// SPDX-License-Identifier: GPL-3.0-or-later
//
// Test cases for guard.js, the security boundary of the overview module.
// A harness calls run(L, t): L is the library (every public name of guard.js)
// and t is the tester: group(name), eq(actual, expected, label),
// ok(value, label) and near(actual, expected, tolerance, label).
// The dispatch strings are spelled out to pin their exact bytes. Nothing in
// this file is ever sent to the compositor.

function run(L, t) {
    var FOCUS = 'hl.dsp.focus({ window = "address:0x55d0" })';
    var RAISE = 'hl.dsp.window.alter_zorder({ mode = "top", window = "address:0x55d0" })';
    var MOVE_STAY = 'hl.dsp.window.move({ workspace = "3", follow = false, window = "address:0x55d0" })';
    var MOVE_FOLLOW = 'hl.dsp.window.move({ workspace = "3", window = "address:0x55d0" })';
    var FOCUS_WS = 'hl.dsp.focus({ workspace = "3" })';
    var junk = [null, undefined, {}, [], NaN, -1, 1.5, "x"];
    var badAddresses;
    var badIds;
    var refused;
    var extremes;
    var outOfRange;
    var misspaced;
    var wrongShapes;
    var appended;
    var basic;
    var basicPlan;
    var mixed;
    var mixedPlan;
    var byMonitor;
    var createPlan;
    var crowd;
    var capped;
    var cappedCreate;
    var frozen;
    var frozenOptions;
    var undoCapped;
    var longHex;
    var longDigits;
    var evilAddresses;
    var evilIds;
    var produced;

    // Calls fn with up to three arguments. A throw becomes the value "threw",
    // which fails the assertion without stopping the run.
    function attempt(fn, a, b, c) {
        try {
            return fn(a, b, c);
        } catch (e) {
            return "threw";
        }
    }

    // fn(value) for every value of the list.
    function each(fn, values) {
        var out = [];
        var i;
        for (i = 0; i < values.length; i++) {
            out.push(attempt(fn, values[i]));
        }
        return out;
    }

    // fn(j, j, j) for every junk value j.
    function sweep(fn) {
        var out = [];
        var i;
        for (i = 0; i < junk.length; i++) {
            out.push(attempt(fn, junk[i], junk[i], junk[i]));
        }
        return out;
    }

    // A list that holds the same value count times.
    function repeat(value, count) {
        var out = [];
        var i;
        for (i = 0; i < count; i++) {
            out.push(value);
        }
        return out;
    }

    // The text written count times in a row.
    function times(text, count) {
        var out = "";
        var i;
        for (i = 0; i < count; i++) {
            out += text;
        }
        return out;
    }

    // The values of the list that isSafeDispatch does not accept.
    function unsafe(values) {
        var out = [];
        var i;
        for (i = 0; i < values.length; i++) {
            if (attempt(L.isSafeDispatch, values[i]) !== true) {
                out.push(values[i]);
            }
        }
        return out;
    }

    // value[key] of an object. Any other value comes back as it is, so that a
    // "threw" stays visible in the assertion.
    function part(value, key) {
        if (value === null || typeof value !== "object") {
            return value;
        }
        return value[key];
    }

    // The expected dispatch that moves a window without following it.
    function stay(address, workspace) {
        return 'hl.dsp.window.move({ workspace = "' + workspace + '", follow = false, window = "address:' + address + '" })';
    }

    // One movePlan entry.
    function entry(address, workspace, monitor) {
        return { address: address, workspace: workspace, monitor: monitor };
    }

    // count entries on workspace 1 with the addresses 0x1000, 0x1001 and so on.
    function many(count, monitor) {
        var out = [];
        var i;
        for (i = 0; i < count; i++) {
            out.push(entry("0x" + (4096 + i).toString(16), 1, monitor));
        }
        return out;
    }

    // A plan that moves nothing.
    function idle(skipped, reason) {
        return { dispatches: [], moved: [], skipped: skipped, reason: reason };
    }

    // The plan expected for these [address, origin] pairs, in this order.
    function planOf(workspace, pairs, skipped) {
        var dispatches = [];
        var moved = [];
        var i;
        for (i = 0; i < pairs.length; i++) {
            dispatches.push(stay(pairs[i][0], workspace));
            moved.push({ address: pairs[i][0], from: pairs[i][1] });
        }
        return { dispatches: dispatches, moved: moved, skipped: skipped, reason: "" };
    }

    // What matters of a large plan: sizes, both ends, skipped and reason.
    // A value that is not such a plan comes back as it is.
    function brief(plan) {
        var d = part(plan, "dispatches");
        var m = part(plan, "moved");
        if (!Array.isArray(d) || !Array.isArray(m) || d.length === 0 || m.length === 0) {
            return plan;
        }
        return {
            count: d.length,
            first: d[0],
            last: d[d.length - 1],
            movedCount: m.length,
            movedFirst: m[0],
            movedLast: m[m.length - 1],
            skipped: plan.skipped,
            reason: plan.reason
        };
    }

    // The brief expected when count windows from workspace 1 were moved.
    function briefOf(count, firstAddress, lastAddress, workspace, skipped) {
        return {
            count: count,
            first: stay(firstAddress, workspace),
            last: stay(lastAddress, workspace),
            movedCount: count,
            movedFirst: { address: firstAddress, from: 1 },
            movedLast: { address: lastAddress, from: 1 },
            skipped: skipped,
            reason: ""
        };
    }

    // Every dispatch of the given plans. A plan is a list of strings or an
    // object with a dispatches list; anything else is kept and shows as unsafe.
    function gather(plans) {
        var out = [];
        var i;
        var strings;
        for (i = 0; i < plans.length; i++) {
            strings = Array.isArray(plans[i]) ? plans[i] : part(plans[i], "dispatches");
            if (Array.isArray(strings)) {
                out = out.concat(strings);
            } else {
                out.push(strings);
            }
        }
        return out;
    }

    // moveWindow with only the address, or only the workspace, under test.
    function moveAddress(address) {
        return L.moveWindow(address, 3, false);
    }

    function moveWorkspace(workspace) {
        return L.moveWindow("0x55d0", workspace, false);
    }

    // A movePlan entry, and an undoPlan record, made from untrusted values.
    function asEntry(address) {
        return entry(address, 1, "DP-1");
    }

    function asMoved(item) {
        return { address: item.address, from: 2 };
    }

    // The owner, after its property key was made to throw whenever it is read.
    // Never hand such a value to the tester: comparing it would read it.
    function trapped(owner, key) {
        var descriptor = { enumerable: true, configurable: true };
        descriptor.get = function () {
            throw "read refused";
        };
        Object.defineProperty(owner, key, descriptor);
        return owner;
    }

    t.group("addresses");
    badAddresses = ["0x", "", " 0x1f", "0x1f\n", "0x12345678901234567", "0x1g", "0x 1f", "-0x1f", "+1f", "0x0x1f", "0x1f ", "x1f", "0x" + times("f", 17), times("f", 17)];
    t.eq(L.normalizeAddress("55D0c0ffee"), "0x55d0c0ffee", "norm bare mixed case");
    t.eq(L.normalizeAddress("0X1F"), "0x1f", "norm 0X prefix");
    t.eq(each(L.normalizeAddress, ["0x55d0", "0", "0x0", "0x" + times("F", 16), "1234567890abcdef"]),
        ["0x55d0", "0x0", "0x0", "0x" + times("f", 16), "0x1234567890abcdef"], "norm accepted forms");
    t.eq(each(L.normalizeAddress, badAddresses), repeat("", badAddresses.length), "norm rejected strings");
    t.eq(each(L.normalizeAddress, [0x1f, 31, null, undefined, true, ["0x1f"], { address: "0x1f" }]),
        repeat("", 7), "norm rejects non-strings");
    t.eq(each(L.isAddress, ["0x55d0c0ffee", "0x0", "0x" + times("f", 16), "55d0", "0X1f", "0x1F", "0x", "", "0x1f\n", " 0x1f", "0x12345678901234567", 31, null]),
        repeat(true, 3).concat(repeat(false, 10)), "isAddress canonical only");
    t.ok(L.isAddress(L.normalizeAddress("55D0c0ffee")), "isAddress accepts normalized");

    t.group("workspace ids");
    badIds = ["03", "3 ", "+3", "3.0", "1e3", "0x10", "", "0", "-3", " 3", "3\n", "2147483648", "9999999999", "12345678901", "three", "\u0663"];
    t.eq(each(L.workspaceId, [1, 3, 10, 2147483647]), [1, 3, 10, 2147483647], "ws numbers");
    t.eq(each(L.workspaceId, [0, -1, 1.5, 2147483648, NaN, Infinity, -Infinity]), repeat(0, 7), "ws rejected numbers");
    t.eq(each(L.workspaceId, ["1", "3", "10", "2147483647"]), [1, 3, 10, 2147483647], "ws digit strings");
    t.eq(each(L.workspaceId, badIds), repeat(0, badIds.length), "ws rejected strings");
    t.eq(each(L.workspaceId, [null, undefined, true, false, {}, [], [3], { id: 3 }]), repeat(0, 8), "ws rejects other types");
    t.eq(each(L.isWorkspaceId, [1, 3, 2147483647, "3", 0, -1, 1.5, 2147483648, NaN, Infinity, null, undefined, true]),
        repeat(true, 3).concat(repeat(false, 10)), "isWorkspaceId numbers only");
    t.eq(each(L.isSpecialName, ["special:minimized", "special", "special:scratch", "3", " special", "Special", "", null, 5]),
        repeat(true, 3).concat(repeat(false, 6)), "isSpecialName");
    t.eq(each(L.isMinimizedName, ["special:minimized", "special", "special:minimized ", "minimized", null, undefined]),
        [true, false, false, false, false, false], "isMinimizedName");
    t.ok(L.isMinimizedName(L.MINIMIZED) && L.isSpecialName(L.MINIMIZED), "MINIMIZED is special");
    t.eq([L.MINIMIZED, L.MAX_WORKSPACE_ID, L.MAX_BATCH], ["special:minimized", 2147483647, 64], "public values");

    t.group("builders");
    t.eq(L.focusWindow("0x55d0"), FOCUS, "focusWindow exact");
    t.eq(L.raiseWindow("0x55d0"), RAISE, "raiseWindow exact");
    t.eq(L.moveWindow("0x55d0", 3, false), MOVE_STAY, "moveWindow stay exact");
    t.eq(L.moveWindow("0x55d0", 3), MOVE_FOLLOW, "moveWindow follow exact");
    t.eq([L.moveWindow("0x55d0", 3, true), L.moveWindow("0x55d0", 3, undefined), L.moveWindow("0x55d0", 3, null), L.moveWindow("0x55d0", 3, 0), L.moveWindow("0x55d0", 3, "false")],
        repeat(MOVE_FOLLOW, 5), "moveWindow follows unless false");
    t.eq(L.focusWorkspace(3), FOCUS_WS, "focusWorkspace exact");
    t.eq([L.focusWindow("55D0"), L.raiseWindow("0X55D0"), L.moveWindow("0X55D0", "3", false), L.moveWindow("55d0", "3"), L.focusWorkspace("3"), L.focusWorkspace(2147483647)],
        [FOCUS, RAISE, MOVE_STAY, MOVE_FOLLOW, FOCUS_WS, 'hl.dsp.focus({ workspace = "2147483647" })'], "builders normalize");
    refused = [L.focusWindow("zz"), L.focusWindow(""), L.focusWindow(0x55d0), L.raiseWindow("0x"), L.moveWindow("0x55d0", 0, false), L.moveWindow("", 3, false), L.moveWindow("0x55d0", "03"), L.focusWorkspace(0), L.focusWorkspace("03"), L.focusWorkspace(2147483648)];
    t.eq(refused, repeat("", refused.length), "builders refuse invalid");

    t.group("isSafeDispatch");
    extremes = [
        'hl.dsp.focus({ workspace = "2147483647" })',
        'hl.dsp.focus({ window = "address:0x' + times("f", 16) + '" })',
        'hl.dsp.window.move({ workspace = "2147483647", window = "address:0x' + times("f", 16) + '" })',
        'hl.dsp.window.move({ workspace = "1", follow = false, window = "address:0x0" })',
        'hl.dsp.window.alter_zorder({ mode = "top", window = "address:0x0" })'
    ];
    outOfRange = [
        'hl.dsp.focus({ workspace = "2147483648" })',
        'hl.dsp.focus({ workspace = "9999999999" })',
        'hl.dsp.window.move({ workspace = "2147483648", window = "address:0x55d0" })',
        'hl.dsp.window.move({ workspace = "9999999999", follow = false, window = "address:0x55d0" })'
    ];
    misspaced = [
        "",
        " " + FOCUS,
        FOCUS + " ",
        FOCUS + "\n",
        "\n" + FOCUS,
        'hl.dsp.focus({  window = "address:0x55d0" })',
        'hl.dsp.focus({window = "address:0x55d0"})',
        'hl.dsp.focus({ window="address:0x55d0" })',
        'hl.dsp.focus ({ window = "address:0x55d0" })',
        'hl.dsp.focus({ window = "address:0x55D0" })',
        'hl.dsp.focus({ window = "address:0X55d0" })',
        'HL.DSP.FOCUS({ WINDOW = "ADDRESS:0x55d0" })',
        'hl.dsp.focus({ workspace = " 3" })',
        'hl.dsp.window.move({ workspace = "3",  window = "address:0x55d0" })',
        'hl.dsp.window.move({ workspace = "3", follow = false,window = "address:0x55d0" })',
        'hl.dsp.window.move({ workspace = "3", follow = FALSE, window = "address:0x55d0" })',
        MOVE_STAY + "\n"
    ];
    wrongShapes = [
        'hl.dsp.window.close({ window = "address:0x55d0" })',
        'hl.dsp.exec_cmd("true")',
        'hl.dsp.focus({ monitor = "DP-1" })',
        'hl.dsp.focus({ window = "0x55d0" })',
        'hl.dsp.focus({ window = "address:55d0" })',
        'hl.dsp.focus({ window = "address:0x" })',
        'hl.dsp.focus({ window = "address:0x' + times("f", 17) + '" })',
        'hl.dsp.focus({ workspace = "0" })',
        'hl.dsp.focus({ workspace = "03" })',
        'hl.dsp.focus({ workspace = "12345678901" })',
        'hl.dsp.focus({ workspace = 3 })',
        'hl.dsp.focus({ workspace = "special:minimized" })',
        'hl.dsp.window.move({ workspace = "3", follow = true, window = "address:0x55d0" })',
        'hl.dsp.window.move({ workspace = "3" })',
        'hl.dsp.window.move({ window = "address:0x55d0", workspace = "3" })',
        'hl.dsp.window.alter_zorder({ mode = "bottom", window = "address:0x55d0" })',
        'hl.dsp.window.alter_zorder({ window = "address:0x55d0" })',
        'hlXdsp.focus({ workspace = "3" })'
    ];
    appended = [
        FOCUS + FOCUS,
        FOCUS + "; " + RAISE,
        FOCUS + "\n" + RAISE,
        FOCUS_WS + " os.exit()",
        FOCUS_WS + "--",
        "return " + FOCUS_WS,
        "os.exit() " + FOCUS,
        'hl.dsp.focus({ window = "address:0x55d0" }) hl.dsp.exec_cmd("true")',
        'hl.dsp.focus({ workspace = "3" }, os.exit())',
        'hl.dsp.focus({ workspace = "3\\" })',
        'hl.dsp.focus({ workspace = "3" .. os.getenv("HOME") })'
    ];
    t.eq(each(L.isSafeDispatch, [FOCUS, FOCUS_WS, MOVE_FOLLOW, MOVE_STAY, RAISE]), repeat(true, 5), "safe: the five shapes");
    t.eq(each(L.isSafeDispatch, extremes), repeat(true, extremes.length), "safe: extreme values");
    t.eq(each(L.isSafeDispatch, outOfRange), repeat(false, outOfRange.length), "unsafe: id out of range");
    t.eq(each(L.isSafeDispatch, misspaced), repeat(false, misspaced.length), "unsafe: spacing and case");
    t.eq(each(L.isSafeDispatch, wrongShapes), repeat(false, wrongShapes.length), "unsafe: other shapes");
    t.eq(each(L.isSafeDispatch, appended), repeat(false, appended.length), "unsafe: appended text");
    t.eq(each(L.isSafeDispatch, [null, undefined, 3, true, {}, [], [FOCUS], { text: FOCUS }]), repeat(false, 8), "unsafe: non-strings");
    t.eq(unsafe([
        L.focusWindow("0x55d0"), L.focusWindow(times("F", 16)), L.raiseWindow("0X1"),
        L.moveWindow("0x55d0", 1), L.moveWindow("0x55d0", "2147483647", false), L.moveWindow("abc", 2147483647, true),
        L.focusWorkspace(1), L.focusWorkspace("10"), L.focusWorkspace(2147483647)
    ]), [], "safe: every builder output");

    t.group("activateWindowPlan");
    t.eq(L.activateWindowPlan("0x55d0", false, 3), [FOCUS, RAISE], "activate plain window");
    t.eq([L.activateWindowPlan("55D0", true, 3), L.activateWindowPlan("0x55d0", true, "3")],
        repeat([MOVE_FOLLOW, FOCUS, RAISE], 2), "activate minimized window");
    t.eq([L.activateWindowPlan("0x55d0", true, 0), L.activateWindowPlan("0x55d0", true, "special:minimized"), L.activateWindowPlan("0x55d0", true), L.activateWindowPlan("0x55d0", true, null)],
        repeat([FOCUS, RAISE], 4), "activate minimized, no workspace");
    t.eq([L.activateWindowPlan("0x55d0", 1, 3), L.activateWindowPlan("0x55d0", "true", 3), L.activateWindowPlan("0x55d0", undefined, 3), L.activateWindowPlan("0x55d0")],
        repeat([FOCUS, RAISE], 4), "activate needs minimized true");
    t.eq([L.activateWindowPlan("nope", true, 3), L.activateWindowPlan("", false, 3), L.activateWindowPlan(null, true, 3), L.activateWindowPlan("0x55d0\n", true, 3)],
        [[], [], [], []], "activate invalid address");

    t.group("movePlan");
    basic = [entry("0x1a", 1, "DP-1"), entry("0x2b", 2, "DP-1")];
    basicPlan = {
        dispatches: [
            'hl.dsp.window.move({ workspace = "3", follow = false, window = "address:0x1a" })',
            'hl.dsp.window.move({ workspace = "3", follow = false, window = "address:0x2b" })'
        ],
        moved: [{ address: "0x1a", from: 1 }, { address: "0x2b", from: 2 }],
        skipped: 0,
        reason: ""
    };
    t.eq(L.movePlan(basic, 3), basicPlan, "move two windows");

    // Accepted: the first, the two with an unknown origin and the last (its
    // address was only skipped before, never accepted). The other eight are a
    // duplicate, already on workspace 3, not an address or not an entry.
    mixed = [
        entry("0x1A", 1, "DP-1"),
        entry("1a", 2, "DP-1"),
        entry("0x2b", 3, "DP-1"),
        entry("0x2b", "3", "DP-1"),
        entry("zz", 1, "DP-1"),
        null,
        7,
        "0x3c",
        entry("0x3c", "special:minimized", "DP-1"),
        entry("0x4d", undefined, "DP-1"),
        entry("0x1a", 5, "DP-2"),
        entry("0x2b", 4, "DP-1")
    ];
    mixedPlan = attempt(L.movePlan, mixed, 3);
    t.eq(mixedPlan, planOf(3, [["0x1a", 1], ["0x3c", 0], ["0x4d", 0], ["0x2b", 4]], 8), "move skips and origins");

    t.eq([L.movePlan(basic, 0), L.movePlan(basic, "special:minimized"), L.movePlan(basic, 2147483648), L.movePlan(basic), L.movePlan("junk", 0), L.movePlan(null, "x"), L.movePlan({ length: 9 }, -1)],
        repeat(idle(2, "invalid-target"), 4).concat(repeat(idle(0, "invalid-target"), 3)), "move invalid target");
    t.eq([L.movePlan(null, 3), L.movePlan(undefined, 3), L.movePlan("0x1a", 3), L.movePlan({ 0: basic[0], length: 1 }, 3), L.movePlan([], 3), L.movePlan([entry("0x1a", 3, "DP-1"), entry("nope", 1, "DP-1"), null], 3)],
        repeat(idle(0, "nothing-to-move"), 5).concat([idle(3, "nothing-to-move")]), "move nothing to move");
    t.eq([L.movePlan(basic, "3"), L.movePlan(basic, 3, null), L.movePlan(basic, 3, 5), L.movePlan(basic, 3, "create"), L.movePlan(basic, 3, []), L.movePlan(basic, 3, {}), L.movePlan(basic, 3, { create: 1, monitor: 7 }), L.movePlan(basic, 3, { create: false, monitor: "HDMI-A-1" })],
        repeat(basicPlan, 8), "move target and option forms");

    byMonitor = [entry("0xa1", 1, "DP-2"), entry("0xb2", 1, "DP-1"), entry("0xc3", 2, "DP-2"), entry("0xd4", 2, "DP-1"), entry("0xe5", 4, "DP-3")];
    createPlan = attempt(L.movePlan, byMonitor, 9, { create: true, monitor: "DP-1" });
    t.eq(createPlan, planOf(9, [["0xb2", 1], ["0xd4", 2], ["0xa1", 1], ["0xc3", 2], ["0xe5", 4]], 0), "move create: local first");
    t.eq(L.movePlan(byMonitor, 9, { monitor: "DP-1" }), planOf(9, [["0xa1", 1], ["0xb2", 1], ["0xc3", 2], ["0xd4", 2], ["0xe5", 4]], 0), "move keeps order without create");
    t.eq([L.movePlan(byMonitor, 9, { create: true, monitor: "HDMI-A-1" }), L.movePlan(byMonitor, 9, { create: true }), L.movePlan(byMonitor, 9, { create: true, monitor: "" }), L.movePlan([null, entry("0xa1", 1, "DP-2")], 9, { create: true, monitor: "DP-1" })],
        repeat(idle(5, "needs-local-window"), 3).concat([idle(2, "needs-local-window")]), "move create: needs a local window");
    t.eq([L.movePlan([], 9, { create: true, monitor: "DP-1" }), L.movePlan([null, entry("0xb2", 9, "DP-1")], 9, { create: true, monitor: "DP-1" })],
        [idle(0, "nothing-to-move"), idle(2, "nothing-to-move")], "move create: nothing to move");

    // 70 windows: 0x1000 to 0x1045. The first 64 are 0x1000 to 0x103f. With
    // 64 windows nothing is cut off, with 65 exactly one is.
    crowd = many(70, "DP-2");
    capped = attempt(L.movePlan, crowd, 3);
    t.eq([brief(capped), brief(attempt(L.movePlan, many(64, "DP-2"), 3)), brief(attempt(L.movePlan, many(65, "DP-2"), 3))],
        [briefOf(64, "0x1000", "0x103f", 3, 6), briefOf(64, "0x1000", "0x103f", 3, 0), briefOf(64, "0x1000", "0x103f", 3, 1)], "move batch cap");
    // Only the last of the 70 is local: it goes first, then 0x1000 to 0x103e.
    cappedCreate = attempt(L.movePlan, many(69, "DP-2").concat([entry("0x1045", 1, "DP-1")]), 3, { create: true, monitor: "DP-1" });
    t.eq(brief(cappedCreate), briefOf(64, "0x1045", "0x103e", 3, 6), "move batch cap after reordering");

    frozen = [entry("0x1A", 1, "DP-1"), entry("1a", 2, "DP-2"), entry("0x2B", 2, "DP-2")];
    frozenOptions = { create: true, monitor: "DP-2" };
    t.eq([attempt(L.movePlan, frozen, 3, frozenOptions), frozen, frozenOptions],
        [planOf(3, [["0x2b", 2], ["0x1a", 1]], 1), [entry("0x1A", 1, "DP-1"), entry("1a", 2, "DP-2"), entry("0x2B", 2, "DP-2")], { create: true, monitor: "DP-2" }], "move leaves its input alone");

    t.group("undoPlan");
    t.eq(L.undoPlan([{ address: "0x1a", from: 1 }, { address: "0x2B", from: "2" }]),
        {
            dispatches: [
                'hl.dsp.window.move({ workspace = "1", follow = false, window = "address:0x1a" })',
                'hl.dsp.window.move({ workspace = "2", follow = false, window = "address:0x2b" })'
            ],
            restored: 2
        }, "undo two windows");
    t.eq(L.undoPlan([{ address: "0x1a", from: 0 }, { address: "0x2b", from: "special:minimized" }, { address: "nope", from: 2 }, { from: 2 }, null, 5, "0x3c", [], { address: "0x3c", from: 4 }, { address: "0x4d" }]),
        { dispatches: [stay("0x3c", 4)], restored: 1 }, "undo skips unknown origins and junk");
    t.eq(attempt(L.undoPlan, part(mixedPlan, "moved")), { dispatches: [stay("0x1a", 1), stay("0x2b", 4)], restored: 2 }, "undo of a move plan");
    undoCapped = attempt(L.undoPlan, crowd.map(asMoved));
    t.eq([part(undoCapped, "restored"), part(part(undoCapped, "dispatches"), "length"), part(part(undoCapped, "dispatches"), 0), part(part(undoCapped, "dispatches"), 63)],
        [64, 64, stay("0x1000", 2), stay("0x103f", 2)], "undo batch cap");

    t.group("hostile input");
    t.eq(sweep(L.normalizeAddress), repeat("", 8), "junk: normalizeAddress");
    t.eq(sweep(L.workspaceId), repeat(0, 8), "junk: workspaceId");
    t.eq([sweep(L.isAddress), sweep(L.isWorkspaceId), sweep(L.isSpecialName), sweep(L.isMinimizedName), sweep(L.isSafeDispatch)],
        repeat(repeat(false, 8), 5), "junk: predicates");
    t.eq([sweep(L.focusWindow), sweep(L.raiseWindow), sweep(L.moveWindow), sweep(L.focusWorkspace)],
        repeat(repeat("", 8), 4), "junk: builders");
    t.eq(sweep(L.activateWindowPlan), repeat([], 8), "junk: activateWindowPlan");
    t.eq(sweep(L.movePlan), repeat(idle(0, "invalid-target"), 8), "junk: movePlan");
    t.eq(sweep(L.undoPlan), repeat({ dispatches: [], restored: 0 }, 8), "junk: undoPlan");
    t.eq([attempt(L.movePlan, junk, 3, junk), attempt(L.undoPlan, junk), attempt(L.undoPlan, { 0: { address: "0x1a", from: 1 }, length: 1 }), attempt(L.activateWindowPlan, "0x55d0", junk, junk), attempt(L.moveWindow, "0x55d0", junk, false), attempt(L.moveWindow, junk, 3, false)],
        [idle(8, "nothing-to-move"), { dispatches: [], restored: 0 }, { dispatches: [], restored: 0 }, [FOCUS, RAISE], "", ""], "junk: beside valid arguments");
    // A property that throws when read counts as missing: no address means
    // skipped, no workspace means origin 0, no monitor means not local.
    t.eq([
        attempt(L.movePlan,
            [trapped({}, "address"), trapped(entry("0x2b", 1, "DP-1"), "workspace"), trapped(entry("0x3c", 1, "DP-1"), "monitor"), entry("0x1a", 1, "DP-1")],
            3, trapped({ monitor: "DP-1" }, "create")),
        attempt(L.movePlan, trapped([entry("0x2b", 1, "DP-1"), entry("0x1a", 1, "DP-1")], 0), 3, trapped({ create: true }, "monitor")),
        attempt(L.undoPlan, [trapped({ from: 1 }, "address"), trapped({ address: "0x2b" }, "from"), { address: "0x1a", from: 1 }]),
        attempt(L.undoPlan, trapped([{ address: "0x2b", from: 1 }, { address: "0x1a", from: 1 }], 0))
    ], [
        planOf(3, [["0x2b", 0], ["0x3c", 1], ["0x1a", 1]], 1),
        idle(2, "needs-local-window"),
        { dispatches: [stay("0x1a", 1)], restored: 1 },
        { dispatches: [stay("0x1a", 1)], restored: 1 }
    ], "junk: properties that throw");

    longHex = times("0123456789abcdef", 6250);
    longDigits = times("9", 5000);
    evilAddresses = [
        '0x55d0" })',
        '0x55d0" }) os.exit() --',
        '0x55d0", workspace = "1',
        "0x55d0\n",
        "0x55d0\nos.exit()",
        "0x55d0 ",
        " 0x55d0",
        "0x55d0;",
        "0x55d0}",
        "{0x55d0}",
        '"0x55d0"',
        "0x55d0'",
        "0x55d0\\",
        "0x55d0\u0000",
        "address:0x55d0",
        "0x55d0,0x1a",
        "0x55d0 or 0x1a",
        'os.execute("true")',
        "0x" + longHex,
        longHex
    ];
    evilIds = [
        '3" })',
        '3" }) os.exit() --',
        '3", follow = true, x = "',
        "3\n",
        "3\nos.exit()",
        " 3",
        "3 ",
        "3;",
        "{3}",
        '"3"',
        "3'",
        "3\\",
        "3\u0000",
        "-3",
        "3e2",
        "0x3",
        "special:minimized",
        "1 or 1",
        longDigits
    ];
    t.eq(each(L.normalizeAddress, evilAddresses).concat(each(L.focusWindow, evilAddresses), each(L.raiseWindow, evilAddresses), each(moveAddress, evilAddresses)),
        repeat("", 4 * evilAddresses.length), "hostile addresses build nothing");
    t.eq([each(L.workspaceId, evilIds), each(L.focusWorkspace, evilIds), each(moveWorkspace, evilIds)],
        [repeat(0, evilIds.length), repeat("", evilIds.length), repeat("", evilIds.length)], "hostile ids build nothing");
    t.eq([
        attempt(L.movePlan, evilAddresses.map(asEntry), 3),
        attempt(L.movePlan, basic, '3" })'),
        attempt(L.movePlan, [entry("0x1a", '1" })', "DP-1")], 3),
        attempt(L.undoPlan, [{ address: "0x1a", from: '1" })' }, { address: '0x1a" })', from: 1 }]),
        attempt(L.activateWindowPlan, "0x55d0", true, '3" })'),
        attempt(L.activateWindowPlan, '0x55d0" })', true, 3)
    ], [
        idle(evilAddresses.length, "nothing-to-move"),
        idle(2, "invalid-target"),
        planOf(3, [["0x1a", 0]], 0),
        { dispatches: [], restored: 0 },
        [FOCUS, RAISE],
        []
    ], "hostile values in plans");
    t.eq([
        attempt(L.normalizeAddress, longHex),
        attempt(L.normalizeAddress, "0x" + longHex),
        attempt(L.isAddress, "0x" + longHex),
        attempt(L.workspaceId, longDigits),
        attempt(L.focusWindow, "0x" + longHex),
        attempt(L.focusWorkspace, longDigits),
        attempt(L.isSafeDispatch, FOCUS + longHex),
        attempt(L.isSafeDispatch, 'hl.dsp.focus({ window = "address:0x' + longHex + '" })'),
        attempt(L.isSafeDispatch, 'hl.dsp.focus({ workspace = "' + longDigits + '" })'),
        attempt(L.isSafeDispatch, longHex)
    ], ["", "", false, 0, "", "", false, false, false, false], "very long strings");

    // 2 + 3 + 2 + 4 + 5 + 64 + 64 + 2 + 64 strings.
    produced = gather([
        attempt(L.activateWindowPlan, "0x55d0", false, 3),
        attempt(L.activateWindowPlan, "55D0", true, 2147483647),
        attempt(L.movePlan, basic, "2147483647"),
        mixedPlan,
        createPlan,
        capped,
        cappedCreate,
        attempt(L.undoPlan, part(mixedPlan, "moved")),
        undoCapped
    ]);
    t.eq([unsafe(produced), produced.length], [[], 210], "every plan string is safe");
}

if (typeof module !== "undefined" && module.exports) {
    module.exports = { run: run };
}
