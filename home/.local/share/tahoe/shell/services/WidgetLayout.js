// WidgetLayout.js - pure placement engine for the desktop widgets.
//
// Plain ES5 with no imports and no host APIs, so the same file loads from QML
// (import "WidgetLayout.js" as WidgetLayout) and from Node (vm.runInContext).
// Nothing in here mutates what it is given or keeps state between calls.
//
//   sizeOf(size)                                   -> { w, h }
//   project(source, width, height)                 -> view: the visible widgets
//   place(view, size, x, y, width, height, skipId) -> { x, y } | null
//   move(view, ids, anchorId, x, y, width, height) -> moved copies | null
//
// Model. The stage is [0, width] x [0, height]. Rectangles that travel together
// (a widget, a group, a selection) form a rigid "body"; everything else is an
// obstacle. settle() answers the one question all entry points share: which
// admissible position is nearest to a target? Admissible positions lie on snap
// lines: an 8 px grid, thinned out around guides (stage edges, neighbour edges,
// exact GAP contact) so the guides act as soft magnets. The lines never depend
// on the target, which makes settle() a projection onto a fixed set: feeding an
// answer back in returns that same answer (preview == commit).

var CELL = 153;     // one widget cell, px
var GAP = 14;       // spacing kept between neighbours, px
var SNAP = 8;       // free-placement grid, px
var LIMIT = 1e6;    // sane coordinate range; keeps squared distances exact

function sizeOf(size) {
    var wide = CELL * 2 + GAP;
    if (size === "m") return { w: wide, h: CELL };
    if (size === "l") return { w: wide, h: wide };
    return { w: CELL, h: CELL };
}

// ---- Small helpers ---------------------------------------------------------

// Any stored or pointer coordinate as a finite integer (NaN -> 0, never -0).
function toInt(v) {
    var n = Math.round(Number(v));
    if (n !== n) return 0;
    return Math.max(-LIMIT, Math.min(LIMIT, n)) || 0;
}

// A stage dimension as a whole number of pixels; 0 means "no stage".
function extent(v) {
    var n = Math.floor(Number(v));
    return n > 0 ? Math.min(n, LIMIT) : 0;
}

// Lookup key of a usable id (a non-empty string or a finite number), else "".
// Typed, so 7 and "7" stay different widgets and no id can shadow another.
function keyOf(id) {
    if (typeof id === "string") return id === "" ? "" : "s" + id;
    return typeof id === "number" && isFinite(id) ? "n" + id : "";
}

function rectOf(widget) {
    var d = sizeOf(widget.size);
    return { x: toInt(widget.x), y: toInt(widget.y), w: d.w, h: d.h };
}

// Strict overlap: rectangles that merely touch do not overlap.
function overlaps(a, b) {
    return a.x < b.x + b.w && b.x < a.x + a.w && a.y < b.y + b.h && b.y < a.y + a.h;
}

// v pulled into [0, room - size]; 0 when the thing is larger than the room.
function onto(v, size, room) {
    return Math.max(0, Math.min(v, room - size));
}

function movedTo(widget, x, y) {
    var copy = {}, key;
    for (key in widget) {
        if (Object.prototype.hasOwnProperty.call(widget, key)) copy[key] = widget[key];
    }
    copy.x = x;
    copy.y = y;
    return copy;
}

function ascending(a, b) { return a - b; }

function byLeftEdge(a, b) { return a.x0 - b.x0; }

// Index of the first line >= v (lines.length when there is none).
function lowerBound(lines, v) {
    var lo = 0, hi = lines.length, mid;
    while (lo < hi) {
        mid = (lo + hi) >> 1;
        if (lines[mid] < v) lo = mid + 1;
        else hi = mid;
    }
    return lo;
}

// ---- Snap lines ------------------------------------------------------------

// The values inside [min, max], ascending and without repeats. Sorts `values`.
function within(values, min, max) {
    var out = [], i, v;
    values.sort(ascending);
    for (i = 0; i < values.length; i++) {
        v = values[i];
        if (v >= min && v <= max && v !== out[out.length - 1]) out.push(v);
    }
    return out;
}

// Ascending union of `marks` and every value of `fill` that has no mark closer
// than SNAP. Both ascending; marks without repeats.
function weave(marks, fill) {
    var out = [], k = 0, i, v;
    for (i = 0; i < fill.length; i++) {
        v = fill[i];
        while (k < marks.length && marks[k] < v) out.push(marks[k++]);
        if (k > 0 && v - marks[k - 1] < SNAP) continue;
        if (k < marks.length && marks[k] - v < SNAP) continue;
        if (v !== out[out.length - 1]) out.push(v);
    }
    while (k < marks.length) out.push(marks[k++]);
    return out;
}

// Snap lines of one axis inside [min, max], ascending. `hard` guides (stage
// edges, exact GAP contact, home) always survive: reaching every free slot
// rests on them. `soft` guides (edge alignment) give way to a hard guide closer
// than SNAP, and the SNAP grid gives way to any surviving guide. That thinning
// is what turns guides into magnets and keeps an "almost GAP" spacing from
// ever being offered next to a neighbour.
function snapLines(min, max, hard, soft) {
    var grid = [], g;
    for (g = Math.ceil(min / SNAP) * SNAP || 0; g <= max; g += SNAP) grid.push(g);
    var lines = weave(weave(within(hard, min, max), within(soft, min, max)), grid);
    // Two magnets can suppress adjacent grid points. Keep a stable midpoint
    // when that would otherwise let one pixel of motion jump over two cells.
    var result = [];
    for (var i = 0; i < lines.length; i++) {
        if (i && lines[i] - lines[i - 1] > 2 * SNAP)
            result.push(Math.floor((lines[i] + lines[i - 1]) / 2));
        result.push(lines[i]);
    }
    return result;
}

// ---- Core: nearest admissible position of a rigid body ----------------------

// True when the body, anchored at (x, y), overlaps no obstacle.
function isClear(body, obstacles, x, y) {
    var i, j, b, o, bx, by;
    for (i = 0; i < body.length; i++) {
        b = body[i];
        bx = x + b.x;
        by = y + b.y;
        for (j = 0; j < obstacles.length; j++) {
            o = obstacles[j];
            if (bx < o.x + o.w && o.x < bx + b.w && by < o.y + o.h && o.y < by + b.h) return false;
        }
    }
    return true;
}

// body:      rects whose x/y are offsets from the body's anchor point; body[0]
//            is the lead rect, the one the user holds.
// obstacles: absolute rects (only x, y, w, h are read).
// Returns the anchor position { x, y } nearest to (tx, ty) where every body
// rect is on stage and clear of every obstacle by `gap` horizontally or
// vertically, or null when there is no such position at all.
// `home` (optional { x, y }) is where the body sits now: an unchanged target
// keeps existing legacy spacing, even when it is tighter than GAP.
//
// The body is shrunk to its anchor point by growing every obstacle instead:
// one open "block" per body rect and obstacle. The lattice is then scanned row
// by row outwards from the target. Inside a row the blocks crossing it are
// merged left to right into forbidden spans, and a candidate caught in a span
// slides out to the span's edge - a contact line, hence a snap line, and free.
// Because every block edge is a line, a position is found whenever one exists.
function settle(body, obstacles, tx, ty, width, height, gap, home) {
    var n = body.length, lead = body[0], i, j, b, o, blk;
    if (n === 0) return null;

    var west = Infinity, north = Infinity, east = -Infinity, south = -Infinity;
    for (i = 0; i < n; i++) {
        b = body[i];
        west = Math.min(west, b.x);
        north = Math.min(north, b.y);
        east = Math.max(east, b.x + b.w);
        south = Math.max(south, b.y + b.h);
    }
    var minX = 0 - west, minY = 0 - north, maxX = width - east, maxY = height - south;
    if (minX > maxX || minY > maxY) return null;

    var blocks = [], hardX = [minX, maxX], hardY = [minY, maxY], softX = [], softY = [];
    var x0, x1, y0, y1;
    if (home) {
        hardX.push(home.x);
        hardY.push(home.y);
    }
    for (j = 0; j < obstacles.length; j++) {
        o = obstacles[j];
        // Flush edges with this neighbour: for the lead rect and for the body's
        // bounding box (the same lines when the body is a single rect).
        softX.push(o.x - lead.x, o.x + o.w - lead.x - lead.w, o.x - west, o.x + o.w - east);
        softY.push(o.y - lead.y, o.y + o.h - lead.y - lead.h, o.y - north, o.y + o.h - south);
        for (i = 0; i < n; i++) {
            b = body[i];
            x0 = o.x - gap - b.w - b.x;
            x1 = o.x + o.w + gap - b.x;
            y0 = o.y - gap - b.h - b.y;
            y1 = o.y + o.h + gap - b.y;
            if (x0 >= maxX || x1 <= minX || y0 >= maxY || y1 <= minY) continue;
            blocks.push({ x0: x0, x1: x1, y0: y0, y1: y1 });
            hardX.push(x0, x1);
            hardY.push(y0, y1);
            // Even a tightly packed desktop can keep a normal gutter on one side.
            if (!gap) {
                hardX.push(x0 - GAP, x1 + GAP);
                hardY.push(y0 - GAP, y1 + GAP);
            }
        }
    }
    var xs = snapLines(minX, maxX, hardX, softX), ys = snapLines(minY, maxY, hardY, softY);
    blocks.sort(byLeftEdge);    // equal edges may come in any order: spans are unions

    // Best so far: nearest to the target, then nearest to home, then top-left.
    var bestX = 0, bestY = 0, bestD = -1, bestH = 0;
    function offer(x, y) {
        var d = (x - tx) * (x - tx) + (y - ty) * (y - ty);
        var h = home ? (x - home.x) * (x - home.x) + (y - home.y) * (y - home.y) : 0;
        if (bestD < 0 || d < bestD || (d === bestD && (h < bestH ||
                (h === bestH && (y < bestY || (y === bestY && x < bestX)))))) {
            bestX = x;
            bestY = y;
            bestD = d;
            bestH = h;
        }
    }

    // The lines just left and right of the target (the same line when on one),
    // and the horizontal distance no candidate can avoid when it lies off stage.
    var ir = lowerBound(xs, tx), il = ir < xs.length && xs[ir] === tx ? ir : ir - 1;
    var hasL = il >= 0, hasR = ir < xs.length;
    var xl = hasL ? xs[il] : 0, xr = hasR ? xs[ir] : 0, reach = hasR ? xr : xl;
    var off = Math.max(0, minX - tx, tx - maxX);
    off *= off;

    var lo = lowerBound(ys, ty) - 1, hi = lo + 1, y, dy, left, right, s0, s1;
    while (lo >= 0 || hi < ys.length) {
        // Next row outwards: the nearer of the two frontiers, the upper on a tie.
        if (hi >= ys.length || (lo >= 0 && ty - ys[lo] <= ys[hi] - ty)) y = ys[lo--];
        else y = ys[hi++];
        dy = y - ty;
        if (bestD >= 0 && dy * dy + off > bestD) break;     // rows only get farther

        left = xl;
        right = xr;
        s0 = s1 = -Infinity;                                // forbidden span (s0, s1)
        for (i = 0; i < blocks.length; i++) {
            blk = blocks[i];
            if (blk.x0 >= s1 && blk.x0 >= reach) break;     // the rest lies right of both
            if (blk.y0 >= y || blk.y1 <= y) continue;
            if (blk.x0 >= s1) {                             // touching is not merging:
                s0 = blk.x0;                                // the shared edge stays free
                s1 = blk.x1;
            } else if (blk.x1 > s1) {
                s1 = blk.x1;
            }
            if (hasL && s0 < xl && xl < s1) left = s0;
            if (hasR && s0 < xr && xr < s1) right = s1;
        }
        if (hasL && left >= minX) offer(left, y);
        if (hasR && right <= maxX) offer(right, y);
    }
    // An isolated old position must never suppress the compact search on
    // a full stage. It may compete only once this pass has a candidate.
    if (bestD < 0) return null;
    if (home && home.x === tx && home.y === ty && home.x >= minX && home.x <= maxX && home.y >= minY && home.y <= maxY &&
            isClear(body, obstacles, home.x, home.y)) offer(home.x, home.y);

    // A distant row may supply an alignment line only a few pixels away
    // from a real neighbour's edge. Prefer the local contact. Only pull
    // towards the nearest boundary on the current row/column, never past
    // it. Recheck the first axis after a corner changes rows.
    if (gap && !(home && bestX === home.x && bestY === home.y)) {
        bestX = nearContact(blocks, bestX, bestY, minX, maxX, false);
        var adjustedY = nearContact(blocks, bestY, bestX, minY, maxY, true);
        if (adjustedY !== bestY) {
            bestY = adjustedY;
            bestX = nearContact(blocks, bestX, bestY, minX, maxX, false);
        }
    }
    return { x: bestX, y: bestY };
}

function nearContact(blocks, at, across, min, max, vertical) {
    if (at === min || at === max) return at;
    var distance = SNAP, result = at;
    for (var i = 0; i < blocks.length; i++) {
        var b = blocks[i], low = vertical ? b.x0 : b.y0, high = vertical ? b.x1 : b.y1;
        if (across <= low || across >= high) continue;
        var start = vertical ? b.y0 : b.x0, end = vertical ? b.y1 : b.x1;
        var edge = at <= start ? start : end;
        var delta = Math.abs(edge - at);
        if (!delta) return at;
        if (edge < min || edge > max || delta >= distance) continue;
        distance = delta;
        // An obstacle near a corner can bound the free interval, but is
        // only a magnet when the two actual rectangles face one another.
        result = across > low + GAP && across < high - GAP ? edge : at;
    }
    return result;
}

// Prefer GAP spacing; settle for merely not overlapping before giving up.
// Whether the first attempt succeeds does not depend on the target either.
function fit(body, obstacles, tx, ty, width, height, home) {
    return settle(body, obstacles, tx, ty, width, height, GAP, home) ||
           settle(body, obstacles, tx, ty, width, height, 0, home);
}

// ---- project: stored layout -> what the current stage can show -------------

function pin(item, x, y, placed) {
    item.px = x;
    item.py = y;
    item.shown = true;
    placed.push({ x: x, y: y, w: item.w, h: item.h });
}

// Takes the items' stored geometry shifted by (dx, dy) if all of it is on stage
// and unclaimed. No spacing is asked for: this is the user's own layout.
function claim(items, dx, dy, placed, width, height) {
    var i, j, a, p, x, y;
    for (i = 0; i < items.length; i++) {
        a = items[i];
        x = a.x + dx;
        y = a.y + dy;
        if (x < 0 || y < 0 || x + a.w > width || y + a.h > height) return false;
        for (j = 0; j < placed.length; j++) {
            p = placed[j];
            if (x < p.x + p.w && p.x < x + a.w && y < p.y + p.h && p.y < y + a.h) return false;
        }
    }
    for (i = 0; i < items.length; i++) pin(items[i], items[i].x + dx, items[i].y + dy, placed);
    return true;
}

// Puts items down as one rigid body (body[i] belongs to items[i]) as near as
// possible to (x, y), the wanted top-left of the body, pulled onto the stage.
function drop(items, body, x, y, placed, width, height) {
    var bw = 0, bh = 0, i, p;
    for (i = 0; i < body.length; i++) {
        bw = Math.max(bw, body[i].x + body[i].w);
        bh = Math.max(bh, body[i].y + body[i].h);
    }
    p = fit(body, placed, onto(x, bw, width), onto(y, bh, height), width, height, null);
    if (!p) return false;
    for (i = 0; i < items.length; i++) pin(items[i], p.x + body[i].x, p.y + body[i].y, placed);
    return true;
}

// A unit's bounding box, the shift that pulls it straight back on stage, its
// members' rows (cell pitch bands, so a few px of misalignment do not reorder
// a row) and whether its members overlap each other.
function frame(unit, width, height) {
    var items = unit.items, x = Infinity, y = Infinity, right = -Infinity, bottom = -Infinity;
    var i, j, a;
    for (i = 0; i < items.length; i++) {
        a = items[i];
        x = Math.min(x, a.x);
        y = Math.min(y, a.y);
        right = Math.max(right, a.x + a.w);
        bottom = Math.max(bottom, a.y + a.h);
        for (j = 0; j < i; j++) if (overlaps(a, items[j])) unit.tangled = true;
    }
    for (i = 0; i < items.length; i++) items[i].row = Math.round((items[i].y - y) / (CELL + GAP));
    unit.x = x;
    unit.y = y;
    unit.w = right - x;
    unit.h = bottom - y;
    unit.dx = onto(x, unit.w, width) - x;
    unit.dy = onto(y, unit.h, height) - y;
}

function readingOrder(a, b) {
    return a.row - b.row || a.x - b.x || a.y - b.y || a.index - b.index;
}

// Rows of items, left to right, GAP apart, wrapped at `span`.
function shelve(items, span) {
    var body = [], x = 0, y = 0, tall = 0, i, item;
    for (i = 0; i < items.length; i++) {
        item = items[i];
        if (x > 0 && x + item.w > span) {
            x = 0;
            y += tall + GAP;
            tall = 0;
        }
        body.push({ x: x, y: y, w: item.w, h: item.h });
        x += item.w + GAP;
        tall = Math.max(tall, item.h);
    }
    return body;
}

// Finds room for a unit that could not stay. In order of preference: the unit
// as it is, moved rigidly; a group rewrapped in reading order (within its own
// width first, then across the stage); and finally each member on its own -
// first those whose own spot is free, then the rest - so a member without room
// never takes the others with it. `group` itself is never touched.
function relocate(unit, placed, width, height) {
    var items = unit.items, body = [], rest = [], spans, order, i, a;
    if (!unit.tangled) {
        for (i = 0; i < items.length; i++) {
            a = items[i];
            body.push({ x: a.x - unit.x, y: a.y - unit.y, w: a.w, h: a.h });
        }
        if (drop(items, body, unit.x, unit.y, placed, width, height)) return;
    }
    if (items.length === 1) return;

    order = items.slice().sort(readingOrder);
    spans = [Math.min(unit.w, width), width];
    for (i = 0; i < spans.length; i++) {
        if (i > 0 && spans[i] === spans[i - 1]) break;
        if (drop(order, shelve(order, spans[i]), unit.x, unit.y, placed, width, height)) return;
    }

    for (i = 0; i < items.length; i++) {
        a = items[i];
        if (!claim([a], onto(a.x, a.w, width) - a.x, onto(a.y, a.h, height) - a.y,
                   placed, width, height)) rest.push(a);
    }
    for (i = 0; i < rest.length; i++) {
        a = rest[i];
        drop([a], [{ x: 0, y: 0, w: a.w, h: a.h }], a.x, a.y, placed, width, height);
    }
}

// Units (a group, or a lone widget) are settled class by class, locked before
// unlocked, and inside a class in three steps, each in source order:
//   0. units whose stored geometry is on stage and unclaimed keep it;
//   1. units sticking out slide straight back in if that spot is unclaimed
//      (a slightly smaller stage shifts a column instead of scattering it);
//   2. the rest are relocated to the nearest room, see relocate().
// Worth knowing:
//   - locked widgets never depend on unlocked ones;
//   - a spot that was free in one view (a committed place() or move() result)
//     is kept by the next projection, so commits never bounce;
//   - nothing is written back: on a larger stage the stored layout returns.
function project(source, width, height) {
    var W = extent(width), H = extent(height), out = [];
    if (!W || !H || !source || typeof source !== "object") return out;

    var items = [], units = [], groups = Object.create(null), seen = Object.create(null);
    var i, w, key, item, unit, name, pass;
    for (i = 0; i < source.length; i++) {
        w = source[i];
        key = w && typeof w === "object" ? keyOf(w.id) : "";
        if (key === "" || seen[key]) continue;      // unusable or repeated id
        seen[key] = true;
        item = rectOf(w);
        if (item.w > W || item.h > H) continue;     // can never be shown here
        item.widget = w;
        item.index = items.length;
        item.shown = false;
        items.push(item);

        name = typeof w.group === "string" && w.group !== "" ? w.group : null;
        unit = name === null ? null : groups[name];
        if (!unit) {
            unit = { items: [], locked: false, settled: false, tangled: false };
            units.push(unit);
            if (name !== null) groups[name] = unit;
        }
        unit.items.push(item);
        if (w.locked) unit.locked = true;
    }
    for (i = 0; i < units.length; i++) frame(units[i], W, H);

    var placed = [];
    for (pass = 0; pass < 6; pass++) {
        for (i = 0; i < units.length; i++) {
            unit = units[i];
            if (unit.settled || unit.locked !== (pass < 3)) continue;
            if (pass % 3 === 2) {
                relocate(unit, placed, W, H);
                unit.settled = true;
            } else if (!unit.tangled && (pass % 3 === 0) === (unit.dx === 0 && unit.dy === 0)) {
                unit.settled = claim(unit.items, unit.dx, unit.dy, placed, W, H);
            }
        }
    }

    for (i = 0; i < items.length; i++) {
        item = items[i];
        if (!item.shown) continue;
        w = item.widget;
        out.push(w.x === item.px && w.y === item.py ? w : movedTo(w, item.px, item.py));
    }
    return out;
}

// ---- place / move: pointer-driven queries against a view --------------------

// Nearest valid top-left for a widget of `size` wanted at (x, y): a new widget,
// or with skipId an existing one being resized or dragged (it is ignored as an
// obstacle and its current spot stays available to it).
function place(view, size, x, y, width, height, skipId) {
    var W = extent(width), H = extent(height);
    if (!W || !H) return null;

    var d = sizeOf(size), skip = keyOf(skipId), obstacles = [], home = null, i, w;
    for (i = 0; view && i < view.length; i++) {
        w = view[i];
        if (!w) continue;
        if (skip !== "" && !home && keyOf(w.id) === skip) home = { x: toInt(w.x), y: toInt(w.y) };
        else obstacles.push(rectOf(w));
    }
    // Resize preserves the current origin if possible. A new target is
    // evaluated as free placement, with the old rectangle removed.
    if (home && (home.x !== toInt(x) || home.y !== toInt(y))) home = null;
    return fit([{ x: 0, y: 0, w: d.w, h: d.h }], obstacles, toInt(x), toInt(y), W, H, home);
}

// One rigid translation for the selected widgets that brings the anchor widget
// as close as possible to (targetX, targetY). Returns copies of exactly the
// moved widgets (view order, only x/y differ) to preview and then commit as
// they are, or null when the selection cannot move: no anchor, or something
// selected is locked. Reject hidden members to keep groups intact.
function move(view, ids, anchorId, targetX, targetY, width, height) {
    var W = extent(width), H = extent(height), anchorKey = keyOf(anchorId);
    if (!W || !H || !view || !ids || typeof ids !== "object" || anchorKey === "") return null;

    var wanted = Object.create(null), taken = Object.create(null);
    var moving = [], rects = [], obstacles = [], lead = -1, i, w, key;
    for (i = 0; i < ids.length; i++) {
        key = keyOf(ids[i]);
        if (key === "") return null;
        wanted[key] = true;
    }
    if (!wanted[anchorKey]) return null;
    for (i = 0; i < view.length; i++) {
        w = view[i];
        if (!w) continue;
        key = keyOf(w.id);
        if (key !== "" && wanted[key] && !taken[key]) {
            if (w.locked) return null;
            taken[key] = true;
            if (key === anchorKey) lead = moving.length;
            moving.push(w);
            rects.push(rectOf(w));
        } else {
            obstacles.push(rectOf(w));
        }
    }
    if (lead < 0 || moving.length !== Object.keys(wanted).length) return null;

    var home = rects[lead], body = [{ x: 0, y: 0, w: home.w, h: home.h }], out = [], r, p;
    for (i = 0; i < rects.length; i++) {
        r = rects[i];
        if (i !== lead) body.push({ x: r.x - home.x, y: r.y - home.y, w: r.w, h: r.h });
    }
    p = fit(body, obstacles, toInt(targetX), toInt(targetY), W, H, { x: home.x, y: home.y });
    if (!p) return null;
    for (i = 0; i < moving.length; i++) {
        out.push(movedTo(moving[i], rects[i].x + p.x - home.x, rects[i].y + p.y - home.y));
    }
    return out;
}
