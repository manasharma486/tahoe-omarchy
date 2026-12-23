// SPDX-License-Identifier: GPL-3.0-or-later
//
// Security boundary of the overview module (a Mission Control-style window
// overview for the Hyprland compositor). This library validates window
// addresses and workspace ids and is the only code allowed to build the
// command strings sent to the compositor. No other code concatenates such
// strings. Stateless and total: no function throws or changes its arguments,
// and junk in gives the documented safe default out.
.pragma library

// The workspace Omarchy parks minimized windows on.
var MINIMIZED = "special:minimized";

// The highest id a regular workspace can have.
var MAX_WORKSPACE_ID = 2147483647;

// The most windows one move plan may touch.
var MAX_BATCH = 64;

// Private patterns. Each is anchored at both ends and none is global, so
// test() keeps no position from one call to the next.
var _HEX_DIGITS = /^[0-9a-fA-F]{1,16}$/;
var _ADDRESS = /^0x[0-9a-f]{1,16}$/;
var _WORKSPACE_TEXT = /^[1-9][0-9]{0,9}$/;

// The five dispatch shapes isSafeDispatch accepts, one pattern per shape.
var _SAFE_FOCUS_WINDOW = /^hl\.dsp\.focus\(\{ window = "address:0x[0-9a-f]{1,16}" \}\)$/;
var _SAFE_FOCUS_WORKSPACE = /^hl\.dsp\.focus\(\{ workspace = "[1-9][0-9]{0,9}" \}\)$/;
var _SAFE_MOVE_FOLLOW = /^hl\.dsp\.window\.move\(\{ workspace = "[1-9][0-9]{0,9}", window = "address:0x[0-9a-f]{1,16}" \}\)$/;
var _SAFE_MOVE_STAY = /^hl\.dsp\.window\.move\(\{ workspace = "[1-9][0-9]{0,9}", follow = false, window = "address:0x[0-9a-f]{1,16}" \}\)$/;
var _SAFE_RAISE = /^hl\.dsp\.window\.alter_zorder\(\{ mode = "top", window = "address:0x[0-9a-f]{1,16}" \}\)$/;

// One property of an untrusted value, read once. A value that is not an
// object, or a read that fails, gives undefined.
function _field(owner, key) {
    if (owner === null || typeof owner !== "object") {
        return undefined;
    }
    try {
        return owner[key];
    } catch (e) {
        return undefined;
    }
}

// Canonical form of a window address: "0x" plus lower-case hex digits. Only a
// string made of an optional 0x or 0X prefix and 1 to 16 hex digits is
// accepted; anything else gives "".
function normalizeAddress(value) {
    var digits;
    var prefix;
    if (typeof value !== "string") {
        return "";
    }
    digits = value;
    prefix = value.slice(0, 2);
    if (prefix === "0x" || prefix === "0X") {
        digits = value.slice(2);
    }
    if (!_HEX_DIGITS.test(digits)) {
        return "";
    }
    return "0x" + digits.toLowerCase();
}

// True only for a string that is already a canonical address.
function isAddress(value) {
    return typeof value === "string" && _ADDRESS.test(value);
}

// A regular (numbered) workspace id, or 0 when the value is not one. Accepts
// an integer from 1 to MAX_WORKSPACE_ID, given as a number or as plain decimal
// digits in a string.
function workspaceId(value) {
    var n;
    if (typeof value === "number") {
        n = value;
    } else if (typeof value === "string" && _WORKSPACE_TEXT.test(value)) {
        n = Number(value);
    } else {
        return 0;
    }
    if (!isFinite(n) || Math.floor(n) !== n || n < 1 || n > MAX_WORKSPACE_ID) {
        return 0;
    }
    return n;
}

// True only for a number that is itself a regular workspace id (never for 0,
// and never for a string of digits).
function isWorkspaceId(value) {
    var n = workspaceId(value);
    return typeof value === "number" && n !== 0 && n === value;
}

// True for the name of a special workspace: "special" or "special:name".
function isSpecialName(name) {
    return typeof name === "string" && name.indexOf("special") === 0;
}

// True for the name of the workspace that holds minimized windows.
function isMinimizedName(name) {
    return name === MINIMIZED;
}

// Dispatch that gives a window the keyboard focus, or "" for a bad address.
function focusWindow(address) {
    var a = normalizeAddress(address);
    if (a === "") {
        return "";
    }
    return 'hl.dsp.focus({ window = "address:' + a + '" })';
}

// Dispatch that puts a window above the others, or "" for a bad address.
function raiseWindow(address) {
    var a = normalizeAddress(address);
    if (a === "") {
        return "";
    }
    return 'hl.dsp.window.alter_zorder({ mode = "top", window = "address:' + a + '" })';
}

// Dispatch that moves a window onto a regular workspace, or "" when the
// address or the workspace is invalid. The view follows the window unless
// follow is strictly false.
function moveWindow(address, workspace, follow) {
    var a = normalizeAddress(address);
    var n = workspaceId(workspace);
    var stay = "";
    if (a === "" || n === 0) {
        return "";
    }
    if (follow === false) {
        stay = "follow = false, ";
    }
    return 'hl.dsp.window.move({ workspace = "' + n + '", ' + stay + 'window = "address:' + a + '" })';
}

// Dispatch that shows a regular workspace, or "" for a bad id.
function focusWorkspace(workspace) {
    var n = workspaceId(workspace);
    if (n === 0) {
        return "";
    }
    return 'hl.dsp.focus({ workspace = "' + n + '" })';
}

// Whether the workspace number of a dispatch that already matched one of the
// workspace shapes is a valid id (the shapes allow up to ten digits).
function _workspaceInRange(text) {
    var key = 'workspace = "';
    var at = text.indexOf(key);
    var start;
    var end;
    if (at < 0) {
        return false;
    }
    start = at + key.length;
    end = text.indexOf('"', start);
    if (end < 0) {
        return false;
    }
    return workspaceId(text.slice(start, end)) !== 0;
}

// Defence in depth: the caller checks every string with this right before
// sending it. True only when text is, in full, one of the five dispatches
// built above, with a workspace number that is a valid id.
function isSafeDispatch(text) {
    if (typeof text !== "string") {
        return false;
    }
    if (_SAFE_FOCUS_WINDOW.test(text) || _SAFE_RAISE.test(text)) {
        return true;
    }
    if (_SAFE_FOCUS_WORKSPACE.test(text) || _SAFE_MOVE_FOLLOW.test(text) || _SAFE_MOVE_STAY.test(text)) {
        return _workspaceInRange(text);
    }
    return false;
}

// The dispatches that bring a window to the front, in order: a minimized
// window is first moved back onto the current workspace, then the window is
// focused and raised. [] for a bad address.
function activateWindowPlan(address, minimized, currentWorkspace) {
    var a = normalizeAddress(address);
    var plan = [];
    if (a === "") {
        return plan;
    }
    if (minimized === true && workspaceId(currentWorkspace) !== 0) {
        plan.push(moveWindow(a, currentWorkspace));
    }
    plan.push(focusWindow(a));
    plan.push(raiseWindow(a));
    return plan;
}

// A plan that moves several windows onto one workspace without following
// them: the dispatches, what was moved (address and origin), how many entries
// were skipped and why nothing happened ("" when something is dispatched).
function movePlan(entries, workspace, options) {
    var items = Array.isArray(entries) ? entries : [];
    var target = workspaceId(workspace);
    var create = _field(options, "create") === true;
    var wanted = _field(options, "monitor");
    var monitor = "";
    var seen = {};
    var candidates = [];
    var local = [];
    var remote = [];
    var dispatches = [];
    var moved = [];
    var skipped = 0;
    var reason = "";
    var entry;
    var a;
    var origin;
    var i;

    if (target === 0) {
        return { dispatches: [], moved: [], skipped: items.length, reason: "invalid-target" };
    }
    if (typeof wanted === "string" && wanted !== "") {
        monitor = wanted;
    }

    // Keep the entries with a valid address that was not accepted before and
    // that are not on the target already. An unknown origin is 0.
    for (i = 0; i < items.length; i++) {
        entry = _field(items, i);
        a = normalizeAddress(_field(entry, "address"));
        if (a === "" || seen[a] === true) {
            skipped++;
        } else {
            origin = workspaceId(_field(entry, "workspace"));
            if (origin === target) {
                skipped++;
            } else {
                seen[a] = true;
                candidates.push({ address: a, from: origin, local: (monitor !== "" && _field(entry, "monitor") === monitor) });
            }
        }
    }

    // A workspace that does not exist yet is created on the monitor of the
    // first window sent to it, so the local windows go first and at least one
    // is needed.
    if (create) {
        for (i = 0; i < candidates.length; i++) {
            if (candidates[i].local) {
                local.push(candidates[i]);
            } else {
                remote.push(candidates[i]);
            }
        }
        if (local.length === 0) {
            if (candidates.length > 0) {
                reason = "needs-local-window";
            }
            skipped += candidates.length;
            candidates = [];
        } else {
            candidates = local.concat(remote);
        }
    }

    for (i = 0; i < candidates.length; i++) {
        if (i < MAX_BATCH) {
            dispatches.push(moveWindow(candidates[i].address, target, false));
            moved.push({ address: candidates[i].address, from: candidates[i].from });
        } else {
            skipped++;
        }
    }

    if (dispatches.length === 0 && reason === "") {
        reason = "nothing-to-move";
    }
    return { dispatches: dispatches, moved: moved, skipped: skipped, reason: reason };
}

// The dispatches that send windows back where a movePlan took them from, and
// how many there are. Windows whose origin is unknown (from 0) stay put.
function undoPlan(moved) {
    var items = Array.isArray(moved) ? moved : [];
    var dispatches = [];
    var item;
    var a;
    var origin;
    var i;
    for (i = 0; i < items.length && dispatches.length < MAX_BATCH; i++) {
        item = _field(items, i);
        a = normalizeAddress(_field(item, "address"));
        origin = workspaceId(_field(item, "from"));
        if (a !== "" && origin !== 0) {
            dispatches.push(moveWindow(a, origin, false));
        }
    }
    return { dispatches: dispatches, restored: dispatches.length };
}

// Node.js (the tests) reads the public names from here. QML has no module
// object and skips this block.
if (typeof module !== "undefined" && module.exports) {
    module.exports = {
        MINIMIZED: MINIMIZED,
        MAX_WORKSPACE_ID: MAX_WORKSPACE_ID,
        MAX_BATCH: MAX_BATCH,
        normalizeAddress: normalizeAddress,
        isAddress: isAddress,
        workspaceId: workspaceId,
        isWorkspaceId: isWorkspaceId,
        isSpecialName: isSpecialName,
        isMinimizedName: isMinimizedName,
        focusWindow: focusWindow,
        raiseWindow: raiseWindow,
        moveWindow: moveWindow,
        focusWorkspace: focusWorkspace,
        isSafeDispatch: isSafeDispatch,
        activateWindowPlan: activateWindowPlan,
        movePlan: movePlan,
        undoPlan: undoPlan
    };
}
