// SPDX-License-Identifier: GPL-3.0-or-later
// Type-to-filter for the window overview: turns key-event text into a query
// and matches window records and app groups against it. Pure and stateless.
// Titles and app names are untrusted text: they are only folded and searched
// with indexOf; no RegExp is ever built from them or from the query.
.pragma library

var MAX_QUERY = 64;     // UTF-16 code units
var MAX_TOKENS = 6;

// Any value as a string without throwing; null and undefined give "".
function _str(value) {
    if (typeof value === "string") {
        return value;
    }
    if (value === null || value === undefined) {
        return "";
    }
    try {
        return String(value);
    } catch (e) {
        return "";
    }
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

// Comparison form of a text: accents removed, lower case, single spaces,
// trimmed. null and undefined give "".
function fold(text) {
    var s = _str(text);
    if (s === "") {
        return "";
    }
    if (typeof s.normalize === "function") {
        try {
            s = s.normalize("NFD");
        } catch (e) {
            // Keep the text as it is.
        }
    }
    return s.replace(/[\u0300-\u036f]/g, "").toLowerCase().replace(/\s+/g, " ").trim();
}

// The folded query as words: at most MAX_TOKENS non-empty tokens.
function tokens(query) {
    var parts = fold(query).split(" ");
    var out = [];
    var i;
    for (i = 0; i < parts.length && out.length < MAX_TOKENS; i++) {
        if (parts[i] !== "") {
            out.push(parts[i]);
        }
    }
    return out;
}

// The part of a key event's text that may enter the query: C0 controls, DEL
// and C1 controls are removed; anything that is not a string gives "".
function printable(text) {
    if (typeof text !== "string") {
        return "";
    }
    return text.replace(/[\u0000-\u001f\u007f-\u009f]/g, "");
}

// The query after typing `text`: whitespace runs collapsed to one space, no
// leading space, cut to `max` code units (MAX_QUERY unless `max` is an
// integer >= 1) without splitting a surrogate pair.
function append(query, text, max) {
    var q = _str(query);
    var t = printable(text);
    var limit = MAX_QUERY;
    var s;
    var last;
    if (t === "") {
        return q;
    }
    if (typeof max === "number" && isFinite(max) && max >= 1 && Math.floor(max) === max) {
        limit = max;
    }
    s = (q + t).replace(/\s+/g, " ").replace(/^\s+/, "");
    if (s.length > limit) {
        s = s.slice(0, limit);
        last = s.charCodeAt(s.length - 1);
        if (last >= 0xD800 && last <= 0xDBFF) {
            s = s.slice(0, s.length - 1);
        }
    }
    return s;
}

// The query minus its last character; a surrogate pair is removed whole.
function backspace(query) {
    var q = _str(query);
    var n = q.length;
    var last;
    var prev;
    if (n === 0) {
        return "";
    }
    if (n >= 2) {
        last = q.charCodeAt(n - 1);
        prev = q.charCodeAt(n - 2);
        if (last >= 0xDC00 && last <= 0xDFFF && prev >= 0xD800 && prev <= 0xDBFF) {
            return q.slice(0, n - 2);
        }
    }
    return q.slice(0, n - 1);
}

// The value of one token against a folded name, app id and title: the
// highest tier that applies, 0 when the token is found nowhere.
function _tokenValue(n, a, s, tok) {
    var at = n.indexOf(tok);
    if (at === 0) {
        return 8;
    }
    if ((" " + n).indexOf(" " + tok) >= 0) {
        return 6;
    }
    if (at > 0) {
        return 4;
    }
    if (a.indexOf(tok) >= 0) {
        return 3;
    }
    if ((" " + s).indexOf(" " + tok) >= 0) {
        return 2;
    }
    if (s.indexOf(tok) >= 0) {
        return 1;
    }
    return 0;
}

// How well a window record { name, appId, title } matches all tokens: the
// sum of the token values, 0 when any token misses, 1 when there are no
// tokens. Tokens are compared as given (use tokens() to make them).
function score(record, toks) {
    var total = 0;
    var used = 0;
    var n;
    var a;
    var s;
    var i;
    var tok;
    var value;
    if (!Array.isArray(toks) || toks.length === 0) {
        return 1;
    }
    n = fold(_get(record, "name"));
    a = fold(_get(record, "appId"));
    s = fold(_get(record, "title"));
    for (i = 0; i < toks.length; i++) {
        tok = toks[i];
        if (typeof tok === "string" && tok !== "") {
            value = _tokenValue(n, a, s, tok);
            if (value === 0) {
                return 0;
            }
            total += value;
            used += 1;
        }
    }
    return used > 0 ? total : 1;
}

// A group's score: its own name and app id first, else its best window.
function _groupScore(group, toks) {
    var value = score({ name: _get(group, "name"), appId: _get(group, "appId"), title: "" }, toks);
    var windows;
    var i;
    var w;
    if (value > 0) {
        return value;
    }
    windows = _get(group, "windows");
    if (Array.isArray(windows)) {
        for (i = 0; i < windows.length; i++) {
            w = score(windows[i], toks);
            if (w > value) {
                value = w;
            }
        }
    }
    return value;
}

// Shared body of match and matchGroups: keeps the entries that score above
// 0 in their original order and remembers the first highest one.
function _filter(source, query, grouped) {
    var toks = tokens(query);
    var active = toks.length > 0;
    var items = [];
    var best = -1;
    var bestScore = 0;
    var i;
    var entry;
    var value;
    if (Array.isArray(source)) {
        for (i = 0; i < source.length; i++) {
            entry = source[i];
            if (entry === null || typeof entry !== "object") {
                continue;
            }
            if (!active) {
                items.push(entry);
                continue;
            }
            value = grouped ? _groupScore(entry, toks) : score(entry, toks);
            if (value > 0) {
                if (value > bestScore) {
                    bestScore = value;
                    best = items.length;
                }
                items.push(entry);
            }
        }
    }
    return { items: items, best: best, active: active };
}

// Filters window records by the query: { items, best, active }. Order is
// kept; best is the index in items of the highest score (the first one on
// ties), -1 when nothing matches or the query is empty.
function match(records, query) {
    return _filter(records, query, false);
}

// The same for app groups { key, name, appId, windows }: a group matches by
// its own name or app id, else by its best matching window.
function matchGroups(groups, query) {
    return _filter(groups, query, true);
}

if (typeof module !== "undefined" && module.exports) {
    module.exports = {
        MAX_QUERY: MAX_QUERY,
        MAX_TOKENS: MAX_TOKENS,
        fold: fold,
        tokens: tokens,
        printable: printable,
        append: append,
        backspace: backspace,
        score: score,
        match: match,
        matchGroups: matchGroups
    };
}
