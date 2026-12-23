// SPDX-License-Identifier: GPL-3.0-or-later
// Test cases for modules/overview/filter.js. `L` is the library object and
// `t` the tester: t.group(name), t.eq(actual, expected, label) and
// t.ok(value, label).

function run(L, t) {
    var bad = [null, undefined, 5, {}, []];
    var pair = "\ud83d\ude00";
    var s62;
    var s63;
    var s64;
    var fx;
    var wins;
    var ranked;
    var junk;
    var groups;
    var odd;
    var r;

    // The result of fn(a, b, c), or "threw" when it raises.
    function attempt(fn, a, b, c) {
        try {
            return fn(a, b, c);
        } catch (e) {
            return "threw";
        }
    }

    // fn called once per hostile value, passed in every argument position; a
    // given `second` replaces the hostile second argument.
    function sweep(fn, second) {
        var out = [];
        var i;
        for (i = 0; i < bad.length; i++) {
            out.push(attempt(fn, bad[i], second === undefined ? bad[i] : second, bad[i]));
        }
        return out;
    }

    // `text` repeated `count` times.
    function repeat(text, count) {
        var out = "";
        var i;
        for (i = 0; i < count; i++) {
            out += text;
        }
        return out;
    }

    // A match result as [the `key` of every item, best, active].
    function view(result, key) {
        var out = [];
        var i;
        if (!result || !Array.isArray(result.items)) {
            return "malformed";
        }
        for (i = 0; i < result.items.length; i++) {
            out.push(result.items[i] ? result.items[i][key] : null);
        }
        return [out, result.best, result.active];
    }

    // The match result that keeps nothing.
    function empty(active) {
        return { items: [], best: -1, active: active };
    }

    t.group("constants");
    t.eq([L.MAX_QUERY, L.MAX_TOKENS], [64, 6], "constants");

    t.group("fold");
    t.eq(L.fold("FireFox"), "firefox", "fold lower case");
    t.eq(L.fold("Caf\u00e9"), "cafe", "fold accent");
    t.eq([L.fold("\u00c5ngstr\u00f6m \u00d1and\u00fa"), L.fold("cafe\u0301 CRE\u0300ME")],
        ["angstrom nandu", "cafe creme"], "fold accents mixed");
    t.eq([L.fold("  Hello \t\r\n  World  "), L.fold("a\u00a0\u2003b"), L.fold(" \t ")],
        ["hello world", "a b", ""], "fold whitespace");
    t.eq([L.fold(null), L.fold(undefined), L.fold("")], ["", "", ""], "fold null");
    t.eq([L.fold(42), L.fold(-1.5), L.fold(0)], ["42", "-1.5", "0"], "fold numbers");

    t.group("tokens");
    t.eq([L.tokens("  Fire   FOX "), L.tokens("Caf\u00e9\tBAR"), L.tokens(42)],
        [["fire", "fox"], ["cafe", "bar"], ["42"]], "tokens split");
    t.eq([L.tokens(""), L.tokens("   "), L.tokens(null)], [[], [], []], "tokens empty");
    t.eq(L.tokens("a b c d e f g h"), ["a", "b", "c", "d", "e", "f"], "tokens limit");

    t.group("printable");
    t.eq([L.printable("\r"), L.printable("\t"), L.printable("\u001b"), L.printable("\b")],
        ["", "", "", ""], "printable control keys");
    t.eq([L.printable("\u007f\u0080\u009f"), L.printable("a\u0000b\u009fc\u00a0d")],
        ["", "abc\u00a0d"], "printable del and c1");
    t.eq([L.printable("a"), L.printable(" "), L.printable("Z9~"), L.printable("\u00e9" + pair)],
        ["a", " ", "Z9~", "\u00e9" + pair], "printable text");
    t.eq([L.printable(null), L.printable(65), L.printable(["a"])], ["", "", ""],
        "printable non-string");

    t.group("append");
    s62 = repeat("x", 62);
    s63 = s62 + "x";
    s64 = s63 + "x";
    t.eq([L.append("", "a"), L.append("fire", "f"), L.append("fire ", "f")],
        ["a", "firef", "fire f"], "append chars");
    t.eq([L.append("", " "), L.append("", "   "), L.append("  a", "b")], ["", "", "ab"],
        "append no leading space");
    t.eq([L.append("fire", " "), L.append("fire ", " ")], ["fire ", "fire "],
        "append trailing space kept");
    t.eq(L.append("a", "  b   c  "), "a b c ", "append collapse");
    t.eq([L.append("fire", "\r"), L.append("fire", "\t"), L.append("fire", "\u001b"),
        L.append("fire", "\b"), L.append("fire", ""), L.append("fire", 5)],
        ["fire", "fire", "fire", "fire", "fire", "fire"], "append control ignored");
    t.eq([L.append("a", "\u0007b\u001bc"), L.append(" x ", "\r"), L.append(null, "x"),
        L.append(undefined, "x"), L.append(12, "3")],
        ["abc", " x ", "x", "x", "123"], "append odd input");
    t.eq([L.append(s64, "y"), L.append(s63, "yz")], [s64, s63 + "y"], "append cap");
    t.eq([L.append("abc", "def", 4), L.append("abc", "def", 1), L.append("abcdef", "g", 3),
        L.append("ab", pair, 3), L.append("ab", pair, 4)],
        ["abcd", "a", "abc", "ab", "ab" + pair], "append custom max");
    t.eq([L.append("abc", "d", 0), L.append("abc", "d", 2.5), L.append("abc", "d", -3),
        L.append("abc", "d", "2"), L.append("abc", "d", NaN), L.append("abc", "d", Infinity),
        L.append("abc", "d", null)],
        ["abcd", "abcd", "abcd", "abcd", "abcd", "abcd", "abcd"], "append bad max");
    t.eq([L.append(s63, pair), L.append(s62, pair)], [s63, s62 + pair],
        "append surrogate at cap");

    t.group("backspace");
    t.eq([L.backspace("fire"), L.backspace("x"), L.backspace("fire "), L.backspace("caf\u00e9")],
        ["fir", "", "fire", "caf"], "backspace one unit");
    t.eq([L.backspace("a" + pair), L.backspace(pair), L.backspace("a\ude00"),
        L.backspace("a\ud83d")],
        ["a", "", "a", "a"], "backspace surrogates");
    t.eq([L.backspace(""), L.backspace(null), L.backspace(undefined)], ["", "", ""],
        "backspace empty");

    t.group("score");
    fx = {
        name: "Firefox Nightly",
        appId: "org.mozilla.firefox",
        title: "GitHub - Pull Requests"
    };
    t.eq(L.score(fx, ["fire"]), 8, "score name prefix");
    t.eq(L.score(fx, ["night"]), 6, "score name word");
    t.eq(L.score(fx, ["fox"]), 4, "score name contains");
    t.eq(L.score(fx, ["mozilla"]), 3, "score appid contains");
    t.eq([L.score(fx, ["git"]), L.score(fx, ["pull"])], [2, 2], "score title word");
    t.eq(L.score(fx, ["hub"]), 1, "score title contains");
    t.eq([L.score(fx, ["fire", "git"]),
        L.score(fx, ["fire", "night", "fox", "mozilla", "pull", "hub"])],
        [10, 24], "score token sums");
    t.eq([L.score(fx, ["zzz"]), L.score(fx, ["fire", "zzz"]), L.score(fx, ["zzz", "fire"])],
        [0, 0, 0], "score failing token");
    t.eq([L.score(fx, []), L.score(fx, null), L.score(fx, "fire"),
        L.score(fx, [null, "fire", 7, ""]), L.score(fx, [null, "", 7, {}])],
        [1, 1, 1, 8, 1], "score ignored tokens");
    t.eq([L.score({ name: "Caf\u00e9 Noir" }, ["cafe"]), L.score({ name: 42, appId: null }, ["42"]),
        L.score({}, ["a"]), L.score(null, ["a"]),
        L.score({ name: "Notes", title: "Notes - todo" }, ["notes"])],
        [8, 8, 0, 0, 8], "score odd records");

    t.group("match");
    wins = [
        { name: "Firefox", appId: "firefox", title: "GitHub - Mozilla Firefox" },
        { name: "Files", appId: "org.gnome.Nautilus", title: "Home" },
        { name: "Terminal", appId: "kitty", title: "vim notes.txt" },
        { name: "Calculator", appId: "org.gnome.Calculator", title: "a+b (c) [d]" },
        { name: "Text Editor", appId: "org.gnome.TextEditor", title: "firewall rules" }
    ];
    ranked = [
        { name: "Notes", appId: "notes", title: "Firefox tips" },
        { name: "Campfire", appId: "campfire", title: "Chat" },
        { name: "Firefox", appId: "firefox", title: "Start" },
        { name: "Fire TV", appId: "firetv", title: "Remote" },
        { name: "Mail", appId: "mail", title: "Inbox" }
    ];
    junk = [null, 5, "Firefox", wins[0], undefined, true];
    t.eq(view(L.match(wins, "fi"), "name"), [["Firefox", "Files", "Text Editor"], 0, true],
        "match order kept");
    t.eq(view(L.match(ranked, "FIRE "), "name"),
        [["Notes", "Campfire", "Firefox", "Fire TV"], 2, true], "match best index");
    r = L.match(wins, "  ");
    t.eq(view(r, "name"),
        [["Firefox", "Files", "Terminal", "Calculator", "Text Editor"], -1, false],
        "match inactive copy");
    t.ok(!!r && Array.isArray(r.items) && r.items !== wins && r.items.length === 5 &&
        r.items[0] === wins[0] && r.items[4] === wins[4], "match shallow copy");
    t.eq([view(L.match(junk, "fire"), "name"), view(L.match(junk, ""), "name")],
        [[["Firefox"], 0, true], [["Firefox"], -1, false]], "match junk records");
    t.eq(view(L.match(wins, "(c)"), "name"), [["Calculator"], 0, true],
        "match regex chars literal");
    t.eq([view(L.match(wins, "A+B [D]"), "name"), view(L.match(wins, ".*"), "name"),
        view(L.match(wins, "a.b"), "name"), view(L.match(wins, "^fire|\\w+$"), "name")],
        [[["Calculator"], 0, true], [[], -1, true], [[], -1, true], [[], -1, true]],
        "match metachars literal");
    t.eq([L.match(wins, "zzz"), L.match(null, "fire"), L.match("abc", ""), L.match({}, "x")],
        [empty(true), empty(true), empty(false), empty(true)], "match empty results");

    t.group("matchGroups");
    groups = [
        {
            key: "firefox",
            name: "Firefox",
            appId: "firefox",
            windows: [
                { name: "Firefox", appId: "firefox", title: "GitHub" },
                { name: "Firefox", appId: "firefox", title: "Weather" }
            ]
        },
        {
            key: "kitty",
            name: "Terminal",
            appId: "kitty",
            windows: [{ name: "Terminal", appId: "kitty", title: "git log" }]
        },
        { key: "files", name: "Files", appId: "org.gnome.Nautilus" },
        {
            key: "mail",
            name: "Mail",
            appId: "thunderbird",
            windows: [{ name: "Mail", appId: "thunderbird", title: "Inbox" }]
        }
    ];
    odd = [
        null,
        { key: "junk", name: "Junk", windows: [null, 5, "git", { title: "git status" }] },
        7,
        { key: "text", name: "Editor", windows: "git" },
        { key: "bare" },
        { key: "repo", name: "Git Client", windows: null }
    ];
    t.eq(view(L.matchGroups(groups, "fire"), "key"), [["firefox"], 0, true],
        "groups name match");
    t.eq(view(L.matchGroups(groups, "git"), "key"), [["firefox", "kitty"], 0, true],
        "groups window title match");
    t.eq(view(L.matchGroups(groups, "t"), "key"),
        [["firefox", "kitty", "files", "mail"], 1, true], "groups name beats title");
    t.eq(view(L.matchGroups(groups, ""), "key"),
        [["firefox", "kitty", "files", "mail"], -1, false], "groups inactive copy");
    t.eq(view(L.matchGroups(odd, "git"), "key"), [["junk", "repo"], 1, true], "groups junk");

    t.group("hostile input");
    t.eq(sweep(L.fold), ["", "", "5", "[object object]", ""], "hostile fold");
    t.eq(sweep(L.tokens), [[], [], ["5"], ["[object", "object]"], []], "hostile tokens");
    t.eq(sweep(L.printable), ["", "", "", "", ""], "hostile printable");
    t.eq([sweep(L.append), sweep(L.append, "a")],
        [["", "", "5", "[object Object]", ""], ["a", "a", "5a", "[object Object]a", "a"]],
        "hostile append");
    t.eq(sweep(L.backspace), ["", "", "", "[object Object", ""], "hostile backspace");
    t.eq([sweep(L.score), sweep(L.score, ["a"])], [[1, 1, 1, 1, 1], [0, 0, 0, 0, 0]],
        "hostile score");
    t.eq([sweep(L.match), sweep(L.match, "x")],
        [[empty(false), empty(false), empty(true), empty(true), empty(false)],
            [empty(true), empty(true), empty(true), empty(true), empty(true)]],
        "hostile match");
    t.eq([sweep(L.matchGroups), sweep(L.matchGroups, "x")],
        [[empty(false), empty(false), empty(true), empty(true), empty(false)],
            [empty(true), empty(true), empty(true), empty(true), empty(true)]],
        "hostile matchGroups");
}

if (typeof module !== "undefined" && module.exports) {
    module.exports = { run: run };
}
