// SPDX-License-Identifier: GPL-3.0-or-later
// Cases for layout.js. run(L, t) gets the library and the tester (t.group,
// t.eq, t.ok, t.near). Mostly invariants, plus a few values worked out by hand.

function run(L, t) {
    var empty = { cells: [], rows: [], rowHeight: 0, contentHeight: 0, overflow: false };
    var two;
    var card;
    var strip;
    var g4;
    var g13;
    var g60;
    var tall;
    var wide;
    var input;
    var options;

    // `count` windows cycling through 16:9, 4:3, 9:16, 21:9 and 1:1.
    function mixed(count) {
        var shapes = [16 / 9, 4 / 3, 9 / 16, 21 / 9, 1];
        var list = [];
        var i;
        for (i = 0; i < count; i++) {
            list.push(shapes[i % shapes.length]);
        }
        return list;
    }

    // `count` windows of 16:10.
    function equal(count) {
        var list = [];
        var i;
        for (i = 0; i < count; i++) {
            list.push(1.6);
        }
        return list;
    }

    function isInt(value) {
        return typeof value === "number" && isFinite(value) && Math.floor(value) === value;
    }

    function isObject(value) {
        return typeof value === "object" && value !== null;
    }

    function isPositive(value) {
        return typeof value === "number" && isFinite(value) && value > 0;
    }

    // A numeric option, or the default grid() documents.
    function pick(source, key, fallback) {
        if (isObject(source) && typeof source[key] === "number") {
            return source[key];
        }
        return fallback;
    }

    // Every guarantee of grid() for one input: true, or the name of the first
    // one that is broken.
    function check(aspects, width, height, settings) {
        var gap = pick(settings, "gap", 24);
        var rowGap = pick(settings, "rowGap", 24);
        var caption = pick(settings, "caption", 40);
        var maxRow = pick(settings, "maxRowHeight", 440);
        var pinned = isObject(settings) && settings.top === true;
        var g = L.grid(aspects, width, height, settings);
        var seen = 0;
        var top;
        var row;
        var cell;
        var before;
        var first;
        var i;
        var j;
        if (!isObject(g) || !Array.isArray(g.cells) || !Array.isArray(g.rows)) {
            return "shape";
        }
        if (g.cells.length !== aspects.length) {
            return "cells.length";
        }
        if (!isInt(g.rowHeight) || g.rowHeight < 1 || g.rowHeight > maxRow) {
            return "rowHeight";
        }
        if (g.contentHeight !== g.rows.length * (g.rowHeight + caption) + (g.rows.length - 1) * rowGap) {
            return "contentHeight";
        }
        if (g.overflow !== (g.contentHeight > height)) {
            return "overflow";
        }
        top = (g.overflow || pinned) ? 0 : Math.floor((height - g.contentHeight) / 2);
        for (i = 0; i < g.rows.length; i++) {
            row = g.rows[i];
            if (!Array.isArray(row) || row.length === 0) {
                return "empty row";
            }
            for (j = 0; j < row.length; j++) {
                if (row[j] !== seen) {
                    return "row order";
                }
                cell = g.cells[seen];
                if (!isObject(cell) || !isInt(cell.x) || !isInt(cell.y) || !isInt(cell.width) || !isInt(cell.height)) {
                    return "integers";
                }
                if (cell.row !== i || cell.column !== j) {
                    return "row/column";
                }
                if (cell.width < 1 || cell.height !== g.rowHeight + caption || cell.thumbHeight !== g.rowHeight) {
                    return "size";
                }
                if (cell.x < 0 || cell.x + cell.width > width) {
                    return "x bounds";
                }
                if (!g.overflow && cell.y + cell.height > height) {
                    return "bottom";
                }
                if (j > 0) {
                    before = g.cells[seen - 1];
                    if (cell.y !== before.y) {
                        return "row y";
                    }
                    if (cell.x - (before.x + before.width) < gap - 1) {
                        return "gap";
                    }
                } else if (i > 0) {
                    before = g.cells[seen - 1];
                    if (cell.y !== before.y + before.height + rowGap) {
                        return "rowGap";
                    }
                } else if (cell.y !== top) {
                    return "top";
                }
                if (j === row.length - 1) {
                    first = g.cells[seen - j];
                    if (Math.abs(first.x - (width - cell.x - cell.width)) > 1) {
                        return "centred";
                    }
                }
                seen += 1;
            }
        }
        if (seen !== aspects.length) {
            return "coverage";
        }
        return true;
    }

    // check() for 1, 2, 3, 5, 8, 13, 24 and 60 mixed windows in one area.
    function checkCounts(width, height, settings) {
        var counts = [1, 2, 3, 5, 8, 13, 24, 60];
        var verdict;
        var i;
        for (i = 0; i < counts.length; i++) {
            verdict = check(mixed(counts[i]), width, height, settings);
            if (verdict !== true) {
                return "n=" + counts[i] + ": " + verdict;
            }
        }
        return true;
    }

    // How far the worst thumbnail is from aspect * rowHeight, in pixels, beyond
    // the half pixel per cell of its row that rounding may cost.
    function drift(aspects, width, height) {
        var g = L.grid(aspects, width, height);
        var worst = 0;
        var cell;
        var off;
        var i;
        for (i = 0; i < g.cells.length; i++) {
            cell = g.cells[i];
            off = Math.abs(cell.width - aspects[i] * g.rowHeight) - g.rows[cell.row].length / 2;
            if (off > worst) {
                worst = off;
            }
        }
        return worst;
    }

    // The guarantees of partition() for one input: true, or the broken one.
    function partitionHolds(aspects, rows) {
        var parts = L.partition(aspects, rows);
        var want = rows === rows ? Math.min(aspects.length, Math.max(1, Math.round(rows))) : 1;
        var seen = 0;
        var i;
        var j;
        if (!Array.isArray(parts) || parts.length !== want) {
            return "row count";
        }
        for (i = 0; i < parts.length; i++) {
            if (!Array.isArray(parts[i]) || parts[i].length === 0) {
                return "empty row";
            }
            for (j = 0; j < parts[i].length; j++) {
                if (parts[i][j] !== seen) {
                    return "order";
                }
                seen += 1;
            }
        }
        if (seen !== aspects.length) {
            return "coverage";
        }
        return true;
    }

    // partitionHolds() for many (n, rows) pairs.
    function partitionSweep(make) {
        var counts = [1, 2, 3, 5, 8, 13, 24, 60];
        var rows = [-2, 0, 1, 2, 2.5, 3, 4, 7, 16, 59, 60, 61, 500, NaN];
        var verdict;
        var i;
        var j;
        for (i = 0; i < counts.length; i++) {
            for (j = 0; j < rows.length; j++) {
                verdict = partitionHolds(make(counts[i]), rows[j]);
                if (verdict !== true) {
                    return "n=" + counts[i] + " rows=" + rows[j] + ": " + verdict;
                }
            }
        }
        return true;
    }

    // "down" lands one row below and "up" from there returns to the starting
    // row; the last row has nothing below.
    function roundTrip(layout) {
        var count = layout.cells.length;
        var lastRow = layout.rows.length - 1;
        var below;
        var back;
        var i;
        for (i = 0; i < count; i++) {
            below = L.neighbor(layout, i, "down");
            if (layout.cells[i].row === lastRow) {
                if (below !== -1) {
                    return "card " + i + " went below the last row";
                }
            } else {
                if (!isInt(below) || below < 0 || below >= count || layout.cells[below].row !== layout.cells[i].row + 1) {
                    return "card " + i + " did not go one row down";
                }
                back = L.neighbor(layout, below, "up");
                if (!isInt(back) || back < 0 || back >= count || layout.cells[back].row !== layout.cells[i].row) {
                    return "card " + i + " did not come back to its row";
                }
            }
        }
        return true;
    }

    // The number of cards visited going "right" from the first one, -1 when
    // the walk skips a card or never ends.
    function walk(layout) {
        var index = 0;
        var visited = 1;
        var next = L.neighbor(layout, index, "right");
        while (next === index + 1 && visited <= layout.cells.length) {
            index = next;
            visited += 1;
            next = L.neighbor(layout, index, "right");
        }
        return next === -1 ? visited : -1;
    }

    function junk() {
        return [
            undefined, null, NaN, Infinity, -Infinity, 0, -1, 2.5, 800, "", "x", true,
            "left", "right", "up", "down",
            [], [null, "x", NaN, {}],
            [{ x: 0, y: 0, width: 10, height: 10, row: 0, column: 0 }, null, { y: "a" }],
            {}, { cells: 7 }, { cells: [null, 7, "x", {}] },
            { cells: [{ x: 0, y: 0, width: 10, height: 10, row: 0, column: 0 }, null, { x: "a" }] },
            { x: 0, y: 30, width: 10, height: 10, row: 0, column: 0 },
            function () { return 1; }
        ];
    }

    // Calls `call` with every triple of junk values (and two more derived
    // ones): true, or "threw at ..." / "bad result at ...".
    function sweep(call, valid) {
        var values = junk();
        var size = values.length;
        var out;
        var i;
        var j;
        var k;
        for (i = 0; i < size; i++) {
            for (j = 0; j < size; j++) {
                for (k = 0; k < size; k++) {
                    try {
                        out = call(values[i], values[j], values[k], values[(i + j + k) % size], values[(i + 2 * j + 3 * k) % size]);
                    } catch (error) {
                        return "threw at " + i + "," + j + "," + k;
                    }
                    if (valid(out, values[i], values[j], values[k]) !== true) {
                        return "bad result at " + i + "," + j + "," + k;
                    }
                }
            }
        }
        return true;
    }

    // The value of call(), or "threw".
    function safe(call) {
        try {
            return call();
        } catch (error) {
            return "threw";
        }
    }

    function validNumber(out) {
        return typeof out === "number" && out === out;
    }

    function validPartition(out, aspects) {
        var count = Array.isArray(aspects) ? aspects.length : 0;
        if (!Array.isArray(out)) {
            return false;
        }
        return count === 0 ? out.length === 0 : (out.length >= 1 && out.length <= count);
    }

    function validGrid(out, aspects, width, height) {
        var count = (Array.isArray(aspects) && isPositive(width) && isPositive(height)) ? aspects.length : 0;
        return isObject(out) && Array.isArray(out.cells) && out.cells.length === count && Array.isArray(out.rows) && isInt(out.rowHeight) && isInt(out.contentHeight) && typeof out.overflow === "boolean";
    }

    function validIndex(out) {
        return isInt(out) && out >= -1;
    }

    function validScroll(out) {
        return typeof out === "number" && isFinite(out) && out >= 0;
    }

    function validBudget(out, cells) {
        var count = Array.isArray(cells) ? cells.length : 0;
        var i;
        if (!Array.isArray(out) || out.length !== count) {
            return false;
        }
        for (i = 0; i < out.length; i++) {
            if (!isInt(out[i]) || out[i] < -1) {
                return false;
            }
        }
        return true;
    }

    function validTiles(out) {
        return isObject(out) && validNumber(out.width) && validNumber(out.total) && typeof out.overflow === "boolean";
    }

    t.group("clamp");
    t.eq([L.clamp(5, 0, 10), L.clamp(-3, 0, 10), L.clamp(42, 0, 10)], [5, 0, 10], "clamp limits");
    t.eq([L.clamp(NaN, 2, 10), L.clamp(Infinity, 2, 10), L.clamp("7", 2, 10)], [2, 2, 2], "clamp non-finite gives low");

    t.group("partition");
    t.eq([L.partition([], 3), L.partition(null, 2), L.partition("abc", 2)], [[], [], []], "partition nothing");
    t.eq([L.partition([1.6, 1.6, 1.6, 1.6], 2), L.partition([1, 1, 1, 1, 1, 1], 3)], [[[0, 1], [2, 3]], [[0, 1], [2, 3], [4, 5]]], "partition equal items");
    t.eq([L.partition([3, 1, 1, 1], 2), L.partition([1, 1, 1, 3], 2)], [[[0], [1, 2, 3]], [[0, 1, 2], [3]]], "partition heavy ends");
    t.eq(L.partition([1, 1, 1, 9], 3), [[0, 1], [2], [3]], "partition keeps items for later rows");
    t.eq(L.partition(mixed(24), 4), [[0, 1, 2, 3, 4, 5], [6, 7, 8, 9, 10, 11], [12, 13, 14, 15, 16, 17], [18, 19, 20, 21, 22, 23]], "partition mixed 24 in 4");
    t.eq([L.partition([1, 2, 3], 99), L.partition([1, 2, 3], 0), L.partition([1, 2, 3], NaN), L.partition([1, 2, 3], 1.6)], [[[0], [1], [2]], [[0, 1, 2]], [[0, 1, 2]], [[0, 1], [2]]], "partition rows clamped and rounded");
    t.eq(L.partition([NaN, 0, -1, "x"], 2), [[0, 1], [2, 3]], "partition hostile aspects");
    t.eq(partitionSweep(mixed), true, "partition guarantees mixed");
    t.eq(partitionSweep(equal), true, "partition guarantees equal");

    t.group("grid by hand");
    // byWidth 625, byHeight 560, capped by maxRowHeight 440.
    t.eq(L.grid([1.6], 1000, 600), {
        cells: [{ x: 148, y: 60, width: 704, height: 480, thumbHeight: 440, row: 0, column: 0 }],
        rows: [[0]],
        rowHeight: 440,
        contentHeight: 480,
        overflow: false
    }, "grid single window");
    t.eq(L.grid([1.6], 1000, 600, { top: true }).cells[0].y, 0, "grid top option");
    // Two rows of two: byHeight (600 - 24) / 2 - 40 = 248 beats one row (145).
    g4 = L.grid([1.6, 1.6, 1.6, 1.6], 1000, 600);
    t.eq(g4, {
        cells: [
            { x: 91, y: 0, width: 397, height: 288, thumbHeight: 248, row: 0, column: 0 },
            { x: 512, y: 0, width: 397, height: 288, thumbHeight: 248, row: 0, column: 1 },
            { x: 91, y: 312, width: 397, height: 288, thumbHeight: 248, row: 1, column: 0 },
            { x: 512, y: 312, width: 397, height: 288, thumbHeight: 248, row: 1, column: 1 }
        ],
        rows: [[0, 1], [2, 3]],
        rowHeight: 248,
        contentHeight: 600,
        overflow: false
    }, "grid two rows of two");
    t.eq(L.grid([1, 1], 500, 300, { gap: 10, rowGap: 10, caption: 20, minRowHeight: 50, maxRowHeight: 200 }).cells, [
        { x: 45, y: 40, width: 200, height: 220, thumbHeight: 200, row: 0, column: 0 },
        { x: 255, y: 40, width: 200, height: 220, thumbHeight: 200, row: 0, column: 1 }
    ], "grid custom options");
    t.eq(L.grid([1.6, 1.6], 3000, 1200).rows, [[0, 1]], "grid tie keeps fewer rows");
    t.eq([L.grid([10], 1488, 640).cells[0], L.grid([0.05], 1488, 640).cells[0]], [
        { x: 40, y: 80, width: 1408, height: 480, thumbHeight: 440, row: 0, column: 0 },
        { x: 656, y: 80, width: 176, height: 480, thumbHeight: 440, row: 0, column: 0 }
    ], "grid extreme aspects are clamped");
    // 60 / 3.2 = 18.75 is below the 24 pixel floor: the 77 pixel thumbnail is cut to 60.
    t.eq(L.grid([3.2], 60, 400).cells[0], { x: 0, y: 168, width: 60, height: 64, thumbHeight: 24, row: 0, column: 0 }, "grid narrow fallback");
    t.eq([L.grid([], 1000, 600), L.grid("abc", 1000, 600), L.grid([1.6], 0, 600), L.grid([1.6], 1000, NaN), L.grid([1.6], -5, 600), L.grid([1.6], 1000, Infinity)], [empty, empty, empty, empty, empty, empty], "grid nothing to lay out");
    wide = L.grid([16 / 9], 1488, 640);
    t.near(wide.cells[0].width / wide.cells[0].thumbHeight, 16 / 9, 0.002, "grid single keeps 16:9");

    t.group("grid invariants");
    t.eq(check(mixed(1), 1488, 640), true, "grid invariants n=1");
    t.eq(check(mixed(2), 1488, 640), true, "grid invariants n=2");
    t.eq(check(mixed(3), 1488, 640), true, "grid invariants n=3");
    t.eq(check(mixed(5), 1488, 640), true, "grid invariants n=5");
    t.eq(check(mixed(8), 1488, 640), true, "grid invariants n=8");
    t.eq(check(mixed(13), 1488, 640), true, "grid invariants n=13");
    t.eq(check(mixed(24), 1488, 640), true, "grid invariants n=24");
    t.eq(check(mixed(60), 1488, 640), true, "grid invariants n=60");
    t.eq(checkCounts(1200, 500), true, "grid invariants 1200x500");
    t.eq(checkCounts(1100, 440), true, "grid invariants 1100x440");
    t.eq(checkCounts(500, 300), true, "grid invariants 500x300");
    t.eq(checkCounts(1280, 720, { gap: 12, rowGap: 16, caption: 28, minRowHeight: 90, maxRowHeight: 300, top: true }), true, "grid invariants custom options");
    t.eq([check([10], 1488, 640), check([0.05], 1488, 640), check([10], 500, 300), check([0.05], 500, 300)], [true, true, true, true], "grid invariants single extremes");
    t.eq(check([NaN, 0, -1, "x", null, Infinity], 1488, 640), true, "grid invariants hostile aspects");
    t.eq(L.grid([NaN, 0, -1, "x", null, Infinity], 1488, 640).cells, L.grid(equal(6), 1488, 640).cells, "grid hostile aspects count as 1.6");
    t.near(drift(mixed(13), 1488, 640), 0, 1.51, "grid keeps aspects n=13");
    t.near(drift(mixed(60), 1200, 500), 0, 1.51, "grid keeps aspects n=60");

    t.group("grid overflow");
    g13 = L.grid(mixed(13), 1488, 640);
    g60 = L.grid(mixed(60), 1488, 640);
    t.eq([g60.overflow, g60.cells.length, g60.cells[0].y], [true, 60, 0], "grid 60 overflows from the top");
    t.ok(g60.rowHeight >= 110, "grid 60 keeps minRowHeight");
    t.eq(L.grid(mixed(3), 1488, 640).overflow, false, "grid 3 fits");
    // Nothing reaches 110 px without scrolling. One row would be 46 px high,
    // two rows of three give floor((400 - 48) / 3) = 117 px and 338 px of content.
    tall = L.grid([1, 1, 1, 1, 1, 1], 400, 200);
    t.eq([tall.rows, tall.rowHeight, tall.contentHeight, tall.overflow, tall.cells[0], tall.cells[5]], [
        [[0, 1, 2], [3, 4, 5]],
        117,
        338,
        true,
        { x: 1, y: 0, width: 117, height: 157, thumbHeight: 117, row: 0, column: 0 },
        { x: 283, y: 181, width: 117, height: 157, thumbHeight: 117, row: 1, column: 2 }
    ], "grid scrolls with the fewest rows");

    t.group("neighbor");
    // Row 0 centres 50, 170, 290; row 1 centres 110, 230.
    two = {
        cells: [
            { x: 0, y: 0, width: 100, height: 100, row: 0, column: 0 },
            { x: 120, y: 0, width: 100, height: 100, row: 0, column: 1 },
            { x: 240, y: 0, width: 100, height: 100, row: 0, column: 2 },
            { x: 60, y: 120, width: 100, height: 100, row: 1, column: 0 },
            { x: 180, y: 120, width: 100, height: 100, row: 1, column: 1 }
        ],
        rows: [[0, 1, 2], [3, 4]]
    };
    t.eq([L.neighbor(two, 1, "left"), L.neighbor(two, 1, "right"), L.neighbor(two, 0, "left"), L.neighbor(two, 4, "right")], [0, 2, -1, -1], "neighbor left right");
    t.eq([L.neighbor(two, 2, "right"), L.neighbor(two, 3, "left")], [3, 2], "neighbor reading order across rows");
    t.eq([L.neighbor(two, 0, "down"), L.neighbor(two, 2, "down")], [3, 4], "neighbor down nearest centre");
    t.eq([L.neighbor(two, 1, "down"), L.neighbor(two, 3, "up"), L.neighbor(two, 4, "up")], [3, 0, 1], "neighbor ties take lower index");
    t.eq([L.neighbor(two, 1, "up"), L.neighbor(two, 4, "down")], [-1, -1], "neighbor no row beyond");
    t.eq([L.neighbor(g4, 0, "down"), L.neighbor(g4, 1, "down"), L.neighbor(g4, 3, "up"), L.neighbor(g4, 1, "right"), L.neighbor(g4, 2, "left")], [2, 3, 1, 2, 1], "neighbor on grid result");
    t.eq([roundTrip(two), roundTrip(g13), roundTrip(g60)], [true, true, true], "neighbor down then up stays in row");
    t.eq([walk(two), walk(g13), walk(g60)], [5, 13, 60], "neighbor right visits every card");
    t.eq([L.neighbor(null, 0, "left"), L.neighbor({}, 0, "left"), L.neighbor({ cells: [] }, 0, "right"), L.neighbor(two, 1.5, "right"), L.neighbor(two, 5, "left"), L.neighbor(two, -1, "right"), L.neighbor(two, "0", "right"), L.neighbor(two, 0, "sideways")], [-1, -1, -1, -1, -1, -1, -1, -1], "neighbor invalid input");

    t.group("scrollFor");
    card = { x: 0, y: 300, width: 100, height: 150 };
    t.eq(L.scrollFor(card, 400, 500, 2000, 16), 284, "scrollFor card above");
    t.eq(L.scrollFor(card, 0, 400, 2000, 16), 66, "scrollFor card below");
    t.eq(L.scrollFor(card, 100, 500, 2000, 16), 100, "scrollFor card inside");
    t.eq([L.scrollFor({ x: 0, y: 10, width: 100, height: 150 }, 50, 500, 2000, 16), L.scrollFor({ x: 0, y: 1900, width: 100, height: 150 }, 0, 500, 2000, 16), L.scrollFor(card, 40, 500, 300, 16)], [0, 1500, 0], "scrollFor clamped");
    t.eq([L.scrollFor(null, 700, 500, 1000, 16), L.scrollFor({}, -5, 500, 1000, 16), L.scrollFor("card", 120, 500, 1000, 16)], [500, 0, 120], "scrollFor invalid cell");

    t.group("budget");
    strip = [
        { x: 0, y: 0, width: 100, height: 150 },
        { x: 120, y: 0, width: 100, height: 150 },
        { x: 0, y: 200, width: 100, height: 150 },
        { x: 120, y: 200, width: 100, height: 150 },
        { x: 0, y: 400, width: 100, height: 150 },
        { x: 120, y: 400, width: 100, height: 150 },
        { x: 0, y: 2000, width: 100, height: 150 }
    ];
    // View 0..400: the band is -100..500, so only the card at 2000 is out.
    t.eq(L.budget(strip, 0, 400, 10, -1), [0, 1, 2, 3, 4, 5, -1], "budget band");
    t.eq([L.budget(strip, 0, 400, 3, -1), L.budget(strip, 0, 400, 3, 6), L.budget(strip, 0, 400, 3, 1)], [[0, 1, 2, -1, -1, -1, -1], [0, 1, 2, -1, -1, -1, -1], [0, 1, 2, -1, -1, -1, -1]], "budget limit");
    t.eq(L.budget(strip, 0, 400, 3, 5), [0, 1, -1, -1, -1, 2, -1], "budget preferred swap");
    t.eq(L.budget(strip, 1900, 400, 3, 0), [-1, -1, -1, -1, -1, -1, 0], "budget scrolled band");
    t.eq([L.budget(strip, 0, 400, 0, 0), L.budget(strip, 0, 400, 2.5, 0), L.budget(strip, 0, 400, "3", 0), L.budget(null, 0, 400, 3, 0)], [[-1, -1, -1, -1, -1, -1, -1], [-1, -1, -1, -1, -1, -1, -1], [-1, -1, -1, -1, -1, -1, -1], []], "budget bad limit or cells");

    t.group("fitTiles");
    t.eq([L.fitTiles(4, 0, 800), L.fitTiles(5, 100, 700), L.fitTiles(3, 0, 300, { min: 50, max: 80, gap: 10 })], [{ width: 168, total: 708, overflow: false }, { width: 110, total: 698, overflow: false }, { width: 80, total: 260, overflow: false }], "fitTiles fits");
    t.eq(L.fitTiles(10, 0, 500), { width: 96, total: 1068, overflow: true }, "fitTiles clamped to min overflows");
    t.eq([L.fitTiles(0, 40, 500), L.fitTiles(-3, 40, 500), L.fitTiles(NaN, "x", null)], [{ width: 168, total: 40, overflow: false }, { width: 168, total: 40, overflow: false }, { width: 168, total: 0, overflow: false }], "fitTiles count 0");

    t.group("hostile input");
    t.eq(safe(function () {
        return [L.clamp(), L.partition(), L.grid(), L.neighbor(), L.scrollFor(), L.budget(), L.fitTiles()];
    }), [0, [], empty, -1, 0, [], { width: 168, total: 0, overflow: false }], "no arguments give safe defaults");
    t.eq([sweep(L.clamp, validNumber), sweep(L.partition, validPartition)], [true, true], "junk clamp partition");
    t.eq(sweep(L.grid, validGrid), true, "junk grid");
    t.eq([sweep(L.neighbor, validIndex), sweep(L.scrollFor, validScroll), sweep(L.budget, validBudget), sweep(L.fitTiles, validTiles)], [true, true, true, true], "junk neighbor scrollFor budget fitTiles");
    input = [1.6, "x", 2, 0];
    options = { gap: 10, top: true };
    L.partition(input, 2);
    L.grid(input, 800, 600, options);
    L.budget(strip, 0, 400, 3, 5);
    L.neighbor(two, 1, "down");
    t.eq([input, options, strip.length, strip[2], two.cells.length], [[1.6, "x", 2, 0], { gap: 10, top: true }, 7, { x: 0, y: 200, width: 100, height: 150 }, 5], "arguments are not mutated");
}

if (typeof module !== "undefined" && module.exports) {
    module.exports = { run: run };
}
