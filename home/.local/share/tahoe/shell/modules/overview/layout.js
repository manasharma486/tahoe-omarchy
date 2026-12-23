// SPDX-License-Identifier: GPL-3.0-or-later
// Geometry of the window overview: a justified grid of thumbnail rows that
// keeps every window's aspect ratio, arrow-key navigation over that grid and
// the budget of live thumbnails. Stateless and pure; junk arguments never
// throw, they give the documented safe default.
.pragma library

// True for a real, finite number. Never coerces, so junk cannot throw.
function _isNumber(value) {
    return typeof value === "number" && isFinite(value);
}

// `value` when it is a finite number, else `fallback`.
function _num(value, fallback) {
    if (_isNumber(value)) {
        return value;
    }
    return fallback;
}

// True for a non-null object (arrays included).
function _isObject(value) {
    return typeof value === "object" && value !== null;
}

// True for an integer index into a list of `count` items.
function _isIndex(value, count) {
    return _isNumber(value) && Math.floor(value) === value && value >= 0 && value < count;
}

// One aspect ratio made usable: junk, zero and negatives count as 16:10.
function _aspect(value) {
    if (_isNumber(value) && value > 0) {
        return value;
    }
    return 1.6;
}

// True when `cell` has a usable vertical extent.
function _hasSpan(cell) {
    return _isObject(cell) && _isNumber(cell.y) && _isNumber(cell.height);
}

// True when `cell` knows its row and its horizontal extent.
function _isPlaced(cell) {
    return _isObject(cell) && _isNumber(cell.x) && _isNumber(cell.width) && _isNumber(cell.row);
}

// The row height at which the fullest row of `parts` exactly spans `width`.
function _byWidth(values, parts, width, gap) {
    var lowest = 0;
    var sum;
    var height;
    var i;
    var j;
    for (i = 0; i < parts.length; i++) {
        sum = 0;
        for (j = 0; j < parts[i].length; j++) {
            sum += values[parts[i][j]];
        }
        height = (width - gap * (parts[i].length - 1)) / sum;
        if (i === 0 || height < lowest) {
            lowest = height;
        }
    }
    return lowest;
}

// Integer widths shrunk proportionally (floor, never below 1) until they fit
// into `room`. Returns a new array.
function _shrink(widths, room) {
    var out = widths.slice(0);
    var changed = true;
    var pass;
    var sum;
    var next;
    var i;
    for (pass = 0; pass < 16 && changed; pass++) {
        sum = 0;
        for (i = 0; i < out.length; i++) {
            sum += out[i];
        }
        changed = false;
        if (sum > room) {
            for (i = 0; i < out.length; i++) {
                next = Math.max(1, Math.floor(out[i] * room / sum));
                if (next !== out[i]) {
                    out[i] = next;
                    changed = true;
                }
            }
        }
    }
    return out;
}

// The result of grid() when there is nothing to lay out.
function _emptyGrid() {
    return { cells: [], rows: [], rowHeight: 0, contentHeight: 0, overflow: false };
}

// value limited to [low, high]; a non-finite value gives low. Junk bounds
// collapse to low (0 when low itself is junk), so the result is never NaN.
function clamp(value, low, high) {
    var lo = (typeof low === "number" && !isNaN(low)) ? low : 0;
    var hi = (typeof high === "number" && !isNaN(high)) ? high : lo;
    if (!_isNumber(value) || hi < lo) {
        return lo;
    }
    if (value < lo) {
        return lo;
    }
    if (value > hi) {
        return hi;
    }
    return value;
}

// Splits items 0..n-1, in order, into clamp(round(rows), 1, n) contiguous
// non-empty rows of indices with aspect sums as even as one greedy pass gives:
// row k closes where the running sum is nearest to (k + 1) * total / rows.
function partition(aspects, rows) {
    var result = [];
    var values = [];
    var total = 0;
    var sum = 0;
    var start = 0;
    var n;
    var r;
    var k;
    var i;
    var end;
    var lastEnd;
    var target;
    var next;
    var row;
    if (!Array.isArray(aspects) || aspects.length === 0) {
        return result;
    }
    n = aspects.length;
    for (i = 0; i < n; i++) {
        values.push(_aspect(aspects[i]));
        total += values[i];
    }
    r = clamp(Math.round(_num(rows, 1)), 1, n);
    for (k = 0; k < r; k++) {
        end = n - 1;
        if (k < r - 1) {
            // Not the last row: leave at least one item for every later row.
            target = (k + 1) * total / r;
            lastEnd = n - r + k;
            end = start;
            sum += values[end];
            while (end < lastEnd) {
                next = sum + values[end + 1];
                if (Math.abs(next - target) < Math.abs(sum - target)) {
                    end += 1;
                    sum = next;
                } else {
                    break;
                }
            }
        }
        row = [];
        for (i = start; i <= end; i++) {
            row.push(i);
        }
        result.push(row);
        start = end + 1;
    }
    return result;
}

// Lays thumbnails (aspect = width / height of each window) out in an area of
// width x height pixels: rows of one common height, every row centred.
// options: gap 24, rowGap 24, caption 40 (whole pixels, never negative),
// minRowHeight 110, maxRowHeight 440, top false. Returns
// { cells, rows, rowHeight, contentHeight, overflow } with cells[i] =
// { x, y, width, height, thumbHeight, row, column }, all integers.
function grid(aspects, width, height, options) {
    var opts = _isObject(options) ? options : {};
    var gap = Math.round(Math.max(0, _num(opts.gap, 24)));
    var rowGap = Math.round(Math.max(0, _num(opts.rowGap, 24)));
    var caption = Math.round(Math.max(0, _num(opts.caption, 40)));
    var maxRow = Math.max(1, _num(opts.maxRowHeight, 440));
    var minRow = Math.min(maxRow, Math.max(1, _num(opts.minRowHeight, 110)));
    var values = [];
    var cells = [];
    var best = null;
    var bestHeight = 0;
    var offset = 0;
    var fits;
    var parts;
    var widths;
    var rowHeight;
    var rowWidth;
    var contentHeight;
    var overflow;
    var h;
    var n;
    var r;
    var i;
    var j;
    var x;
    var y;
    if (!Array.isArray(aspects) || aspects.length === 0 || !(_num(width, 0) > 0) || !(_num(height, 0) > 0)) {
        return _emptyGrid();
    }
    n = aspects.length;
    for (i = 0; i < n; i++) {
        values.push(clamp(_aspect(aspects[i]), 0.4, 3.2));
    }

    // The row count that gives the tallest thumbnails which still fit; the
    // strict comparison keeps the smaller count on ties.
    for (r = 1; r <= n && r <= 16; r++) {
        parts = partition(values, r);
        h = Math.min(_byWidth(values, parts, width, gap), (height - rowGap * (r - 1)) / r - caption, maxRow);
        if (best === null || h > bestHeight) {
            best = parts;
            bestHeight = h;
        }
    }
    fits = bestHeight >= minRow;

    // Too many windows for the area: the fewest rows that keep the minimum
    // height, and the content scrolls. When even one window per row is too
    // wide for that, one per row at a reduced height.
    if (!fits) {
        best = partition(values, n);
        bestHeight = _byWidth(values, best, width, gap);
        if (bestHeight >= minRow) {
            for (r = 1; r < n; r++) {
                parts = partition(values, r);
                h = _byWidth(values, parts, width, gap);
                if (h >= minRow) {
                    best = parts;
                    bestHeight = h;
                    break;
                }
            }
        } else {
            bestHeight = Math.max(24, Math.min(minRow, bestHeight));
        }
    }

    rowHeight = Math.max(1, Math.floor(Math.min(bestHeight, maxRow)));
    contentHeight = best.length * (rowHeight + caption) + (best.length - 1) * rowGap;
    if (fits && contentHeight > height && rowHeight > 1) {
        // Floating-point noise only: a grid that fits never overflows.
        rowHeight -= 1;
        contentHeight -= best.length;
    }
    overflow = contentHeight > height;
    if (!overflow && opts.top !== true) {
        offset = Math.floor((height - contentHeight) / 2);
    }

    for (i = 0; i < best.length; i++) {
        widths = [];
        for (j = 0; j < best[i].length; j++) {
            widths.push(Math.max(1, Math.round(values[best[i][j]] * rowHeight)));
        }
        widths = _shrink(widths, width - gap * (widths.length - 1));
        rowWidth = gap * (widths.length - 1);
        for (j = 0; j < widths.length; j++) {
            rowWidth += widths[j];
        }
        x = Math.max(0, Math.round((width - rowWidth) / 2));
        y = offset + i * (rowHeight + caption + rowGap);
        for (j = 0; j < widths.length; j++) {
            cells.push({
                x: x,
                y: y,
                width: widths[j],
                height: rowHeight + caption,
                thumbHeight: rowHeight,
                row: i,
                column: j
            });
            x += widths[j] + gap;
        }
    }
    return { cells: cells, rows: best, rowHeight: rowHeight, contentHeight: contentHeight, overflow: overflow };
}

// Arrow-key navigation over a result of grid(): the index reached from `index`
// going "left", "right" (reading order), "up" or "down" (nearest horizontal
// centre in the adjacent row, lower index on ties); -1 when there is none.
function neighbor(layout, index, direction) {
    var best = -1;
    var bestDistance = 0;
    var cells;
    var current;
    var candidate;
    var centre;
    var wanted;
    var distance;
    var i;
    if (!_isObject(layout) || !Array.isArray(layout.cells)) {
        return -1;
    }
    cells = layout.cells;
    if (!_isIndex(index, cells.length)) {
        return -1;
    }
    if (direction === "left") {
        return index - 1;
    }
    if (direction === "right") {
        return index + 1 < cells.length ? index + 1 : -1;
    }
    if (direction !== "up" && direction !== "down") {
        return -1;
    }
    current = cells[index];
    if (!_isPlaced(current)) {
        return -1;
    }
    wanted = current.row + (direction === "up" ? -1 : 1);
    centre = current.x + current.width / 2;
    for (i = 0; i < cells.length; i++) {
        candidate = cells[i];
        if (_isPlaced(candidate) && candidate.row === wanted) {
            distance = Math.abs(candidate.x + candidate.width / 2 - centre);
            if (best === -1 || distance < bestDistance) {
                best = i;
                bestDistance = distance;
            }
        }
    }
    return best;
}

// The scroll offset that shows `cell` completely with `margin` pixels around
// it, moving as little as possible; always within
// [0, max(0, contentHeight - viewHeight)].
function scrollFor(cell, contentY, viewHeight, contentHeight, margin) {
    var view = Math.max(0, _num(viewHeight, 0));
    var limit = Math.max(0, _num(contentHeight, 0) - view);
    var pad = _num(margin, 0);
    var current = _num(contentY, 0);
    var target = current;
    if (_hasSpan(cell)) {
        if (cell.y - pad < current) {
            target = cell.y - pad;
        } else if (cell.y + cell.height + pad > current + view) {
            target = cell.y + cell.height + pad - view;
        }
    }
    return clamp(target, 0, limit);
}

// Which cells may hold a live thumbnail: one entry per cell, a rank 0, 1, 2...
// for at most `limit` cells that touch the view (plus a quarter of the view
// above and below), -1 for the others. An eligible `preferred` index that got
// no rank takes the last one.
function budget(cells, contentY, viewHeight, limit, preferred) {
    var ranks = [];
    var eligible = [];
    var given = 0;
    var last = -1;
    var view;
    var low;
    var high;
    var cell;
    var i;
    if (!Array.isArray(cells)) {
        return ranks;
    }
    for (i = 0; i < cells.length; i++) {
        ranks.push(-1);
    }
    if (!_isNumber(limit) || Math.floor(limit) !== limit || limit < 1) {
        return ranks;
    }
    view = Math.max(0, _num(viewHeight, 0));
    low = _num(contentY, 0) - view * 0.25;
    high = _num(contentY, 0) + view * 1.25;
    for (i = 0; i < cells.length; i++) {
        cell = cells[i];
        eligible.push(_hasSpan(cell) && cell.y + cell.height >= low && cell.y <= high);
        if (eligible[i] && given < limit) {
            ranks[i] = given;
            given += 1;
            last = i;
        }
    }
    if (_isIndex(preferred, cells.length) && eligible[preferred] && ranks[preferred] === -1 && last !== -1) {
        ranks[last] = -1;
        ranks[preferred] = limit - 1;
    }
    return ranks;
}

// Sizes `count` equal tiles for a horizontal strip `available` pixels wide in
// which `extra` pixels are taken by other fixed things.
// options: min 96, max 168, gap 12. Returns { width, total, overflow }.
function fitTiles(count, extra, available, options) {
    var opts = _isObject(options) ? options : {};
    var gap = Math.max(0, _num(opts.gap, 12));
    var smallest = Math.max(1, _num(opts.min, 96));
    var largest = Math.max(smallest, _num(opts.max, 168));
    var fixed = _num(extra, 0);
    var room = _num(available, 0);
    var n = Math.floor(_num(count, 0));
    var width = largest;
    var total = fixed;
    if (n >= 1) {
        width = clamp(Math.floor((room - fixed - gap * (n - 1)) / n), smallest, largest);
        total = n * width + gap * (n - 1) + fixed;
    }
    return { width: width, total: total, overflow: total > room };
}

if (typeof module !== "undefined" && module.exports) {
    module.exports = {
        clamp: clamp,
        partition: partition,
        grid: grid,
        neighbor: neighbor,
        scrollFor: scrollFor,
        budget: budget,
        fitTiles: fitTiles
    };
}
