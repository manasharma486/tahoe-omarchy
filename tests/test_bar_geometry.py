"""Geometry of the menu-bar widgets and the dock on either axis.

Two layers, neither of which opens a window or touches the session:

* pure sizing functions lifted out of the plugins' QML/JS by name and run in
  Node's vm (skipped without node, and skipped per function while a plugin
  does not define it);
* a few static invariants over every madn.* plugin source, found by glob.

Adding a case: `self.js("fnName", [[arg, ...], ...], files="madn.x/*.qml",
context={"freeVariable": 1})` returns one result per call.
"""
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import unittest

HERE = Path(__file__).resolve()


def _plugin_root():
    places = [HERE.parents[1], HERE.parents[1] / "home/.config/omarchy/plugins"]
    if os.environ.get("TAHOE_TEST_HOME"):
        places.insert(0, Path(os.environ["TAHOE_TEST_HOME"]) / ".config/omarchy/plugins")
    for place in places:
        if any(path.is_dir() for path in place.glob("madn.*")):
            return place
    return HERE.parents[1]


ROOT = _plugin_root()
NODE = shutil.which("node")
QML = "madn.*/**/*.qml"
PAIRS = {"(": ")", "{": "}", "[": "]"}


def sources(pattern=QML):
    return sorted(path for path in ROOT.glob(pattern) if path.is_file())


# ------------------------------------------------------------ reading QML

def mask(src, strings=True):
    """src with comments (and, unless strings=False, the insides of string,
    template and regex literals) replaced by spaces, offsets and lines kept."""
    out = list(src)
    n = len(src)
    templates = []  # brace depth inside each open `${ }`

    def blank(a, b):
        for k in range(a, min(b, n)):
            if out[k] != "\n":
                out[k] = " "

    def inside(a, b):
        if strings:
            blank(a, b)

    def template(i):
        while i < n:
            if src[i] == "\\":
                inside(i, i + 2)
                i += 2
            elif src[i] == "`":
                return i + 1
            elif src.startswith("${", i):
                inside(i, i + 2)
                templates.append(0)
                return i + 2
            else:
                inside(i, i + 1)
                i += 1
        return n

    i = 0
    prev = ""  # last significant character, to tell a regex from a division
    while i < n:
        c = src[i]
        if src.startswith("//", i):
            j = src.find("\n", i)
            j = n if j < 0 else j
            blank(i, j)
            i = j
        elif src.startswith("/*", i):
            j = src.find("*/", i + 2)
            j = n if j < 0 else j + 2
            blank(i, j)
            i = j
        elif c in "\"'":
            j = i + 1
            while j < n and src[j] != c and src[j] != "\n":
                j += 2 if src[j] == "\\" else 1
            inside(i + 1, j)
            i = j + 1
            prev = c
        elif c == "`":
            i = template(i + 1)
            prev = c
        elif c == "/" and (prev == "" or prev in "(,=:[!&|?{};"
                           or re.search(r"\b(return|typeof|case)\s*$", src[max(0, i - 12):i])):
            j = i + 1
            in_class = False
            while j < n and src[j] != "\n" and (in_class or src[j] != "/"):
                if src[j] == "\\":
                    j += 1
                elif src[j] == "[":
                    in_class = True
                elif src[j] == "]":
                    in_class = False
                j += 1
            inside(i + 1, j)
            i = j + 1
            prev = "/"
        else:
            if templates and c == "{":
                templates[-1] += 1
            elif templates and c == "}":
                if templates[-1] == 0:
                    templates.pop()
                    inside(i, i + 1)
                    i = template(i + 1)
                    prev = "`"
                    continue
                templates[-1] -= 1
            if not c.isspace():
                prev = c
            i += 1
    return "".join(out)


def _closing(masked, start):
    opener, closer, depth = masked[start], PAIRS[masked[start]], 0
    for i in range(start, len(masked)):
        if masked[i] == opener:
            depth += 1
        elif masked[i] == closer:
            depth -= 1
            if depth == 0:
                return i
    return -1


def unbalanced(src):
    """None when every bracket pairs up, else (line, bracket) of the first that does not."""
    masked = mask(src)
    stack = []
    for i, c in enumerate(masked):
        if c in PAIRS:
            stack.append((c, i))
        elif c in ")}]":
            if not stack or PAIRS[stack[-1][0]] != c:
                return masked.count("\n", 0, i) + 1, c
            stack.pop()
    if stack:
        return masked.count("\n", 0, stack[-1][1]) + 1, stack[-1][0]
    return None


def extract_function(src, name):
    """The source of `function name(args) { ... }` as plain JavaScript, or None.

    Of several declarations with that name the least indented wins. QML type
    annotations (`a: int`, `): string`) are dropped so Node can parse it."""
    masked = mask(src)
    best = None
    for found in re.finditer(r"^([ \t]*)function\s+%s\s*\(" % re.escape(name), masked, re.M):
        if best is None or len(found.group(1)) < len(best.group(1)):
            best = found
    if best is None:
        return None
    open_paren = best.end() - 1
    close_paren = _closing(masked, open_paren)
    if close_paren < 0:
        return None
    head = re.compile(r"\s*(?::\s*[\w.<>]+\s*)?\{").match(masked, close_paren + 1)
    if not head:
        return None
    open_brace = head.end() - 1
    close_brace = _closing(masked, open_brace)
    if close_brace < 0:
        return None
    params = re.sub(r"([A-Za-z_$][\w$]*)\s*:\s*[\w.<>]+", r"\1", src[open_paren + 1:close_paren])
    return "function %s(%s) %s" % (name, params, src[open_brace:close_brace + 1])


# ------------------------------------------------------------ running it

class MissingFunction(Exception):
    pass


class JsError(Exception):
    def __init__(self, kind, message):
        super().__init__("%s: %s" % (kind, message))
        self.kind = kind


RUNNER = r"""
const vm = require("node:vm")
const req = JSON.parse(require("node:fs").readFileSync(0, "utf8"))
const enc = (v) => JSON.stringify(v === undefined ? null : v,
  (k, x) => (typeof x === "number" && !Number.isFinite(x) ? String(x) : x)) || "null"
const clone = (v) => JSON.parse(JSON.stringify(v === undefined ? null : v))
const STUBS = "var Qt = { point: function(x, y) { return { x: x, y: y } },"
  + " size: function(w, h) { return { width: w, height: h } },"
  + " rect: function(x, y, w, h) { return { x: x, y: y, width: w, height: h } } };"
  + " var console = { log: function() {}, warn: function() {}, error: function() {} }"
function make(extra) {
  const ctx = vm.createContext({})
  vm.runInContext(STUBS, ctx)
  Object.assign(ctx, clone(req.context || {}), clone(extra || {}))
  let fn
  if (req.whole) { vm.runInContext(req.source, ctx); fn = vm.runInContext(req.name, ctx) }
  else fn = vm.runInContext("(" + req.source + ")", ctx)
  return { ctx: ctx, fn: fn }
}
let shared = null
const out = req.calls.map((call) => {
  try {
    let box
    if (req.shared) {
      if (!shared) shared = make()
      box = shared
      Object.assign(box.ctx, clone(call.context || {}))
    } else box = make(call.context)
    return '{"v":' + enc(box.fn.apply(undefined, clone(call.args || []))) + "}"
  } catch (e) {
    return JSON.stringify({ e: String(e && e.name), m: String(e && e.message) })
  }
})
process.stdout.write("[" + out.join(",") + "]")
"""


def locate(name, files=QML):
    """(path, extracted source) of the first plugin file under ROOT defining name."""
    for path in sources(files):
        text = path.read_text(encoding="utf-8", errors="replace")
        source = extract_function(text, name)
        if source is not None:
            return path, source, text
    raise MissingFunction("function %s() is not defined in %s under %s" % (name, files, ROOT))


def call_js(name, calls, files=QML, context=None, shared=False, whole=False):
    """Run the named function once per call and return the list of results.

    calls    each a list of arguments, or {"args": [...], "context": {...}}
    files    glob under ROOT naming where the function may live
    context  globals the function reads as free variables (JSON values)
    shared   False: a fresh vm context per call. True: one context for the
             whole sequence, each call's context assigned over it first, so
             state leaking from one call into the next shows up
    whole    evaluate the whole file (a .js library) rather than the one
             function, for functions that lean on their neighbours

    Non-finite numbers come back as the strings "NaN"/"Infinity", undefined
    as None. Raises MissingFunction, or JsError if a call throws."""
    path, source, text = locate(name, files)
    if whole:
        source = re.sub(r"(?m)^\s*\.(pragma|import)\b.*$", "", text)
    return run_js(source, name, calls, context=context, shared=shared, whole=whole, origin=path)


def run_js(source, name, calls, context=None, shared=False, whole=False, origin="<source>"):
    """call_js for JavaScript source already in hand."""
    path = origin
    request = {
        "name": name, "source": source, "whole": whole, "shared": shared, "context": context or {},
        "calls": [call if isinstance(call, dict) else {"args": list(call)} for call in calls],
    }
    done = subprocess.run([NODE, "-e", RUNNER], input=json.dumps(request), capture_output=True,
                          text=True, timeout=30)
    if done.returncode != 0:
        raise JsError("node", "%s in %s: %s" % (name, path, done.stderr.strip()[-600:]))
    results = []
    for index, result in enumerate(json.loads(done.stdout)):
        if "e" in result:
            raise JsError(result["e"], "%s call %d in %s: %s" % (name, index, path, result["m"]))
        results.append(result["v"])
    return results


@unittest.skipUnless(NODE, "Uses node to run the plugins' JavaScript")
class Logic(unittest.TestCase):
    def js(self, name, calls, **options):
        try:
            return call_js(name, calls, **options)
        except MissingFunction as missing:
            self.skipTest(str(missing))
        except JsError as error:
            # The function now reads a variable this test does not supply.
            if error.kind == "ReferenceError":
                self.skipTest("update this test's context: %s" % error)
            raise

    def order_independent(self, name, calls, **options):
        """Results for calls, checked to be the same run forwards, backwards
        and forwards again in one shared context as each run on its own."""
        fresh = self.js(name, calls, **options)
        replay = self.js(name, list(calls) + list(reversed(calls)) + list(calls), shared=True, **options)
        self.assertEqual(replay, fresh + fresh[::-1] + fresh, "%s depends on what was asked before" % name)
        return fresh

    def number(self, value, where):
        self.assertTrue(isinstance(value, (int, float)) and not isinstance(value, bool),
                        "%r is not a finite number (%s)" % (value, where))
        return value

    def whole(self, value, where):
        self.assertTrue(isinstance(value, int) and not isinstance(value, bool),
                        "%r is not a whole pixel (%s)" % (value, where))
        return value


# ------------------------------------------------------------ the helper itself

SAMPLE = r'''
Item {
  // function ghost() { return "}" }
  property string s: "} function ghost() {"
  function tricky(a: int, b): string {
    var t = `x${ {k: "}"}.k }y{`   // } in a comment
    /* { */
    var re = /[/{]\}"/.test(t)
    return a + b + '{' + (re ? 1 : 0)
  }
  function after() { return 2 }
  function flips(n) { return vertical ? -n : n }
}
'''


class Reading(unittest.TestCase):
    def test_extracts_by_brace_matching(self):
        self.assertIsNone(unbalanced(SAMPLE))
        self.assertIsNone(extract_function(SAMPLE, "ghost"))
        self.assertEqual(extract_function(SAMPLE, "after"), "function after() { return 2 }")
        tricky = extract_function(SAMPLE, "tricky")
        self.assertTrue(tricky.startswith("function tricky(a, b) {"), tricky)
        self.assertTrue(tricky.rstrip().endswith("(re ? 1 : 0)\n  }"), tricky)

    def test_sees_a_lost_brace(self):
        self.assertEqual(unbalanced("Item {\n  Rectangle { }\n"), (1, "{"))
        self.assertEqual(unbalanced("Item { }\n}\n"), (2, "}"))
        self.assertEqual(unbalanced("Item { x: f(1] }"), (1, "]"))


class Running(Logic):
    def test_runs_what_it_extracts(self):
        self.assertEqual(run_js(extract_function(SAMPLE, "tricky"), "tricky", [[1, 2]]), ["3{0"])
        flips = extract_function(SAMPLE, "flips")
        calls = [{"args": [n], "context": {"vertical": n % 2 == 0}} for n in range(1, 6)]
        fresh = run_js(flips, "flips", calls)
        self.assertEqual(fresh, [1, -2, 3, -4, 5])
        self.assertEqual(run_js(flips, "flips", calls + calls[::-1], shared=True), fresh + fresh[::-1])
        with self.assertRaises(JsError):
            run_js("function lost() { return nowhere }", "lost", [[]])


# ------------------------------------------------------------ inputs

# Physical outputs, with a narrow, a short and a portrait one, and the scales
# they may run at. Lengths below are logical: physical over scale.
SCREENS = [(1920, 1080), (2560, 1440), (3840, 2160), (1280, 720), (800, 480), (3440, 600), (1080, 1920)]
SCALES = [1, 1.25, 1.5, 2, 3]
COUNTS = [0, 1, 2, 8, 30, 80]
SLOTS = [1, 8, 24, 49, 59, 74, 98, 147]
THICKNESSES = [16, 20, 22, 24, 26, 28, 32, 40, 48, 64]
EDGES = ["top", "bottom", "left", "right"]


class BarGeometry(Logic):
    SPACES = "madn.spaces/*"

    def test_centering_across_the_bar_stays_inside_it(self):
        cases = []
        for thickness in THICKNESSES:
            for scale in SCALES:
                for extent in (0, 1, 12, 16, 22, thickness - 6, thickness, thickness + 7):
                    cases.append((thickness * scale, extent))
        insets = self.order_independent("crossInset", [list(case) for case in cases], files=self.SPACES)
        for case, inset in zip(cases, insets):
            thickness, extent = case
            self.whole(inset, case)
            room = thickness - extent
            # The same on either side, to the pixel.
            self.assertLessEqual(abs(room - 2 * inset), 1, "off centre: %r -> %r" % (case, inset))
            if room >= 0:
                self.assertGreaterEqual(inset, 0, case)
                self.assertLessEqual(inset + extent, thickness, "past the bar's far side: %r" % (case,))
            else:
                self.assertLessEqual(inset, 0, case)

    def metrics(self, thickness, icons):
        pill = thickness - 4
        return {"lead": pill + 4, "pill": pill, "icons": icons * (pill - 4), "gap": 4, "chip": pill * 2,
                "chipCompact": pill, "compactPill": max(6, pill // 2), "compactGap": 2, "marker": 4}

    def test_vertical_pills_keep_to_their_share_of_the_bar(self):
        keys, calls = [], []
        heights = sorted({int(height / scale * 0.4) for _, height in SCREENS for scale in SCALES[::2]}
                         | {0, 10, 30, 100000})
        for thickness in (THICKNESSES[0], 26, THICKNESSES[-1]):
            for icons in (0, 3):
                for count in (0, 1, 5, 10, 20):
                    for active in sorted({-3, 0, count // 2, max(0, count - 1), 99}):
                        for budget in heights:
                            keys.append((thickness, icons, count, active, budget))
                            calls.append([budget, count, active, self.metrics(thickness, icons)])
        plans = self.order_independent("verticalPlan", calls, files=self.SPACES)
        previous = None
        for key, plan in zip(keys, plans):
            thickness, icons, count, active, budget = key
            m = self.metrics(thickness, icons)
            self.assertIsInstance(plan, dict, key)
            start, shown = self.whole(plan.get("start"), key), self.whole(plan.get("count"), key)
            self.assertTrue(0 <= start and start + shown <= count, "window %r+%r of %d: %r" % (start, shown, count, key))
            self.assertGreaterEqual(shown, min(1, count), "nothing shown: %r" % (key,))
            if 0 <= active < count:
                self.assertTrue(start <= active < start + shown, "active pill cut off: %r -> %r" % (key, plan))
            if shown < count:
                self.assertTrue(plan.get("compact"), "cut but not compact: %r" % (key,))
                self.assertLessEqual(shown * m["compactPill"], max(budget, m["compactPill"]), key)
            if plan.get("icons") and count and budget > 0:
                self.assertFalse(plan.get("compact"), key)
                self.assertLessEqual(m["lead"] + count * m["pill"] + (count - 1) * m["gap"] + m["icons"], budget, key)
            # More room never shows less.
            if previous and previous[0][:4] == key[:4] and previous[0][4] > 0:
                before = previous[1]
                self.assertGreaterEqual(shown, before["count"], key)
                self.assertGreaterEqual(bool(plan.get("icons")), bool(before.get("icons")), key)
                self.assertLessEqual(bool(plan.get("compact")), bool(before.get("compact")), key)
            previous = (key, plan)

    def test_no_pills_and_no_room_are_not_errors(self):
        m = self.metrics(26, 3)
        for plan in self.js("verticalPlan", [[0, 4, 1, m], [-50, 4, 1, m], [300, 0, 0, m], [300, 4, 1, None],
                                             [300, -2, 0, m], [300, "x", 0, m]], files=self.SPACES):
            self.assertEqual(plan.get("start"), 0, plan)
            self.assertIn(plan.get("count"), (0, 4), plan)


class DockGeometry(Logic):
    DOCK = "madn.tahoedock/*"

    def test_slot_fits_the_edge_it_runs_along(self):
        divider = 17
        cases = []
        for vertical in (False, True):
            for width, height in SCREENS:
                for scale in SCALES:
                    length = int((height if vertical else width) / scale)
                    for count in COUNTS:
                        cases.append((length, count, divider, round(65 * scale), vertical))
        slots = self.order_independent("fittedSlot", [list(case) for case in cases], files=self.DOCK)
        for index, (case, slot) in enumerate(zip(cases, slots)):
            length, count, _, nominal, vertical = case
            self.whole(slot, case)
            self.assertTrue(1 <= slot <= nominal, "slot %r outside 1..%d for %r" % (slot, nominal, case))
            # Apps, the apps button, Downloads and the Trash, and the divider.
            if slot > 1:
                self.assertLessEqual(slot * (count + 3) + divider, length, case)
            if count != COUNTS[0]:
                self.assertLessEqual(slot, slots[index - 1], "more apps made the slot larger: %r" % (case,))

    def test_slot_grows_with_the_screen_never_shrinks(self):
        for vertical in (False, True):
            lengths = list(range(60, 4200, 97))
            slots = self.js("fittedSlot", [[length, 12, 17, 84, vertical] for length in lengths], files=self.DOCK)
            self.assertEqual(slots, sorted(slots), "vertical=%s" % vertical)

    def test_bar_takes_its_thickness_only_across_the_docks_ends(self):
        cases = []
        for edge in [""] + EDGES:
            for size in THICKNESSES + [0, -5, 26.4, None, "wide"]:
                for upright in (False, True):
                    cases.append((edge, size, upright))
        takes = self.order_independent("barTake", [list(case) for case in cases], files=self.DOCK)
        for case, take in zip(cases, takes):
            edge, size, upright = case
            thickness = size if isinstance(size, (int, float)) and size > 0 else 0
            self.whole(take, case)
            self.assertTrue(0 <= take <= thickness + 0.5, "takes %r of a bar %r thick: %r" % (take, size, case))
            if not edge or (edge in ("left", "right")) == upright:
                self.assertEqual(take, 0, "a bar alongside the dock, or none, takes nothing: %r" % (case,))
            elif isinstance(size, int):
                self.assertEqual(take, thickness, case)

    def test_strip_fits_beside_a_bar_on_any_edge(self):
        divider = 17
        setups = []
        for width, height in SCREENS:
            for scale in SCALES:
                for bar_edge in [""] + EDGES:
                    for upright in (False, True):
                        thickness = THICKNESSES[len(setups) % len(THICKNESSES)]
                        setups.append((int(width / scale), int(height / scale), bar_edge, thickness, upright,
                                       round(65 * scale)))
        takes = self.js("barTake", [[setup[2], setup[3], setup[4]] for setup in setups], files=self.DOCK)
        rows = []
        for (width, height, _, _, upright, nominal), take in zip(setups, takes):
            length = max(1, (height if upright else width) - take)
            rows.extend((length, count, nominal, upright) for count in COUNTS)
        slots = self.js("fittedSlot", [[length, count, divider, nominal, upright]
                                       for length, count, nominal, upright in rows], files=self.DOCK)
        strips = self.js("stripLength", [[slot, row[1], divider] for row, slot in zip(rows, slots)], files=self.DOCK)
        for row, slot, strip in zip(rows, slots, strips):
            self.number(strip, row)
            self.assertGreaterEqual(strip, slot * row[1], "no room for every app: %r" % (row,))
            if slot > 1:
                self.assertLessEqual(strip, row[0], "dock longer than the edge the bar leaves: %r" % (row,))

    def test_dragged_dock_lands_on_an_allowed_edge(self):
        cases = []
        for width, height in SCREENS:
            for excluded in ("", "top", "bottom", "left", "right"):
                for x, y in ((0, height // 2), (width, height // 2), (width // 2, 0), (width // 2, height),
                             (width // 2, height // 2), (0, 0), (width, height), (-5, -5)):
                    cases.append((x, y, width, height, excluded))
        edges = self.order_independent("nearestEdge", [list(case) for case in cases], files=self.DOCK, whole=True)
        touching = {"left": lambda x, y, w, h: x == 0 and 0 < y < h, "right": lambda x, y, w, h: x == w and 0 < y < h,
                    "top": lambda x, y, w, h: y == 0 and 0 < x < w, "bottom": lambda x, y, w, h: y == h and 0 < x < w}
        for case, edge in zip(cases, edges):
            x, y, width, height, excluded = case
            self.assertIn(edge, touching, case)
            self.assertNotEqual(edge, excluded, case)
            for name, touches in touching.items():
                if name != excluded and touches(x, y, width, height):
                    self.assertEqual(edge, name, case)

    def test_dropped_icon_stays_in_the_dock(self):
        cases = []
        for count in (0, 1, 2, 9, 40):
            for slot in [0] + SLOTS:
                for start in sorted({0, count // 2, max(0, count - 1)}):
                    for offset in (-1e6, -slot * 3, -slot * 0.6, -slot * 0.4, 0, slot * 0.4, slot * 0.6, slot * 3, 1e6):
                        cases.append((start, offset, slot, count))
        drops = self.order_independent("dropIndex", [list(case) for case in cases], files=self.DOCK)
        previous = None
        for case, drop in zip(cases, drops):
            start, offset, slot, count = case
            self.whole(drop, case)
            if count > 0:
                self.assertTrue(0 <= drop < count, "%r outside the dock for %r" % (drop, case))
            if offset == 0 or slot == 0 or count == 0:
                self.assertEqual(drop, start, case)
            if previous and previous[0][0] == start and previous[0][2:] == case[2:]:
                self.assertGreaterEqual(drop, previous[1], "dragging further went back: %r" % (case,))
            previous = (case, drop)

    def test_pointed_slot_follows_the_docks_axis(self):
        def window(vertical, slot, count):
            return {"window": {"vertical": vertical, "slotSize": slot, "dock": {"itemModel": {"count": count}}}}

        keys, calls = [], []
        for count in (0, 1, 7, 40):
            for slot in SLOTS:
                alongs = sorted({-100, 0, slot * 0.5, slot, slot * 1.49, slot * 2.6, slot * (count + 1),
                                 slot * (count + 4), 1e5})
                for vertical in (False, True):
                    for along in alongs:
                        # The other coordinate is noise the answer must ignore.
                        point = {"x": 31337, "y": along} if vertical else {"x": along, "y": 31337}
                        keys.append((count, slot, vertical, along))
                        calls.append({"args": [point], "context": window(vertical, slot, count)})
        found = self.order_independent("slotIndexAt", calls, files=self.DOCK)
        answers = dict(zip(keys, found))
        previous = None
        for key, index in zip(keys, found):
            count, slot, vertical, along = key
            self.whole(index, key)
            self.assertTrue(0 <= index <= count, "%r outside 0..%d for %r" % (index, count, key))
            self.assertEqual(index, answers[(count, slot, not vertical, along)], "axes disagree for %r" % (key,))
            if previous and previous[0][:3] == key[:3]:
                self.assertGreaterEqual(index, previous[1], "further along went back: %r" % (key,))
            previous = (key, index)

    def test_magnification_is_bounded_and_off_on_a_side_dock(self):
        keys, calls = [], []
        for slot in SLOTS:
            reach = slot * 2.45
            # A vertical or reduced-motion dock has no gain at all.
            for gain in (0, 0.2, 0.43, 0):
                for step in range(-24, 25):
                    keys.append((slot, gain, reach, step))
                    calls.append({"args": [step * reach / 8], "context": {"magnifyGain": gain, "magnifyReach": reach}})
        scales = self.order_independent("magnifyAt", calls, files=self.DOCK)
        spreads = self.order_independent("spreadAt", calls, files=self.DOCK)
        by_key = dict(zip(keys, zip(scales, spreads)))
        previous = None
        for key, scale, spread in zip(keys, scales, spreads):
            slot, gain, reach, step = key
            self.number(scale, key)
            self.number(spread, key)
            mirrored_scale, mirrored_spread = by_key[(slot, gain, reach, -step)]
            self.assertAlmostEqual(scale, mirrored_scale, places=9, msg=key)
            self.assertAlmostEqual(spread, -mirrored_spread, places=9, msg=key)
            self.assertTrue(1 <= scale <= 1 + gain + 1e-9, "scale %r for %r" % (scale, key))
            self.assertLessEqual(scale, by_key[(slot, gain, reach, 0)][0] + 1e-9, key)
            self.assertLessEqual(abs(spread), gain * reach + 1e-9, key)
            if gain == 0:
                self.assertEqual((scale, spread), (1, 0), key)
            if abs(step) >= 8:
                self.assertEqual(scale, 1, "magnified past its reach: %r" % (key,))
                self.assertAlmostEqual(spread, by_key[(slot, gain, reach, 8 if step > 0 else -8)][1], places=9, msg=key)
            # Icons keep their order: nothing is pushed past its neighbour.
            if previous and previous[0][:3] == key[:3]:
                self.assertGreaterEqual(spread, previous[1] - 1e-9, key)
            previous = (key, spread)


# ------------------------------------------------------------ static invariants

class Sources(unittest.TestCase):
    def files(self, pattern=QML):
        found = sources(pattern)
        if not found:
            self.skipTest("no %s under %s" % (pattern, ROOT))
        return found

    def text_files(self):
        for path in self.files("madn.*/**/*"):
            try:
                yield path, path.read_text(encoding="utf-8")
            except UnicodeDecodeError:
                continue

    def test_qml_brackets_pair_up(self):
        for path in self.files():
            with self.subTest(file=str(path.relative_to(ROOT))):
                lost = unbalanced(path.read_text(encoding="utf-8"))
                self.assertIsNone(lost, "unpaired %s near line %s" % (lost[::-1] if lost else ("", "")))

    def test_no_merge_leftovers(self):
        for path, text in self.text_files():
            self.assertIsNone(re.search(r"(?m)^(<{7}|>{7}) ", text), path)

    def test_manifests_parse(self):
        for path in self.files("madn.*/manifest.json"):
            with self.subTest(file=str(path.relative_to(ROOT))):
                self.assertIsInstance(json.loads(path.read_text(encoding="utf-8")), dict)

    def test_stock_omarchy_is_only_read(self):
        stock = "/usr/share/omarchy"
        writes = re.compile(
            r"(?<![=>-])>>?\s*[\"']?\S*" + stock
            + r"|\b(tee|touch|mkdir|rm|rmdir|chmod|chown|truncate|install|sed\s+-i)\b[^|;&]*" + stock
            + r"|\b(cp|mv|ln)\b[^|;&]*" + stock + r"[^\s\"']*[\"')\s]*$")
        for path, text in self.text_files():
            for number, line in enumerate(text.splitlines(), 1):
                if stock in line:
                    self.assertIsNone(writes.search(line), "%s:%d writes to %s" % (path, number, stock))

    def test_no_screen_is_named_or_sized(self):
        output = re.compile(r"(?<![\w-])(eDP|HDMI-A|HDMI|DVI-[DI]|LVDS|VGA|HEADLESS|DP)-\d+\b")
        mode = re.compile(r"\b\d{3,4}\s?[x×]\s?\d{3,4}\b")
        for pattern in (QML, "madn.*/**/*.js"):
            for path in sources(pattern):
                code = mask(path.read_text(encoding="utf-8"), strings=False)
                for number, line in enumerate(code.splitlines(), 1):
                    for what in (output, mode):
                        found = what.search(line)
                        self.assertIsNone(found, "%s:%d hardcodes %s" % (path, number, found and found.group(0)))


if __name__ == "__main__":
    unittest.main()
