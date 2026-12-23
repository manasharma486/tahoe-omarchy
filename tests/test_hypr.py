"""Exercise Tahoe bindings and title bars with a fake compositor and isolated home."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


LUA = """
local function noop() end
local opened, layout_changed, reloaded, deferred
local windows = {}
local bars, bindings, actions = {}, {}, {}
local function bind(key, description, dispatcher) bindings[key] = dispatcher end
o = { bind = bind, rebind = bind, window = noop }
hl = {
  on = function(event, callback)
    if event == "window.open" then opened = callback end
    if event == "monitor.layout_changed" then layout_changed = callback end
    if event == "config.reloaded" then reloaded = callback end
  end,
  timer = function(callback, options)
    assert(not deferred and options.type == "oneshot" and options.timeout > 0)
    deferred = callback
  end,
  get_windows = function(filters)
    assert(filters.mapped and filters.floating)
    -- Include stale handles to exercise the callback's second eligibility check.
    return windows
  end,
  config = function(c)
    if c.plugin and c.plugin.hyprbars.bar_color then bars = c.plugin.hyprbars end
  end,
  curve = noop, animation = noop, layer_rule = noop, exec_cmd = noop, get_config = noop,
  plugin = { hyprbars = { add_button = noop } },
  dispatch = function(action) table.insert(actions, action) end,
  dsp = {
    global = function(name) return name end,
    window = {
      fullscreen = function(spec) return spec.mode end,
      cycle_next = function(opts) return opts.next and "next" or "prev" end,
      bring_to_top = function() return "raise" end,
      resize = function(spec)
        assert(spec.relative == false)
        return (spec.window.id or "") .. spec.x .. "x" .. spec.y
      end,
      center = function(spec) return (spec.window.id or "") .. "center" end
    }
  }
}

-- Use a simulated /proc so stale, reused, and valid PIDs are deterministic.
local open = io.open
function io.open(path, mode)
  if path:match("^/proc/") then path = os.getenv("HOME") .. path end
  return open(path, mode)
end

local theme = dofile(arg[1])
theme.before()
theme.after()
assert(bindings["SUPER + D"] == "maximized", "Super+D must respect the Always dock area")
print("background=" .. bars.bar_color)
print("foreground=" .. bars.col.text)
print("font=" .. bars.bar_text_font)
bindings["ALT + TAB"]()
bindings["ALT + SHIFT + TAB"]()
print("actions=" .. table.concat(actions, ","))
actions = {}
local m = {width = 1920, height = 1080, scale = 1.2, reserved = {bottom = 60}}
local w = {class = "tahoe-settings", monitor = m, size = {x = 940, y = 660}}
opened(w)
print("large=" .. table.concat(actions, ","))
m.width, m.height, m.scale = 1280, 720, 1.5
opened(w)
print("compact=" .. table.concat(actions, ","))
actions = {}
w.class = "pcmanfm-qt"
m.transform = 1
opened(w)
print("portrait=" .. table.concat(actions, ","))
actions = {}
w.class = "other"
opened(w)
print("unrelated=" .. table.concat(actions, ","))

actions = {}
local output = {width = 1920, height = 1080, scale = 1, reserved = {top = 32, bottom = 60}}
local function existing(id, class)
  local item = {id = id .. ":", class = class or "pcmanfm-qt", monitor = output,
    mapped = true, floating = true, fullscreen = 0, fullscreen_client = 0,
    size = {x = 980, y = 610}}
  table.insert(windows, item)
  return item
end
local finder = existing("finder")
local settings = existing("settings", "tahoe-settings")
settings.size = {x = 940, y = 660}
settings.monitor = {width = 1024, height = 1440, scale = 1.5, transform = 1,
                    reserved = {left = 60, right = 20, top = 32}}
existing("normal").size = {x = 600, y = 300}
existing("edge").size = {x = 840, y = 350}
existing("other", "unrelated")
existing("tiled").floating = false
existing("unmapped").mapped = false
existing("hidden").hidden = true
existing("full").fullscreen = 2
existing("zoom").fullscreen = 1
existing("client").fullscreen_client = 1
existing("detached").monitor = nil
existing("disabled").monitor = {width = 320, height = 300, scale = 1, enabled = false}
local gone = existing("gone")
layout_changed()
-- A reload replaces the Lua runtime and cancels its original timer.
theme.after()
deferred = nil
reloaded()
layout_changed()
assert(#actions == 0, "layout callback ran before monitor state settled")
gone.mapped = false
output.width, output.height, output.scale = 1280, 720, 1.5
deferred()
print("refit=" .. table.concat(actions, ","))
actions, deferred = {}, nil
finder.size = {x = 829, y = 332}
settings.size = {x = 856, y = 594}
layout_changed()
deferred()
print("settled=" .. table.concat(actions, ","))
print("overview=" .. bindings["SUPER + UP"])
print("notifications=" .. bindings["SUPER + N"])
"""


@unittest.skipUnless(shutil.which("lua"), "Lua interpreter required")
class Hyprland(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.home = Path(temp.name)
        self.env = {"HOME": temp.name, "XDG_RUNTIME_DIR": temp.name, "PATH": temp.name + ":/usr/bin"}
        self.palette = self.home / ".local/state/omarchy/current/theme/colors.toml"
        self.palette.parent.mkdir(parents=True)
        default = Path(__file__).resolve().parents[1] / "home/.config/hypr/tahoe.lua"
        self.config = Path(os.environ.get("TAHOE_HYPR_CONFIG", default))

    def load(self):
        result = subprocess.run(["lua", "-", self.config], env=self.env, check=True,
                                input=LUA, text=True, stdout=subprocess.PIPE)
        return dict(line.split("=", 1) for line in result.stdout.splitlines())

    def test_palette_on_reload(self):
        self.assertEqual(self.load()["background"], "rgb(292b32)")
        for mode, bg, fg in (("light", "eef1f7", "1b2535"), ("dark", "292b32", "f5f5f7")):
            self.palette.write_text("# test\n mode = " + json.dumps(mode) + "\n")
            loaded = self.load()
            self.assertEqual(loaded["background"], f"rgb({bg})")
            self.assertEqual(loaded["foreground"], f"rgb({fg})")

    def test_relocated_typeface(self):
        data = self.home / "fonts and icons"
        font = data / "fonts/Inter/Inter-Regular.ttf"
        font.parent.mkdir(parents=True)
        font.touch()
        self.env["XDG_DATA_HOME"] = str(data)
        self.assertEqual(self.load()["font"], "Inter")

    def test_scaled_displays(self):
        loaded = self.load()
        self.assertEqual(loaded["large"], "")
        self.assertEqual(loaded["compact"], "829x364,center")
        self.assertEqual(loaded["portrait"], "456x660,center")
        self.assertEqual(loaded["unrelated"], "")

    def test_refit_existing_windows_on_layout_change(self):
        loaded = self.load()
        self.assertEqual(loaded["refit"], "finder:829x332,finder:center,settings:856x594,settings:center")
        self.assertEqual(loaded["settled"], "")

    def test_switcher(self):
        marker = self.home / "tahoe-switcher.pid"
        process = self.home / "proc/123/comm"
        process.parent.mkdir(parents=True)
        fallback = "next,raise,prev,raise"
        self.assertEqual(self.load()["actions"], fallback)
        for value in ("", "invalid", "123"):
            marker.write_text(value)
            self.assertEqual(self.load()["actions"], fallback)
        process.write_text("other\n")
        self.assertEqual(self.load()["actions"], fallback)
        process.write_text("qs\n")
        self.assertEqual(self.load()["actions"], "tahoe:switcher-next,tahoe:switcher-prev")

    def test_panel_fallback(self):
        loaded = self.load()
        for name in ("tahoe-shell", "desktop-search", "omarchy-shell"):
            command = self.home / name
            command.write_text('#!/bin/sh\n' + (
                'echo "$REPLY_TEXT"\nexit "$STATUS"\n' if name == "tahoe-shell"
                else 'echo "${0##*/} $*"\n'))
            command.chmod(0o755)
        for key, fallback in (("overview", "desktop-search windows"),
                              ("notifications", "omarchy-shell notifications showHistory")):
            for status, reply, expected in (("0", "", ""), ("0", "ok", ""),
                                             ("0", "Target not found.", fallback), ("1", "", fallback)):
                result = subprocess.check_output(["/bin/sh", "-c", loaded[key]], text=True,
                                                 env=dict(self.env, REPLY_TEXT=reply, STATUS=status))
                self.assertEqual(result.strip(), expected)


if __name__ == "__main__":
    unittest.main()
