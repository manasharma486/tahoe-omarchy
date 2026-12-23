'use strict';
// Black-box contract tests for the widget placement engine (services/WidgetLayout.js).
//
//   node tests/test_widget_geometry.js        (TAHOE_LAYOUT_JS=/path/WidgetLayout.js overrides the file)
//
// Zero dependencies, no runner. The engine is evaluated in an EMPTY vm context, so it has to be
// pure. Values created inside that context have foreign prototypes: results are compared field by
// field or through plain()/snapshot(), never handed to assert.deepStrictEqual directly.
//
// Sections: loading - runner - oracle (independent geometry + brute force) - fixtures - checkers -
//           hygiene - sizeOf - project - place - move - performance.

const assert = require('node:assert');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

// ------------------------------------------------------------------------------------ loading
var file = process.env.TAHOE_LAYOUT_JS || path.join(__dirname, '..', 'home', '.local', 'share', 'tahoe', 'shell', 'services', 'WidgetLayout.js');
if (!process.env.TAHOE_LAYOUT_JS && !fs.existsSync(file)) file = path.join(__dirname, '..', 'services', 'WidgetLayout.js');
var src = '';
var loadError = null;
var ctx = vm.createContext({});
try {
  src = fs.readFileSync(file, 'utf8');
  vm.runInContext(src, ctx, { filename: file });
} catch (e) {
  loadError = e;
}

// ------------------------------------------------------------------------------------- runner
const tests = [];
const test = (name, fn) => { tests.push({ name, fn }); };

// JSON text with NaN/Infinity kept visible; used for mutation snapshots and failure messages.
const snapshot = (v) => JSON.stringify(v, (key, n) => (typeof n === 'number' && !Number.isFinite(n) ? String(n) : n));
// Normalises a value coming out of the vm context into plain objects of this realm.
const plain = (v) => (v === undefined ? undefined : JSON.parse(JSON.stringify(v)));

function mulberry32(seed) {
  let a = seed >>> 0;
  return () => {
    a = (a + 0x6D2B79F5) >>> 0;
    let t = a;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}
const int = (rng, lo, hi) => lo + Math.floor(rng() * (hi - lo + 1)); // inclusive bounds
const pick = (rng, list) => list[Math.floor(rng() * list.length)];
const chance = (rng, p) => rng() < p;
const clamp = (v, lo, hi) => Math.max(lo, Math.min(hi, v));

// Runs body(rng, record, i) with a fresh PRNG per iteration. body calls record(inputs) before it
// touches the engine, so a failure reports the seed, the iteration and the exact inputs.
function fuzz(seed, iterations, body) {
  for (let i = 0; i < iterations; i++) {
    let inputs = null;
    try {
      body(mulberry32(seed * 100003 + i), (o) => { inputs = o; }, i);
    } catch (e) {
      throw new Error(`[seed ${seed}, iteration ${i}] ${e && e.message}\ninputs: ${snapshot(inputs)}`);
    }
  }
}

// ------------------------------------------------------------------------------------- oracle
// Independent re-statement of the contract's geometry. Nothing here is taken from the engine.
const SIZES = ['s', 'm', 'l'];
const DIMS = { s: { w: 153, h: 153 }, m: { w: 320, h: 153 }, l: { w: 320, h: 320 } };
const dims = (size) => (size === 'm' ? DIMS.m : size === 'l' ? DIMS.l : DIMS.s);
const rectAt = (size, x, y) => ({ x, y, w: dims(size).w, h: dims(size).h });
const rectOf = (w) => rectAt(w.size, w.x, w.y);
const inBounds = (r, W, H) => r.x >= 0 && r.y >= 0 && r.x + r.w <= W && r.y + r.h <= H;
const overlaps = (a, b) => a.x < b.x + b.w && b.x < a.x + a.w && a.y < b.y + b.h && b.y < a.y + a.h;
const axisDistance = (a0, a1, b0, b1) => Math.max(b0 - a1, a0 - b1);
const gapSeparated = (a, b) => axisDistance(a.x, a.x + a.w, b.x, b.x + b.w) >= 14 || axisDistance(a.y, a.y + a.h, b.y, b.y + b.h) >= 14;

// Brute force over ALL integer translations (dx,dy) that keep every mover rect inside the stage.
// A translation is rejected when some mover comes closer than `margin` to an obstacle on both
// axes (margin 0: strict overlap, margin 14: not GAP-separated). Returns null when nothing is
// allowed, otherwise the allowed translation closest to (wantDx,wantDy) as {dx, dy, dist}.
// For a single widget pass the mover {x:0, y:0, w, h}: translations are then positions.
// All rects and the stage must be integers.
function bruteForce(movers, obstacles, W, H, margin, wantDx, wantDy) {
  let loX = -Infinity, hiX = Infinity, loY = -Infinity, hiY = Infinity;
  for (const m of movers) {
    loX = Math.max(loX, -m.x); hiX = Math.min(hiX, W - m.x - m.w);
    loY = Math.max(loY, -m.y); hiY = Math.min(hiY, H - m.y - m.h);
  }
  if (!(loX <= hiX && loY <= hiY)) return null;
  const nx = hiX - loX + 1, ny = hiY - loY + 1, bad = new Uint8Array(nx * ny);
  for (const m of movers) {
    for (const o of obstacles) {
      // too close  <=>  o.x - m.w - margin < m.x + dx < o.x + o.w + margin   (same on y)
      const x0 = Math.max(loX, o.x - m.w - margin - m.x + 1), x1 = Math.min(hiX, o.x + o.w + margin - m.x - 1);
      const y0 = Math.max(loY, o.y - m.h - margin - m.y + 1), y1 = Math.min(hiY, o.y + o.h + margin - m.y - 1);
      if (x0 > x1) continue;
      for (let dy = y0; dy <= y1; dy++) bad.fill(1, (dy - loY) * nx + (x0 - loX), (dy - loY) * nx + (x1 - loX) + 1);
    }
  }
  let best = Infinity, bx = 0, by = 0;
  for (let j = 0; j < ny; j++) {
    for (let i = 0; i < nx; i++) {
      if (bad[j * nx + i]) continue;
      const ex = loX + i - wantDx, ey = loY + j - wantDy, d2 = ex * ex + ey * ey;
      if (d2 < best) { best = d2; bx = loX + i; by = loY + j; }
    }
  }
  return best === Infinity ? null : { dx: bx, dy: by, dist: Math.sqrt(best) };
}

// ----------------------------------------------------------------------------------- fixtures
const TYPES = ['clock', 'calendar', 'weather', 'media', 'image'];
// Same shape as the entries persisted in widgets.json.
const wd = (id, size, x, y, extra) => Object.assign({ id, type: 'clock', variant: '', size, theme: 'glass', x, y }, extra);

// Valid but off-grid: neighbours 5px apart, touching edges, a group and a locked widget.
const legacyLayout = () => [
  wd('w_clock', 's', 13, 17, { variant: 'analog' }),
  wd('w_calendar', 's', 171, 17, { type: 'calendar' }),
  wd('w_weather', 'm', 13, 175, { type: 'weather', group: 'info' }),
  wd('w_media', 's', 333, 175, { type: 'media', group: 'info', meta: { volume: 3 } }),
  wd('w_photo', 'l', 500, 300, { type: 'image', image: '/tmp/a.png', locked: true }),
];
// Six 's' tiles at the classic 167px pitch: exactly fills a 487x320 stage (3x2 cells).
const tiling = () => [0, 1, 2, 3, 4, 5].map((i) => wd('w_t' + i, 's', (i % 3) * 167, Math.floor(i / 3) * 167));
// Two groups, a loose widget, a big bystander and a locked widget on 1600x900.
const moveLayout = () => [
  wd('w_a', 's', 100, 100, { group: 'g1' }), wd('w_b', 's', 267, 100, { group: 'g1' }),
  wd('w_c', 'm', 100, 400, { group: 'g2' }), wd('w_d', 's', 434, 400, { group: 'g2', meta: { n: 1 } }),
  wd('w_e', 's', 600, 100), wd('w_f', 'l', 1000, 400, { type: 'image' }), wd('w_g', 's', 1300, 100, { locked: true }),
];

// A random VALID view (integer, in-bounds, non-overlapping): a mix of 167px-pitch positions
// (tight slots, exact 14px gaps) and free-form ones (legacy neighbours closer than 14px).
function randomView(rng, W, H, count, opts = {}) {
  const view = [];
  for (let i = 0; i < count; i++) {
    const size = pick(rng, ['s', 's', 's', 'm', 'm', 'l']), d = dims(size);
    if (d.w > W || d.h > H) continue;
    for (let attempt = 0; attempt < 25; attempt++) {
      const x = chance(rng, 0.5) ? Math.min(int(rng, 0, Math.floor(W / 167)) * 167, W - d.w) : int(rng, 0, W - d.w);
      const y = chance(rng, 0.5) ? Math.min(int(rng, 0, Math.floor(H / 167)) * 167, H - d.h) : int(rng, 0, H - d.h);
      if (view.some((o) => overlaps(rectAt(size, x, y), rectOf(o)))) continue;
      const w = wd('w_' + i, size, x, y, { type: pick(rng, TYPES) });
      if (chance(rng, opts.groupP || 0)) w.group = pick(rng, ['g1', 'g2']);
      if (chance(rng, opts.lockP || 0)) w.locked = true;
      if (chance(rng, 0.3)) w.meta = { order: i };
      view.push(w);
      break;
    }
  }
  return view;
}

function randomCoord(rng, span) {
  const roll = rng();
  if (roll < 0.03) return NaN;
  if (roll < 0.06) return undefined; // the property is removed by randomSource
  if (roll < 0.14) return int(rng, -300, span + 300) + rng(); // fractional
  if (roll < 0.30) return int(rng, -300, span + 300); // often off-stage
  if (roll < 0.60) return int(rng, 0, 4) * 167; // legacy grid, likely to collide
  return int(rng, 0, Math.max(0, span - 153));
}

// A random persisted list: anything goes (overlaps, off-stage, fractional, NaN, missing x/y,
// null entries, entries without id, duplicate ids, unknown sizes, random groups and locks).
function randomSource(rng, W, H) {
  const source = [], n = int(rng, 0, 12);
  for (let i = 0; i < n; i++) {
    const roll = rng();
    if (roll < 0.03) { source.push(null); continue; }
    const id = roll < 0.10 ? 'w_' + int(rng, 0, i) : 'w_' + i;
    const w = wd(id, pick(rng, ['s', 's', 's', 'm', 'm', 'l', 'xl']), randomCoord(rng, W), randomCoord(rng, H), { type: pick(rng, TYPES) });
    if (w.x === undefined) delete w.x;
    if (w.y === undefined) delete w.y;
    if (roll > 0.97) delete w.id;
    if (chance(rng, 0.35)) w.group = pick(rng, ['g1', 'g2']);
    if (chance(rng, 0.25)) w.locked = chance(rng, 0.8);
    if (chance(rng, 0.3)) w.meta = { order: i };
    source.push(w);
  }
  return source;
}

// The ids a caller would pass to move() for one widget: its whole group, or just itself.
const unitIds = (view, w) => (w.group ? view.filter((o) => o.group === w.group).map((o) => o.id) : [w.id]);

// ----------------------------------------------------------------------------------- checkers
function assertPos(p, x, y, label) {
  assert.ok(p && p.x === x && p.y === y, `${label || 'position'}: expected (${x},${y}), got ${snapshot(p)}`);
}

function assertSame(actual, expected, label) {
  try {
    assert.deepStrictEqual(plain(actual), plain(expected));
  } catch (e) {
    throw new Error(`${label}: got ${snapshot(actual)}, expected ${snapshot(expected)}`);
  }
}

const assertEmpty = (out, label) => assert.ok(Array.isArray(out) && out.length === 0, `${label}: expected [], got ${snapshot(out)}`);

// A relocated widget is a shallow copy: same own properties, strictly equal values, except x/y.
function sameExceptXY(copy, orig, label) {
  const keys = (o) => Object.keys(o).filter((k) => k !== 'x' && k !== 'y').sort();
  assert.deepStrictEqual(keys(copy), keys(orig), `${label}: the set of own properties changed`);
  for (const k of keys(orig)) assert.ok(copy[k] === orig[k], `${label}: property "${k}" changed`);
}

// Usable source entries by id, in source order (null entries and entries without id are skipped,
// only the first entry of a duplicated id counts).
function firstEntries(source) {
  const map = new Map();
  for (const w of source || []) {
    if (w && typeof w === 'object' && w.id !== undefined && w.id !== null && !map.has(w.id)) map.set(w.id, w);
  }
  return map;
}

// Calls project() and verifies every unconditional invariant. Returns the view as a local array.
function checkProjection(source, W, H) {
  const before = snapshot(source);
  const raw = ctx.project(source, W, H);
  assert.strictEqual(snapshot(source), before, 'project mutated its source');
  assert.ok(Array.isArray(raw), `expected an array, got ${snapshot(raw)}`);
  assert.ok(raw !== source, 'project returned the source array itself');
  const out = Array.from(raw), entries = firstEntries(source), order = Array.from(entries.keys());
  let last = -1;
  out.forEach((o, i) => {
    const s = o && entries.get(o.id);
    assert.ok(s, `entry ${i} (${snapshot(o)}) does not match a usable source widget`);
    const at = order.indexOf(o.id);
    assert.ok(at > last, `${o.id} is duplicated or breaks the source order`);
    last = at;
    assert.ok(Number.isInteger(o.x) && Number.isInteger(o.y), `${o.id} has non-integer coordinates (${o.x},${o.y})`);
    assert.ok(inBounds(rectOf(o), W, H), `${o.id} is out of bounds at (${o.x},${o.y}) on ${W}x${H}`);
    if (Number.isInteger(s.x) && Number.isInteger(s.y) && o.x === s.x && o.y === s.y) {
      assert.ok(o === s, `${o.id} did not move, it must be returned as the source object`);
    } else {
      sameExceptXY(o, s, o.id);
    }
    for (let j = 0; j < i; j++) assert.ok(!overlaps(rectOf(o), rectOf(out[j])), `${o.id} overlaps ${out[j].id}`);
  });
  const rects = out.map(rectOf);
  for (const [id, s] of entries) {
    if (out.some((o) => o.id === id)) continue;
    const d = dims(s.size), spot = bruteForce([{ x: 0, y: 0, w: d.w, h: d.h }], rects, W, H, 0, 0, 0);
    assert.ok(spot === null, `${id} was omitted although (${spot && spot.dx},${spot && spot.dy}) is free`);
  }
  return out;
}

function assertIdentity(source, W, H) {
  const out = checkProjection(source, W, H);
  assert.strictEqual(out.length, source.length, `expected all ${source.length} widgets back, got ${out.length}`);
  source.forEach((w, i) => assert.ok(out[i] === w, `${w.id} is not returned as the source object`));
  return out;
}

// Priority consequences (3) and (4) of the contract, restricted to the cases that hold for any
// reading of "locked unit": a group with at least one locked member counts as possibly locked,
// and a rival without finite coordinates counts as a possible clash.
function checkKeepers(source, out, W, H) {
  const items = source.filter((w) => w && typeof w === 'object');
  const exact = (w) => Number.isInteger(w.x) && Number.isInteger(w.y) && inBounds(rectOf(w), W, H);
  const clash = (a, b) => !(Number.isFinite(b.x) && Number.isFinite(b.y)) || overlaps(rectOf(a), rectOf(b));
  const lockedish = (w) => w.locked === true || (!!w.group && items.some((o) => o.group === w.group && o.locked === true));
  const strong = items.filter(lockedish);
  const calm = strong.every((a) => exact(a) && strong.every((b) => a === b || !overlaps(rectOf(a), rectOf(b))));
  for (const w of firstEntries(source).values()) {
    if (w.group || !exact(w)) continue;
    const rivals = items.filter((o) => o !== w);
    const lockedKeeps = w.locked === true && !rivals.some((o) => lockedish(o) && clash(w, o));
    const freeKeeps = calm && !rivals.some((o) => clash(w, o));
    if (lockedKeeps || freeKeeps) assert.ok(out.includes(w), `${w.id} had to keep its stored position (${w.x},${w.y})`);
  }
}

// All members of a group must be present and share one (dx,dy). Returns it as "dx,dy".
function assertRigid(source, out, group) {
  const deltas = source.filter((w) => w.group === group).map((w) => {
    const o = out.find((v) => v.id === w.id);
    assert.ok(o, `group member ${w.id} was omitted`);
    return `${o.x - w.x},${o.y - w.y}`;
  });
  assert.ok(deltas.every((d) => d === deltas[0]), `group "${group}" is not rigid, deltas: ${deltas.join(' | ')}`);
  return deltas[0];
}

// Calls place() with an INTEGER target and verifies it against brute force. Returns the result.
function checkPlace(view, size, tx, ty, W, H, skipId) {
  const before = snapshot(view);
  const p = ctx.place(view, size, tx, ty, W, H, skipId);
  assert.strictEqual(snapshot(view), before, 'place mutated the view');
  const d = dims(size), probe = [{ x: 0, y: 0, w: d.w, h: d.h }];
  const others = view.filter((w) => w.id !== skipId).map(rectOf);
  const loose = bruteForce(probe, others, W, H, 0, tx, ty);
  if (!loose) {
    assert.ok(p === null, `no valid position exists, expected null, got ${snapshot(p)}`);
    return null;
  }
  assert.ok(p !== null && typeof p === 'object', `(${loose.dx},${loose.dy}) is valid but place returned ${snapshot(p)}`);
  assert.ok(Number.isInteger(p.x) && Number.isInteger(p.y), `non-integer result ${snapshot(p)}`);
  const r = rectAt(size, p.x, p.y);
  assert.ok(inBounds(r, W, H), `result ${snapshot(p)} is out of bounds on ${W}x${H}`);
  for (const o of others) assert.ok(!overlaps(r, o), `result ${snapshot(p)} overlaps the widget at (${o.x},${o.y})`);
  const own = view.find((w) => w.id === skipId);
  if (own && own.x === tx && own.y === ty) { // documented exception: the widget stays where it is
    if (dims(own.size) === d) assertPos(p, tx, ty, 'an unchanged position must be preserved');
    return p;
  }
  const strict = bruteForce(probe, others, W, H, 14, tx, ty);
  if (strict) {
    for (const o of others) {
      assert.ok(gapSeparated(r, o), `result ${snapshot(p)} is closer than 14px to the widget at (${o.x},${o.y}) although (${strict.dx},${strict.dy}) is GAP-separated`);
    }
  }
  const best = (strict || loose).dist, got = Math.hypot(p.x - tx, p.y - ty);
  assert.ok(got <= best + 20 + 1e-9, `result ${snapshot(p)} is ${got.toFixed(1)}px from the target, the best position is ${best.toFixed(1)}px away`);
  return p;
}

// Calls move() with an INTEGER target for a selection that must succeed (unlocked, every id in
// the view) and verifies it against brute force. Returns the result as a local array.
function checkMove(view, ids, anchorId, tx, ty, W, H) {
  const before = snapshot(view), idsBefore = snapshot(ids);
  const raw = ctx.move(view, ids, anchorId, tx, ty, W, H);
  assert.strictEqual(snapshot(view), before, 'move mutated the view');
  assert.strictEqual(snapshot(ids), idsBefore, 'move mutated ids');
  assert.ok(Array.isArray(raw), `expected an array, got ${snapshot(raw)}`);
  const r = Array.from(raw);
  const selected = view.filter((w) => ids.includes(w.id)), others = view.filter((w) => !ids.includes(w.id)).map(rectOf);
  assert.strictEqual(r.length, selected.length, `expected one entry per selected widget in view, got ${snapshot(r)}`);
  const anchor = view.find((w) => w.id === anchorId), ra = r.find((m) => m && m.id === anchorId);
  assert.ok(ra, 'the anchor is missing from the result');
  const dx = ra.x - anchor.x, dy = ra.y - anchor.y;
  assert.ok(Number.isInteger(dx) && Number.isInteger(dy), `non-integer translation (${dx},${dy})`);
  r.forEach((m, i) => {
    const o = selected[i];
    assert.ok(m && m.id === o.id, `entry ${i} should be ${o.id} (view order), got ${snapshot(m)}`);
    assert.ok(m !== o, `${o.id}: the result must be a new object`);
    sameExceptXY(m, o, o.id);
    assert.ok(m.x === o.x + dx && m.y === o.y + dy, `${o.id} at (${m.x},${m.y}) does not share the translation (${dx},${dy})`);
    const rect = rectOf(m);
    assert.ok(inBounds(rect, W, H), `${o.id} is out of bounds at (${m.x},${m.y}) on ${W}x${H}`);
    for (const q of others) {
      assert.ok(!overlaps(rect, q), `${o.id} at (${m.x},${m.y}) overlaps the widget at (${q.x},${q.y})`);
    }
  });
  // Same policy as place(): GAP-separated whenever some GAP-separated translation exists, otherwise
  // (dense stage) the nearest translation that does not overlap. Only an unchanged target keeps a
  // legacy position that is closer than 14px to a neighbour.
  if (tx === anchor.x && ty === anchor.y) {
    assert.ok(dx === 0 && dy === 0, `an unchanged target shifted the selection by (${dx},${dy})`);
    return r;
  }
  const movers = selected.map(rectOf);
  const strict = bruteForce(movers, others, W, H, 14, tx - anchor.x, ty - anchor.y);
  const loose = bruteForce(movers, others, W, H, 0, tx - anchor.x, ty - anchor.y);
  assert.ok(loose, 'test bug: the selection overlaps something where it is');
  if (strict) {
    for (const m of r) {
      for (const q of others) {
        assert.ok(gapSeparated(rectOf(m), q), `${m.id} at (${m.x},${m.y}) is closer than 14px to the widget at (${q.x},${q.y}) although the translation (${strict.dx},${strict.dy}) is GAP-separated`);
      }
    }
  }
  const best = (strict || loose).dist;
  const got = Math.hypot(ra.x - tx, ra.y - ty);
  assert.ok(got <= best + 20 + 1e-9, `anchor ends ${got.toFixed(1)}px from the target, the best translation ends ${best.toFixed(1)}px away`);
  return r;
}

function assertUnmoved(view, r) {
  for (const m of r) {
    const o = view.find((w) => w.id === m.id);
    assert.ok(o && m.x === o.x && m.y === o.y, `${m.id} shifted to (${m.x},${m.y})`);
  }
}

// Preview -> same preview -> commit -> nothing shifts (neither in project nor in a further move).
function checkCommit(view, ids, anchorId, r, W, H) {
  const ra = r.find((m) => m.id === anchorId);
  assertSame(ctx.move(view, ids, anchorId, ra.x, ra.y, W, H), r, 'moving to the previewed anchor position must reproduce the preview');
  const moved = new Map(r.map((m) => [m.id, m]));
  const committed = view.map((w) => moved.get(w.id) || w);
  const shown = ctx.project(committed, W, H);
  assert.ok(Array.isArray(shown) && shown.length === committed.length, `project after commit returned ${snapshot(shown)}`);
  committed.forEach((w, i) => assert.ok(shown[i] === w, `${w.id} shifted or was copied by project after the commit`));
  const settled = ctx.move(committed, ids, anchorId, ra.x, ra.y, W, H);
  assert.ok(Array.isArray(settled) && settled.length === r.length, `move after commit returned ${snapshot(settled)}`);
  assertUnmoved(committed, Array.from(settled));
}

// ------------------------------------------------------------------------------------ hygiene
test('load: sizeOf, project, place and move are global functions in an empty context', () => {
  for (const name of ['sizeOf', 'project', 'place', 'move']) assert.strictEqual(typeof ctx[name], 'function', `${name} is not a global function`);
});

test('load: CELL = 153, GAP = 14 and SNAP = 8 are global vars', () => {
  assert.strictEqual(ctx.CELL, 153, 'CELL');
  assert.strictEqual(ctx.GAP, 14, 'GAP');
  assert.strictEqual(ctx.SNAP, 8, 'SNAP');
});

test('load: source is pure (no module system, pragma, Qt or console)', () => {
  const banned = { 'module.exports': /module\.exports/, '.pragma': /\.pragma/, 'require(': /require\(/, '"import " at line start': /^import /m, 'Qt.': /Qt\./, 'console.': /console\./ };
  for (const [label, pattern] of Object.entries(banned)) assert.ok(!pattern.test(src), `the source contains ${label}`);
});

test('oracle: the mask brute force agrees with a naive scan (self-check of this file)', () => {
  fuzz(1, 25, (rng, record) => {
    const W = int(rng, 60, 160), H = int(rng, 60, 120), margin = pick(rng, [0, 14]);
    const box = () => ({ x: int(rng, -20, W), y: int(rng, -20, H), w: int(rng, 10, 70), h: int(rng, 10, 70) });
    const movers = chance(rng, 0.4) ? [box(), box()] : [box()], obstacles = Array.from({ length: int(rng, 0, 4) }, box);
    const wantDx = int(rng, -100, 100), wantDy = int(rng, -100, 100);
    record({ W, H, margin, movers, obstacles, wantDx, wantDy });
    let naive = null;
    for (let dy = -H - 30; dy <= H + 30; dy++) {
      for (let dx = -W - 30; dx <= W + 30; dx++) {
        const shifted = movers.map((m) => ({ x: m.x + dx, y: m.y + dy, w: m.w, h: m.h }));
        const ok = shifted.every((r) => inBounds(r, W, H) && obstacles.every((o) => (margin ? gapSeparated(r, o) : !overlaps(r, o))));
        if (ok) naive = Math.min(naive === null ? Infinity : naive, Math.hypot(dx - wantDx, dy - wantDy));
      }
    }
    const fast = bruteForce(movers, obstacles, W, H, margin, wantDx, wantDy);
    assert.ok(naive === null ? fast === null : fast !== null && Math.abs(fast.dist - naive) < 1e-9, `naive ${naive} vs mask ${snapshot(fast)}`);
  });
});

// ------------------------------------------------------------------------------------- sizeOf
const assertSize = (size, w, h) => {
  const d = ctx.sizeOf(size);
  assert.ok(d && d.w === w && d.h === h, `sizeOf(${snapshot(size)}) is ${snapshot(d)}, expected ${w}x${h}`);
};

test('sizeOf: s is 153x153, m is 320x153, l is 320x320', () => {
  assertSize('s', 153, 153);
  assertSize('m', 320, 153);
  assertSize('l', 320, 320);
});

test('sizeOf: any other value behaves like s', () => {
  for (const value of ['xl', '', 'S', 'L', undefined, null, 0, 42, {}]) assertSize(value, 153, 153);
});

// -------------------------------------------------------------------------- project: scenarios
test('project: a valid layout comes back === (off-grid, neighbours closer than 14px)', () => {
  assertIdentity(legacyLayout(), 1280, 720);
});

test('project: the default desktop layout at 167px pitch is the identity', () => {
  assertIdentity([
    wd('w_default_clock', 's', 960, 0, { variant: 'analog' }), wd('w_default_calendar', 's', 1127, 0, { type: 'calendar' }),
    wd('w_default_weather', 'm', 960, 167, { type: 'weather' }), wd('w_default_media', 'm', 960, 334, { type: 'media' }),
  ], 1280, 720);
});

test('project: null, undefined and empty sources give []', () => {
  assertEmpty(ctx.project(null, 800, 600), 'null');
  assertEmpty(ctx.project(undefined, 800, 600), 'undefined');
  assertEmpty(ctx.project([], 800, 600), '[]');
});

test('project: a zero, negative or NaN stage gives []', () => {
  for (const [W, H] of [[0, 600], [800, 0], [0, 0], [-800, 600], [800, -1], [NaN, 600], [800, NaN]]) {
    assertEmpty(ctx.project(legacyLayout(), W, H), `stage ${W}x${H}`);
  }
});

test('project: null entries and entries without id are skipped, a duplicate id keeps the first', () => {
  const a = wd('w_a', 's', 0, 0), b = wd('w_b', 'm', 200, 0);
  const source = [null, a, { type: 'clock', variant: '', size: 's', theme: 'glass', x: 600, y: 0 }, wd('w_a', 's', 400, 300), null, b];
  const out = checkProjection(source, 1280, 720);
  assert.ok(out.length === 2 && out[0] === a && out[1] === b, `expected [w_a, w_b] as source objects, got ${snapshot(out)}`);
});

test('project: fractional, NaN and missing coordinates come back as integers', () => {
  const missing = wd('w_missing', 's', 0, 0);
  delete missing.x;
  delete missing.y;
  const source = [wd('w_frac', 's', 10.5, 20.25), wd('w_nan', 'm', NaN, 300), missing, wd('w_ok', 's', 700, 400)];
  const out = checkProjection(source, 1280, 720);
  assert.strictEqual(out.length, 4, 'roomy stage: nothing may be omitted');
  assert.ok(out[3] === source[3], 'the untouched widget must stay the source object');
});

test('project: an off-stage widget is moved as a shallow copy, the rest stays ===', () => {
  const meta = { pinned: ['a'] };
  const source = [wd('w_a', 's', 100, 100), wd('w_b', 'm', 1200, 650, { meta, locked: false })];
  const out = checkProjection(source, 1280, 720);
  assert.strictEqual(out.length, 2, 'roomy stage: nothing may be omitted');
  assert.ok(out[0] === source[0], 'w_a must stay the source object');
  assert.ok(out[1] !== source[1] && out[1].meta === meta && out[1].locked === false, 'w_b must be a copy that keeps meta by reference');
  assert.ok(gapSeparated(rectOf(out[0]), rectOf(out[1])), 'roomy stage: the relocated widget keeps a 14px gap');
});

test('project: a locked widget keeps its position against an unlocked one, in either source order', () => {
  for (const lockedFirst of [true, false]) {
    const free = wd('w_free', 'm', 100, 100), pinned = wd('w_pinned', 's', 200, 150, { locked: true });
    const out = checkProjection(lockedFirst ? [pinned, free] : [free, pinned], 1600, 900);
    assert.strictEqual(out.length, 2, 'roomy stage: nothing may be omitted');
    assert.ok(out.includes(pinned), `lockedFirst=${lockedFirst}: the locked widget must keep its position`);
    const moved = out.find((w) => w.id === 'w_free');
    assert.ok(moved !== free && gapSeparated(rectOf(moved), rectOf(pinned)), 'the unlocked widget must move away and keep a 14px gap');
  }
});

test('project: of two unlocked overlapping widgets the earlier one keeps its position', () => {
  for (const flip of [false, true]) {
    const a = wd('w_a', 's', 100, 100), b = wd('w_b', 's', 150, 120), source = flip ? [b, a] : [a, b];
    const out = checkProjection(source, 1600, 900);
    assert.ok(out.length === 2 && out[0] === source[0] && out[1] !== source[1], `flip=${flip}: expected the first widget to stay, got ${snapshot(out)}`);
    assert.ok(gapSeparated(rectOf(out[0]), rectOf(out[1])), 'roomy stage: the relocated widget keeps a 14px gap');
  }
});

test('project: the loser of a conflict is omitted only when the stage has no room', () => {
  const free = wd('w_free', 's', 0, 0), pinned = wd('w_pinned', 's', 0, 0, { locked: true });
  let out = checkProjection([free, pinned], 153, 153);
  assert.ok(out.length === 1 && out[0] === pinned, `one cell: only the locked widget survives, got ${snapshot(out)}`);
  out = checkProjection([free, pinned], 320, 153);
  assert.ok(out.length === 2 && out[0].id === 'w_free' && out[1] === pinned, `two cells: both fit, got ${snapshot(out)}`);
  const a = wd('w_a', 's', 0, 0);
  out = checkProjection([a, wd('w_b', 's', 0, 0)], 153, 153);
  assert.ok(out.length === 1 && out[0] === a, `one cell, both unlocked: the earlier one survives, got ${snapshot(out)}`);
});

test('project: widgets that cannot fit the stage are omitted', () => {
  assertEmpty(checkProjection(legacyLayout(), 100, 100), 'stage 100x100');
  const out = checkProjection([wd('w_big', 'l', 0, 0), wd('w_small', 's', 0, 0)], 320, 153);
  assert.ok(out.length === 1 && out[0].id === 'w_small', `expected only w_small, got ${snapshot(out)}`);
});

test('project: an off-stage group moves as one rigid unit', () => {
  const source = [
    wd('w_loose', 's', 100, 100), wd('w_g1', 's', 1200, 100, { group: 'g' }),
    wd('w_g2', 's', 1367, 100, { group: 'g' }), wd('w_g3', 'm', 1200, 267, { group: 'g' }),
  ];
  const out = checkProjection(source, 1280, 720);
  assert.ok(out[0] === source[0], 'the loose widget must stay the source object');
  assert.notStrictEqual(assertRigid(source, out, 'g'), '0,0', 'the group has to move');
});

test('project: a group displaced by a locked widget stays rigid and keeps a 14px gap', () => {
  const pinned = wd('w_pinned', 'l', 150, 50, { locked: true });
  const source = [wd('w_g1', 's', 100, 100, { group: 'pair' }), wd('w_g2', 's', 267, 100, { group: 'pair' }), pinned];
  const out = checkProjection(source, 1600, 900);
  assert.ok(out.includes(pinned), 'the locked widget must keep its position');
  assert.notStrictEqual(assertRigid(source, out, 'pair'), '0,0', 'the group has to move');
  for (const w of out) assert.ok(w === pinned || gapSeparated(rectOf(w), rectOf(pinned)), `${w.id} is closer than 14px to the locked widget`);
});

test('project: a group wider than the stage is reflowed without losing members', () => {
  const source = [0, 1, 2, 3].map((i) => wd('w_row' + i, 's', i * 167, 0, { group: 'row' }));
  const out = checkProjection(source, 400, 400);
  assert.strictEqual(out.length, 4, 'four s widgets fit a 400x400 stage as 2x2');
  for (const w of out) assert.strictEqual(w.group, 'row', `${w.id} lost its group`);
});

test('project: deterministic for a conflicting layout', () => {
  const source = legacyLayout().concat([wd('w_x', 'l', 20, 20), wd('w_y', 'm', 900, 500, { group: 'info' }), wd('w_z', 's', -40, 700)]);
  const first = checkProjection(source, 1024, 600);
  for (let i = 0; i < 3; i++) assertSame(ctx.project(source, 1024, 600), first, `call ${i + 2} differs from the first call`);
});

test('project: shrinking and restoring the screen loses no geometry', () => {
  const source = legacyLayout();
  assertIdentity(source, 1280, 720);
  for (const [W, H] of [[1024, 600], [640, 480], [320, 200], [150, 150]]) checkProjection(source, W, H);
  assertIdentity(source, 1280, 720);
  checkProjection(source, 640, 480);
  assertIdentity(source, 1920, 1080);
});

// ------------------------------------------------------------------------------ project: fuzz
test('fuzz project: in bounds, no overlap, stable order, same objects, omission only when impossible, deterministic (500 runs)', () => {
  fuzz(11, 500, (rng, record) => {
    const W = chance(rng, 0.15) ? int(rng, 1, 200) : int(rng, 200, 700), H = chance(rng, 0.15) ? int(rng, 1, 200) : int(rng, 200, 500);
    const source = randomSource(rng, W, H);
    record({ W, H, source });
    const out = checkProjection(source, W, H);
    checkKeepers(source, out, W, H);
    assertSame(ctx.project(source, W, H), out, 'a second call differs');
  });
});

test('fuzz project: valid layouts are the identity (300 runs)', () => {
  fuzz(12, 300, (rng, record) => {
    const W = int(rng, 160, 1600), H = int(rng, 160, 900);
    const source = randomView(rng, W, H, int(rng, 0, 14), { groupP: 0.4, lockP: 0.3 });
    record({ W, H, source });
    assertIdentity(source, W, H);
  });
});

test('fuzz project: priority between two overlapping widgets, locked first, then source order (300 runs)', () => {
  fuzz(13, 300, (rng, record) => {
    const W = int(rng, 330, 700), H = int(rng, 330, 500);
    const da = dims(pick(rng, SIZES)), db = dims(pick(rng, SIZES));
    const sizeOfDims = (d) => SIZES.find((s) => DIMS[s] === d);
    const a = wd('w_a', sizeOfDims(da), int(rng, 0, W - da.w), int(rng, 0, H - da.h));
    // an offset that overlaps a; clamping b into the stage cannot undo the overlap because a is in bounds
    const b = wd('w_b', sizeOfDims(db), clamp(a.x + int(rng, 1 - db.w, da.w - 1), 0, W - db.w), clamp(a.y + int(rng, 1 - db.h, da.h - 1), 0, H - db.h));
    const lock = pick(rng, ['none', 'a', 'b']);
    if (lock !== 'none') (lock === 'a' ? a : b).locked = true;
    const source = chance(rng, 0.5) ? [a, b] : [b, a];
    record({ W, H, source });
    assert.ok(overlaps(rectOf(a), rectOf(b)), 'test bug: the pair does not overlap');
    const out = checkProjection(source, W, H);
    const keeper = lock === 'none' ? source[0] : (lock === 'a' ? a : b);
    assert.ok(out.includes(keeper), `${keeper.id} had to keep its stored position`);
  });
});

const GROUP_SHAPES = [ // [size, x, y] relative to the group origin; every shape is internally valid
  [['s', 0, 0], ['s', 167, 0]],
  [['s', 0, 0], ['m', 0, 167]],
  [['s', 0, 0], ['s', 167, 0], ['m', 0, 167]],
  [['m', 0, 0], ['l', 334, 0]],
  [['s', 3, 0], ['s', 160, 11], ['s', 40, 170]],
];

test('fuzz project: a group stays rigid on a roomy stage, wherever it was stored (200 runs)', () => {
  fuzz(14, 200, (rng, record) => {
    const W = 2560, H = 1440, ox = int(rng, -400, 2800), oy = int(rng, -400, 1600);
    const source = pick(rng, GROUP_SHAPES).map(([size, x, y], i) => wd('w_g' + i, size, ox + x, oy + y, { group: 'unit' }));
    if (chance(rng, 0.7)) {
      const pinned = wd('w_pinned', pick(rng, SIZES), int(rng, 0, W - 320), int(rng, 0, H - 320), { locked: true });
      source.splice(int(rng, 0, source.length), 0, pinned);
    }
    record({ W, H, source });
    const out = checkProjection(source, W, H);
    assert.strictEqual(out.length, source.length, 'roomy stage: nothing may be omitted');
    assertRigid(source, out, 'unit');
  });
});

test('fuzz project: shrink -> restore round trips are lossless (200 runs)', () => {
  fuzz(15, 200, (rng, record) => {
    const W = int(rng, 400, 700), H = int(rng, 330, 500);
    const source = randomView(rng, W, H, int(rng, 1, 9), { groupP: 0.4, lockP: 0.25 });
    const small = [int(rng, 160, W), int(rng, 160, H)], tiny = [int(rng, 1, 330), int(rng, 1, 330)];
    record({ W, H, small, tiny, source });
    assertIdentity(source, W, H);
    checkProjection(source, small[0], small[1]);
    assertIdentity(source, W, H);
    checkProjection(source, small[0], small[1]);
    checkProjection(source, tiny[0], tiny[1]);
    assertIdentity(source, W, H);
  });
});

// ---------------------------------------------------------------------------- place: scenarios
test('place: negative, huge, NaN and fractional targets on an empty stage', () => {
  const W = 1600, H = 900;
  for (const size of SIZES) {
    const d = dims(size);
    assertPos(ctx.place([], size, -500, -500, W, H), 0, 0, `${size} at (-500,-500)`);
    assertPos(ctx.place([], size, 1e6, 1e6, W, H, undefined), W - d.w, H - d.h, `${size} at (1e6,1e6)`);
    for (const [x, y] of [[NaN, NaN], [NaN, 100], [100, NaN], [100.4, 200.6], [-0.5, 1e6 + 0.25]]) {
      const p = ctx.place([], size, x, y, W, H);
      assert.ok(p && Number.isInteger(p.x) && Number.isInteger(p.y) && inBounds(rectAt(size, p.x, p.y), W, H), `${size} at (${x},${y}) gave ${snapshot(p)}`);
    }
  }
});

test('place: null when the stage is smaller than the widget, exact fit works', () => {
  assert.strictEqual(ctx.place([], 's', 0, 0, 152, 400), null, 's on 152x400');
  assert.strictEqual(ctx.place([], 'm', 10, 10, 319, 900), null, 'm on 319x900');
  assert.strictEqual(ctx.place([], 'l', 0, 0, 320, 319), null, 'l on 320x319');
  assertPos(ctx.place([], 'l', 40, 40, 320, 320), 0, 0, 'l on 320x320');
});

test('place: multiples of 8 away from the edges are returned exactly on an empty stage (300 runs)', () => {
  fuzz(21, 300, (rng, record) => {
    const W = 1600, H = 900, size = pick(rng, SIZES), d = dims(size);
    const x = 8 * int(rng, 4, Math.floor((W - 32 - d.w) / 8)), y = 8 * int(rng, 4, Math.floor((H - 32 - d.h) / 8));
    record({ W, H, size, x, y });
    assertPos(ctx.place([], size, x, y, W, H), x, y, 'grid target');
  });
});

test('place: no coarse 167px grid, neighbouring 8px targets give different results', () => {
  assertPos(ctx.place([], 's', 400, 304, 1600, 900), 400, 304, 'target (400,304)');
  assertPos(ctx.place([], 's', 408, 304, 1600, 900), 408, 304, 'target (408,304)');
});

test('place: free surroundings follow the target within 12px per axis (300 runs)', () => {
  fuzz(22, 300, (rng, record) => {
    const W = 1600, H = 900, size = pick(rng, SIZES), d = dims(size), x = int(rng, 0, W - d.w), y = int(rng, 0, H - d.h);
    record({ W, H, size, x, y });
    const p = ctx.place([], size, x, y, W, H);
    assert.ok(p && Math.abs(p.x - x) <= 12 && Math.abs(p.y - y) <= 12, `got ${snapshot(p)}`);
  });
});

test('nearby contact wins over a guide from a distant row or column', () => {
  const a = wd('a', 's', 200, 200);
  for (const x of [203, 368]) {
    const row = [a, wd('b', 's', x, 600)];
    const col = [a, wd('b', 's', 600, x)];
    assertPos(ctx.place(row, 's', 370, 202, 1600, 900), 367, 200, 'horizontal gutter');
    assertPos(ctx.place(col, 's', 202, 370, 1600, 900), 200, 367, 'vertical gutter');
  }
});

test('dense layout retains a normal gutter on the side with space', () => {
  const view = [wd('a', 's', 0, 0), wd('b', 's', 326, 0)];
  const p = checkPlace(view, 's', 163, 0, 479, 153);
  assert.ok(p.x === 167 || p.x === 159, snapshot(p));
});

test('move: consecutive edge and home guides keep a one-pixel sweep smooth', () => {
  sweep([wd('a', 's', 465, 150)], ['a'], 'a', 640, 480, (t) => [t, 150]);
  sweep([wd('a', 's', 150, 465)], ['a'], 'a', 480, 640, (t) => [150, t]);
});

test('legacy truthy locks have the same priority as the desktop controller', () => {
  const fixed = wd('fixed', 's', 0, 0, {locked: 1});
  const view = ctx.project([wd('free', 's', 0, 0), fixed], 320, 153);
  assertPos(view.find(w => w.id === 'fixed'), 0, 0, 'locked position');
  assert.strictEqual(ctx.move(view, ['fixed'], 'fixed', 167, 0, 320, 153), null);
});

test('place: magnets give 14px contact and alignment with a neighbour', () => {
  const view = [wd('w_n', 's', 200, 200)], W = 1600, H = 900;
  assertPos(ctx.place(view, 's', 370, 202, W, H), 367, 200, 'right of the neighbour');
  assertPos(ctx.place(view, 's', 198, 370, W, H), 200, 367, 'below the neighbour');
  const p = ctx.place(view, 's', 33, 203, W, H);
  assert.ok(p && p.y === 200, `far left of the neighbour: expected top alignment y=200, got ${snapshot(p)}`);
});

test('place: magnets snap to the stage edges', () => {
  const W = 1600, H = 900;
  assertPos(ctx.place([], 's', 2, 3, W, H), 0, 0, 'top-left corner');
  assertPos(ctx.place([], 's', W - 153 - 2, H - 153 - 1, W, H), W - 153, H - 153, 'bottom-right corner');
});

test('place: skipId treats that widget as removed, without it the widget is an obstacle', () => {
  const view = [wd('w_a', 's', 200, 200)], W = 1600, H = 900;
  assertPos(ctx.place(view, 's', 240, 216, W, H, 'w_a'), 240, 216, 'on top of the skipped widget');
  assertPos(ctx.place(view, 's', 200, 200, W, H, 'w_a'), 200, 200, 'exactly on the skipped widget');
  for (const skipId of [undefined, 'w_ghost']) {
    for (const [x, y] of [[240, 216], [200, 200]]) {
      const p = checkPlace(view, 's', x, y, W, H, skipId); // checks: valid, no overlap with w_a, near the target
      assert.ok(p && (p.x !== x || p.y !== y), `skipId=${skipId}: the target (${x},${y}) is occupied, got ${snapshot(p)}`);
    }
  }
});

test('place: an unchanged position is preserved, even off-grid with neighbours closer than 14px', () => {
  const view = legacyLayout();
  for (const w of view) assertPos(ctx.place(view, w.size, w.x, w.y, 1280, 720, w.id), w.x, w.y, w.id);
  const pair = [wd('w_a', 's', 13, 17), wd('w_b', 's', 171, 17)];
  for (const w of pair) assertPos(ctx.place(pair, 's', w.x, w.y, 640, 480, w.id), w.x, w.y, w.id);
});

test('place: a fully tiled stage returns null, a single hole is found exactly from any target', () => {
  const W = 487, H = 320, rng = mulberry32(23), full = tiling();
  const targets = [[0, 0], [167, 80], [-500, -500], [1e6, 1e6], [243, 160], [486, 319]];
  for (let i = 0; i < 12; i++) targets.push([int(rng, -300, 800), int(rng, -300, 600)]);
  for (const [x, y] of targets) assert.ok(ctx.place(full, 's', x, y, W, H) === null, `full stage, target (${x},${y}): expected null`);
  for (const hole of full) {
    const view = full.filter((w) => w !== hole);
    for (const [x, y] of targets) {
      assertPos(ctx.place(view, 's', x, y, W, H), hole.x, hole.y, `hole of ${hole.id}, target (${x},${y})`);
      assertPos(ctx.place(full, 's', x, y, W, H, hole.id), hole.x, hole.y, `skipId ${hole.id}, target (${x},${y})`);
    }
  }
});

test('place: resize in place finds room or returns null', () => {
  const view = [wd('w_a', 's', 100, 100), wd('w_b', 's', 267, 100), wd('w_c', 's', 100, 267)];
  for (const size of ['m', 'l']) for (const w of view) checkPlace(view, size, w.x, w.y, 700, 500, w.id);
  for (const size of ['m', 'l']) assert.strictEqual(checkPlace(tiling(), size, 0, 0, 487, 320, 'w_t0'), null, `${size} cannot grow inside a full tiling`);
  assertPos(checkPlace([wd('w_a', 's', 40, 40)], 'l', 40, 40, 700, 500, 'w_a'), 40, 40, 'free resize keeps the corner');
});

// A stage without a single GAP-separated position for an 's': w_1 sits 8px from w_6 (legacy).
// Its own position must not stand in for the missing GAP tier and pin it there.
const denseLayout = () => [
  wd('w_0', 's', 323, 19), wd('w_1', 's', 495, 167, { type: 'image', group: 'g1' }), wd('w_2', 'l', 0, 55, { type: 'image' }),
  wd('w_5', 's', 497, 0, { type: 'calendar', locked: true }), wd('w_6', 's', 334, 222, { locked: true }),
];

test('place: without any GAP-separated position the widget compacts towards the target instead of staying put', () => {
  const view = denseLayout(), W = 650, H = 375;
  assertPos(checkPlace(view, 's', 751, 361, W, H, 'w_1'), 497, 222, 'towards the bottom-right corner');
  assertPos(checkPlace(view, 's', 497, 222, W, H, 'w_1'), 497, 222, 'the preview fed back in');
  assertPos(checkPlace(view, 's', 495, 167, W, H, 'w_1'), 495, 167, 'unchanged position');
  assert.strictEqual(checkPlace(view, 's', 751, 361, W, H), null, 'as a new widget there is no room at all');
});

test('move: without any GAP-separated translation the widget compacts towards the target instead of staying put', () => {
  const view = denseLayout(), W = 650, H = 375;
  const r = checkMove(view, ['w_1'], 'w_1', 751, 361, W, H);
  assertPos(r[0], 497, 222, 'towards the bottom-right corner');
  checkCommit(view, ['w_1'], 'w_1', r, W, H);
  assertUnmoved(view, checkMove(view, ['w_1'], 'w_1', 495, 167, W, H));
});

test('place and move: a legacy position closer than 14px survives only an unchanged target', () => {
  // w_4 sits 6px left of w_0. Its spot is nearer to the target than any GAP-separated one.
  const view = [wd('w_0', 'm', 203, 0, { group: 'g2' }), wd('w_4', 's', 44, 0)], W = 523, H = 166;
  assertPos(checkPlace(view, 's', 341, 25, W, H, 'w_4'), 36, 13, 'place, changed target');
  assertPos(checkPlace(view, 's', 44, 0, W, H, 'w_4'), 44, 0, 'place, unchanged target');
  const r = checkMove(view, ['w_4'], 'w_4', 341, 25, W, H);
  assertPos(r[0], 36, 13, 'move, changed target');
  checkCommit(view, ['w_4'], 'w_4', r, W, H);
  assertUnmoved(view, checkMove(view, ['w_4'], 'w_4', 44, 0, W, H));
  const nudged = checkMove(view, ['w_4'], 'w_4', 45, 0, W, H)[0];
  assert.ok(gapSeparated(rectOf(nudged), rectOf(view[0])), `a 1px drag must restore the 14px gap, got ${snapshot(nudged)}`);
});

// -------------------------------------------------------------------------------- place: fuzz
test('fuzz place: valid, null only when impossible, GAP-separated, near-optimal, idempotent, no mutation (500 runs)', () => {
  fuzz(31, 500, (rng, record) => {
    const W = int(rng, 140, 700), H = int(rng, 140, 500);
    const view = randomView(rng, W, H, int(rng, 0, 9), { groupP: 0.2, lockP: 0.2 });
    const size = pick(rng, ['s', 's', 'm', 'l', 'xl']), x = int(rng, -200, W + 200), y = int(rng, -200, H + 200);
    const roll = rng(), skipId = roll < 0.3 && view.length ? pick(rng, view).id : (roll < 0.4 ? 'w_ghost' : undefined);
    record({ W, H, view, size, x, y, skipId });
    const p = checkPlace(view, size, x, y, W, H, skipId);
    if (p) assertPos(checkPlace(view, size, p.x, p.y, W, H, skipId), p.x, p.y, 'second call with the previewed position');
  });
});

test('fuzz place: every widget of a valid view keeps its own position (200 runs)', () => {
  fuzz(32, 200, (rng, record) => {
    const W = int(rng, 200, 1600), H = int(rng, 200, 900), view = randomView(rng, W, H, int(rng, 1, 12), { lockP: 0.2 });
    record({ W, H, view });
    for (const w of view) assertPos(ctx.place(view, w.size, w.x, w.y, W, H, w.id), w.x, w.y, w.id);
  });
});

test('fuzz place: resize in place is valid, or null exactly when impossible (150 runs)', () => {
  fuzz(33, 150, (rng, record) => {
    const W = int(rng, 200, 700), H = int(rng, 200, 500), view = randomView(rng, W, H, int(rng, 1, 8));
    record({ W, H, view });
    for (const w of view.slice(0, 3)) for (const size of SIZES) checkPlace(view, size, w.x, w.y, W, H, w.id);
  });
});

// ----------------------------------------------------------------------------- move: scenarios
test('move: null for empty or non-array ids, a foreign or hidden anchor and invalid stages', () => {
  const view = moveLayout(), before = snapshot(view), W = 1600, H = 900;
  const isNull = (label, r) => assert.ok(r === null, `${label}: expected null, got ${snapshot(r)}`);
  for (const ids of [[], null, undefined, 'w_e', 7, {}]) isNull(`ids ${snapshot(ids)}`, ctx.move(view, ids, 'w_e', 500, 500, W, H));
  isNull('anchor not in ids', ctx.move(view, ['w_a', 'w_b'], 'w_e', 500, 500, W, H));
  isNull('anchor not in view', ctx.move(view, ['w_e', 'w_ghost'], 'w_ghost', 500, 500, W, H));
  isNull('empty view', ctx.move([], ['w_e'], 'w_e', 0, 0, W, H));
  for (const [w, h] of [[0, 900], [1600, 0], [-1600, 900], [1600, -900], [NaN, 900], [1600, NaN]]) {
    isNull(`stage ${w}x${h}`, ctx.move(view, ['w_e'], 'w_e', 500, 500, w, h));
  }
  assert.strictEqual(snapshot(view), before, 'move mutated the view');
});

test('move: null as soon as one selected widget is locked', () => {
  const view = moveLayout(), before = snapshot(view), W = 1600, H = 900;
  assert.strictEqual(ctx.move(view, ['w_g'], 'w_g', 500, 500, W, H), null, 'locked anchor');
  assert.strictEqual(ctx.move(view, ['w_e', 'w_g'], 'w_e', 700, 250, W, H), null, 'locked member');
  assert.strictEqual(ctx.move(view, ['w_e', 'w_g'], 'w_e', 600, 100, W, H), null, 'locked member, zero delta');
  assert.strictEqual(ctx.move(view, ['w_a', 'w_b', 'w_c', 'w_d', 'w_e', 'w_g'], 'w_a', 300, 300, W, H), null, 'groups plus a locked widget');
  assert.strictEqual(snapshot(view), before, 'move mutated the view');
});

test('move: null when a selected id is missing from the view, even at a zero delta', () => {
  const view = moveLayout(), before = snapshot(view), W = 1600, H = 900;
  const isNull = (label, r) => assert.ok(r === null, `${label}: expected null, got ${snapshot(r)}`);
  isNull('unknown id last', ctx.move(view, ['w_e', 'w_ghost'], 'w_e', 700, 250, W, H));
  isNull('unknown id first', ctx.move(view, ['w_ghost', 'w_e'], 'w_e', 700, 250, W, H));
  isNull('unknown id among duplicates', ctx.move(view, ['w_e', 'w_ghost', 'w_b', 'w_e', 'w_a', 'w_a'], 'w_e', 700, 250, W, H));
  isNull('unknown id, zero delta', ctx.move(view, ['w_e', 'w_ghost'], 'w_e', 600, 100, W, H));
  isNull('group plus unknown id', ctx.move(view, ['w_a', 'w_b', 'w_ghost'], 'w_a', 300, 300, W, H));
  for (const bad of [null, undefined, '', 7]) isNull(`invalid id ${snapshot(bad)}`, ctx.move(view, ['w_e', bad], 'w_e', 700, 250, W, H));
  assert.strictEqual(snapshot(view), before, 'move mutated the view');
});

test('move: a group with a member hidden by the stage cannot be moved partially', () => {
  // Two locked tiles leave one free cell on 487x153, so only one member of the pair is shown.
  const source = [
    wd('w_left', 's', 0, 0, { locked: true }), wd('w_g1', 's', 600, 0, { group: 'pair' }),
    wd('w_g2', 's', 767, 0, { group: 'pair' }), wd('w_right', 's', 334, 0, { locked: true }),
  ];
  const W = 487, H = 153, view = checkProjection(source, W, H);
  assert.deepStrictEqual(view.map((w) => [w.id, w.x, w.y]), [['w_left', 0, 0], ['w_g1', 167, 0], ['w_right', 334, 0]]);
  for (const [tx, ty] of [[167, 0], [0, 0], [900, 40]]) {
    for (const ids of [['w_g1', 'w_g2'], ['w_g2', 'w_g1']]) {
      assert.strictEqual(ctx.move(view, ids, 'w_g1', tx, ty, W, H), null, `ids ${ids}, target (${tx},${ty})`);
    }
    assert.strictEqual(ctx.move(view, ['w_g1', 'w_g2'], 'w_g2', tx, ty, W, H), null, `hidden anchor, target (${tx},${ty})`);
  }
  // On the stage that shows the whole group the same selection moves as one unit.
  const roomy = checkProjection(source, 1600, 900);
  assert.strictEqual(roomy.length, 4, 'roomy stage: nothing may be omitted');
  assert.strictEqual(checkMove(roomy, ['w_g1', 'w_g2'], 'w_g1', 800, 400, 1600, 900).length, 2);
});

test('move: duplicate ids count once, the result follows view order with new objects', () => {
  const view = moveLayout(), ids = ['w_e', 'w_b', 'w_e', 'w_a', 'w_a'];
  const r = checkMove(view, ids, 'w_e', 700, 250, 1600, 900);
  assert.deepStrictEqual(r.map((m) => m.id), ['w_a', 'w_b', 'w_e']);
  assertSame(r, ctx.move(view, ['w_a', 'w_b', 'w_e'], 'w_e', 700, 250, 1600, 900), 'duplicates must not change the result');
  assert.ok(r[1].group === 'g1' && checkMove(view, ['w_d', 'w_c'], 'w_d', 500, 600, 1600, 900)[1].meta === view[3].meta, 'extra props are kept by reference');
});

test('move: an unchanged target causes no shift, even with legacy neighbours closer than 14px', () => {
  const view = legacyLayout(), W = 1280, H = 720;
  for (const ids of [['w_clock'], ['w_calendar'], ['w_weather', 'w_media'], ['w_clock', 'w_weather', 'w_media']]) {
    for (const anchorId of ids) {
      const a = view.find((w) => w.id === anchorId);
      assertUnmoved(view, checkMove(view, ids, anchorId, a.x, a.y, W, H));
    }
  }
});

test('move: far targets end flush against the stage edges', () => {
  const view = [wd('w_a', 's', 400, 300, { group: 'g' }), wd('w_b', 'm', 567, 300, { group: 'g' })], W = 1600, H = 900;
  const at = (tx, ty) => checkMove(view, ['w_a', 'w_b'], 'w_b', tx, ty, W, H).map((m) => [m.x, m.y]);
  assert.deepStrictEqual(at(-1000, -1000), [[0, 0], [167, 0]], 'top-left');
  assert.deepStrictEqual(at(1e5, 1e5), [[1113, 747], [1280, 747]], 'bottom-right');
  assert.deepStrictEqual(at(-1000, 1e5), [[0, 747], [167, 747]], 'bottom-left');
});

// Sweeps the target 1px at a time (always from the same view, like a drag preview) and checks
// that the anchor follows the stage-clamped target within 12px and never jumps more than 16px.
function sweep(view, ids, anchorId, W, H, targetAt) {
  const selected = view.filter((w) => ids.includes(w.id)), a = view.find((w) => w.id === anchorId);
  const minX = Math.min(...selected.map((w) => w.x)), maxX = Math.max(...selected.map((w) => w.x + dims(w.size).w));
  const minY = Math.min(...selected.map((w) => w.y)), maxY = Math.max(...selected.map((w) => w.y + dims(w.size).h));
  let prev = null;
  for (let t = -40; t <= 560; t++) {
    const [tx, ty] = targetAt(t);
    const raw = ctx.move(view, ids, anchorId, tx, ty, W, H);
    assert.ok(Array.isArray(raw), `target (${tx},${ty}): expected an array, got ${snapshot(raw)}`);
    const m = Array.from(raw).find((e) => e.id === anchorId);
    const cx = a.x + clamp(tx - a.x, -minX, W - maxX), cy = a.y + clamp(ty - a.y, -minY, H - maxY);
    assert.ok(Math.abs(m.x - cx) <= 12 && Math.abs(m.y - cy) <= 12, `target (${tx},${ty}): anchor at (${m.x},${m.y}) is not within 12px of (${cx},${cy})`);
    if (prev) assert.ok(Math.abs(m.x - prev.x) <= 16 && Math.abs(m.y - prev.y) <= 16, `target (${tx},${ty}): jump of (${m.x - prev.x},${m.y - prev.y}) for a 1px step`);
    prev = m;
  }
}

test('move: a single widget follows a 1px diagonal sweep without jumping', () => {
  const view = [wd('w_a', 's', 200, 150)];
  sweep(view, ['w_a'], 'w_a', 640, 480, (t) => [t, t]);
  sweep(view, ['w_a'], 'w_a', 640, 480, (t) => [t, 440 - t]);
});

test('move: a group follows a 1px diagonal sweep without jumping', () => {
  const view = [wd('w_a', 's', 200, 150, { group: 'g' }), wd('w_b', 's', 367, 150, { group: 'g' })];
  sweep(view, ['w_a', 'w_b'], 'w_b', 640, 480, (t) => [t, t]);
  sweep(view, ['w_a', 'w_b'], 'w_a', 640, 480, (t) => [t, 440 - t]);
});

test('move: two groups plus a loose widget move as one rigid selection', () => {
  const view = moveLayout(), ids = ['w_a', 'w_b', 'w_c', 'w_d', 'w_e'];
  for (const [tx, ty] of [[700, 250], [1100, 420], [-300, 50], [5000, 5000], [601, 101]]) {
    assert.strictEqual(checkMove(view, ids, 'w_e', tx, ty, 1600, 900).length, 5, `target (${tx},${ty})`);
  }
});

test('move: magnets give 14px contact and alignment with a neighbour', () => {
  const view = [wd('w_n', 's', 200, 200), wd('w_m', 's', 800, 600)], W = 1600, H = 900;
  assertPos(checkMove(view, ['w_m'], 'w_m', 370, 202, W, H)[0], 367, 200, 'right of the neighbour');
  assertPos(checkMove(view, ['w_m'], 'w_m', 198, 370, W, H)[0], 200, 367, 'below the neighbour');
});

test('move: the preview is idempotent and commits without any further shift', () => {
  const view = moveLayout(), W = 1600, H = 900;
  const drags = [[['w_e'], 'w_e', 1010, 300], [['w_a', 'w_b'], 'w_b', 590, 110], [['w_c', 'w_d'], 'w_c', 3000, -50], [['w_e'], 'w_e', 1283, 240], [['w_f'], 'w_f', 90, 90]];
  for (const [ids, anchorId, tx, ty] of drags) checkCommit(view, ids, anchorId, checkMove(view, ids, anchorId, tx, ty, W, H), W, H);
});

test('move: on a dense stage every tile can drop exactly into the only hole', () => {
  const view = tiling().filter((w) => w.id !== 'w_t1'), W = 487, H = 320; // hole at (167,0)
  for (const tile of view) {
    const r = checkMove(view, [tile.id], tile.id, 167, 0, W, H);
    assertPos(r[0], 167, 0, `${tile.id} dropped on the hole`);
    checkCommit(view, [tile.id], tile.id, r, W, H);
  }
  for (const [tx, ty] of [[1000, -50], [80, 3], [167, 167], [334, 167], [-50, 400]]) {
    checkCommit(view, ['w_t0'], 'w_t0', checkMove(view, ['w_t0'], 'w_t0', tx, ty, W, H), W, H);
  }
});

// --------------------------------------------------------------------------------- move: fuzz
test('fuzz move: rigid, valid, GAP-separated, near-optimal, preview/commit idempotent, no mutation (400 runs)', () => {
  fuzz(41, 400, (rng, record) => {
    const W = int(rng, 300, 700), H = int(rng, 250, 500);
    const view = randomView(rng, W, H, int(rng, 1, 8), { groupP: 0.45, lockP: 0.1 });
    if (!view.length) return;
    const anchor = pick(rng, view), ids = unitIds(view, anchor);
    if (chance(rng, 0.3)) ids.push(...unitIds(view, pick(rng, view))); // second unit, possibly a duplicate
    const ghost = chance(rng, 0.2);
    const tx = int(rng, -150, W + 150), ty = int(rng, -150, H + 150);
    record({ W, H, view, ids, anchorId: anchor.id, tx, ty, ghost });
    if (ghost) { // an id that is not in the view rejects the whole move, wherever it is listed
      const withGhost = ids.slice();
      withGhost.splice(int(rng, 0, ids.length), 0, 'w_ghost');
      const r = ctx.move(view, withGhost, anchor.id, tx, ty, W, H);
      assert.ok(r === null, `a hidden id is selected, expected null, got ${snapshot(r)}`);
    }
    if (view.some((w) => ids.includes(w.id) && w.locked === true)) {
      const r = ctx.move(view, ids, anchor.id, tx, ty, W, H);
      assert.ok(r === null, `a locked widget is selected, expected null, got ${snapshot(r)}`);
      return;
    }
    checkCommit(view, ids, anchor.id, checkMove(view, ids, anchor.id, tx, ty, W, H), W, H);
  });
});

test('fuzz move: a zero delta never shifts anything (200 runs)', () => {
  fuzz(42, 200, (rng, record) => {
    const W = int(rng, 300, 700), H = int(rng, 250, 500), view = randomView(rng, W, H, int(rng, 1, 10), { groupP: 0.45 });
    record({ W, H, view });
    for (const a of view) assertUnmoved(view, checkMove(view, unitIds(view, a), a.id, a.x, a.y, W, H));
  });
});

// -------------------------------------------------------------------------------- performance
test('perf: 200 project + 2000 place/move calls with ~40 widgets on 3840x2160 take < 5s', () => {
  const W = 3840, H = 2160, rng = mulberry32(2026);
  const source = randomView(rng, W, H, 40, { groupP: 0.3, lockP: 0.1 });
  for (const w of source.slice(0, 6)) w.x += 3000; // some stored positions now collide or leave the stage
  const started = process.hrtime.bigint();
  let view = [];
  for (let i = 0; i < 200; i++) view = ctx.project(source, W, H);
  assert.ok(Array.isArray(view) && view.length > 0, 'project returned nothing to work with');
  for (let i = 0; i < 2000; i++) {
    const w = view[int(rng, 0, view.length - 1)], tx = int(rng, -200, W + 200), ty = int(rng, -200, H + 200);
    if (i % 2) ctx.place(view, pick(rng, SIZES), tx, ty, W, H, i % 4 === 1 ? w.id : undefined);
    else ctx.move(view, unitIds(view, w), w.id, tx, ty, W, H);
  }
  const ms = Number(process.hrtime.bigint() - started) / 1e6;
  assert.ok(ms < 5000, `took ${ms.toFixed(0)} ms with ${view.length} widgets`);
  return `${ms.toFixed(0)} ms, ${view.length} widgets`;
});

// ---------------------------------------------------------------------------------------- run
let failed = 0;
if (loadError) console.log(`FAIL load ${file}\n     ${loadError && loadError.message}`);
for (const t of tests) {
  try {
    if (loadError) throw new Error('engine not loaded');
    const note = t.fn();
    console.log(`ok   ${t.name}${typeof note === 'string' ? ` [${note}]` : ''}`);
  } catch (e) {
    failed++;
    const message = String(e && e.message !== undefined ? e.message : e);
    console.log(`FAIL ${t.name}\n     ${message.split('\n').join('\n     ')}`);
  }
}
console.log(`\n${tests.length - failed} passed, ${failed} failed, ${tests.length} total (${file})`);
if (failed) process.exitCode = 1;
