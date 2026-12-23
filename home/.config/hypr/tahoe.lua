-- Tahoe desktop: the macOS look and its launcher bindings.
--
-- hyprland.lua calls before() ahead of Omarchy's toggles and after() at the very
-- end, so the values here win over looknfeel.lua, the theme and the toggles.
-- Window look (gaps, border, rounding, shadow, blur, title bars) is set here and
-- nowhere else. looknfeel.lua holds behaviour and the rest of the animations.

local M = {}

local function installed(relative)
  local data = os.getenv("XDG_DATA_HOME")
  if not data or data:sub(1, 1) ~= "/" then data = (os.getenv("HOME") or "") .. "/.local/share" end
  local f = io.open(data .. "/" .. relative, "r")
  if not f then return false end
  f:close()
  return true
end

-- Use the window's own display and logical work area, even when unfocused.
local function fit_window(window, existing)
  if window.class ~= "pcmanfm-qt" and window.class ~= "tahoe-settings" then return end
  local m = window.monitor
  if not m or m.enabled == false or not m.width or not m.height or not m.scale or m.scale <= 0 then return end
  local w, h = m.width, m.height
  if (m.transform or 0) % 2 == 1 then w, h = h, w end
  local reserved = type(m.reserved) == "table" and m.reserved or {}
  w = math.floor(w / m.scale) - (reserved.left or 0) - (reserved.right or 0)
  h = math.floor(h / m.scale) - (reserved.top or 0) - (reserved.bottom or 0)
  local size = window.size
  if type(size) ~= "table" or not size.x or not size.y then return end
  -- Keep an existing window's chosen size if it fits, even in the opening margins.
  local titlebar = hl.plugin and hl.plugin.hyprbars and 30 or 0
  if existing == true and size.x <= w and size.y + titlebar <= h then return end
  w, h = w - 24, h - 56
  if w < 1 or h < 1 or (size.x <= w and size.y <= h) then return end
  hl.dispatch(hl.dsp.window.resize({
    window = window, relative = false, x = math.min(size.x, w), y = math.min(size.y, h),
  }))
  hl.dispatch(hl.dsp.window.center({ window = window }))
end

-- Omarchy adds its own title bar buttons while its defaults load. They are held
-- back so after() can add the traffic lights in their place.
local function hold(bars)
  if bars and not bars.tahoe_add then
    bars.tahoe_add = bars.add_button
    bars.add_button = function() end
  end
end

-- Before require("default.hypr.toggles").
function M.before()
  if not hl.plugin then return end
  hold(hl.plugin.hyprbars)
  if not hl.plugin.tahoe_load then
    local load = hl.plugin.load
    hl.plugin.tahoe_load = load
    hl.plugin.load = function(...)
      local result = load(...)
      hold(hl.plugin.hyprbars)
      return result
    end
  end
end

-- Omarchy writes the palette before its normal Hyprland reload. Read the
-- applied mode on every load, regardless of the theme folder's name.
local function light_theme()
  local file = io.open(os.getenv("HOME") .. "/.local/state/omarchy/current/theme/colors.toml", "r")
  if not file then return false end
  for line in file:lines() do
    local mode = line:match([=[^%s*mode%s*=%s*["'](%a+)["']]=])
    if mode then
      file:close()
      return mode == "light"
    end
  end
  file:close()
  return false
end

-- At the end of hyprland.lua.
function M.after()
  hl.config({
    general = {
      gaps_in = 5, gaps_out = 10, border_size = 1, layout = "dwindle",
      col = { active_border = "rgba(ffffff30)", inactive_border = "rgba(ffffff18)" },
    },
    decoration = {
      rounding = 12, rounding_power = 2,
      inactive_opacity = 1, active_opacity = 1, dim_inactive = false,
      shadow = {
        enabled = true, range = 36, render_power = 3,
        color = "rgba(00000070)", color_inactive = "rgba(00000038)",
      },
      blur = {
        enabled = true, size = 4, passes = 2, new_optimizations = true,
        contrast = 0.95, brightness = 0.95,
        vibrancy = 0.16, vibrancy_darkness = 0.10, noise = 0.012,
      },
    },
    layout = { single_window_aspect_ratio = { 0, 0 } },
  })
  hl.curve("tahoeEase", { type = "bezier", points = { { 0.22, 1 }, { 0.36, 1 } } })
  hl.animation({ leaf = "windowsIn", enabled = true, speed = 2.6, bezier = "tahoeEase", style = "popin 96%" })
  hl.animation({ leaf = "workspaces", enabled = true, speed = 3, bezier = "tahoeEase", style = "slide" })

  -- Windows float (the default workspace layout is floating, see the repo's
  -- install script) and carry a title bar with the traffic lights on the left.
  -- Super + T tiles one window.
  local bars = hl.plugin and hl.plugin.hyprbars
  if bars then
    local light = light_theme()
    hl.config({ plugin = { hyprbars = {
      bar_height = 30, bar_color = light and "rgb(eef1f7)" or "rgb(292b32)",
      col = { text = light and "rgb(1b2535)" or "rgb(f5f5f7)" },
      bar_text_font = installed("fonts/Inter/Inter-Regular.ttf") and "Inter" or "sans-serif", bar_text_size = 12, bar_text_weight = "bold", bar_text_align = "center",
      bar_title_enabled = true, bar_buttons_alignment = "left", bar_padding = 11, bar_button_padding = 8,
      button_rounding = -1, icon_on_hover = true,
    } } })
    if hl.get_config("plugin.hyprbars.bar_app_icon") ~= nil then
      hl.config({ plugin = { hyprbars = { bar_app_icon = false } } })
    end
    local window = [[window = "address:%WINDOW%"]]
    local add = bars.tahoe_add or bars.add_button
    for _, b in ipairs({
      { "rgb(ff5f57)", "×", "hyprctl dispatch 'hl.dsp.window.close({ " .. window .. " })'" },
      { "rgb(febc2e)", "−", "omarchy-hyprland-window-minimize %WINDOW%" },
      { "rgb(28c840)", "+", "hyprctl dispatch 'hl.dsp.window.fullscreen({ mode = \"maximized\", action = \"toggle\", " .. window .. " })'" },
    }) do
      add({ bg_color = b[1], fg_color = "rgb(3a1210)", size = 13, icon = b[2], action = b[3] })
    end
  end

  -- The cursor theme is set at runtime only, so it is set again at each login.
  if installed("icons/WhiteSur-cursors/index.theme") then
    hl.exec_cmd([=[
      size=$(gsettings get org.gnome.desktop.interface cursor-size 2>/dev/null)
      case "$size" in ""|*[!0-9]*) size=$XCURSOR_SIZE ;; esac
      case "$size" in ""|*[!0-9]*) exit 0 ;; esac
      hyprctl setcursor WhiteSur-cursors "$size"
    ]=])
  end
  if hl.on then
    hl.on("window.open", fit_window)
    -- Coalesce a burst of output changes and read fresh window handles
    -- after the compositor has applied scale, rotation and reservations.
    local pending = false
    local function check_layout()
      if pending then return end
      pending = true
      hl.timer(function()
        pending = false
        for _, window in ipairs(hl.get_windows({ mapped = true, floating = true })) do
          if window.mapped and window.floating and not window.hidden
              and (window.fullscreen or 0) == 0 and (window.fullscreen_client or 0) == 0 then
            fit_window(window, true)
          end
        end
      end, { type = "oneshot", timeout = 120 })
    end
    hl.on("monitor.layout_changed", check_layout)
    -- A scale change can reload Lua before the first timer fires.
    hl.on("config.reloaded", check_layout)
  end

  -- Quickshell can exit successfully with "Target not found." for an
  -- unloaded module. Accept only the normal void reply or explicit "ok".
  local function toggle_panel(target, fallback)
    return 'reply=$(timeout 2s tahoe-shell ipc ' .. target ..
      ' toggle 2>&1) && { test -z "$reply" || test "$reply" = ok; } || ' .. fallback
  end

  -- Finder (pcmanfm-qt), the command menu and Spotlight.
  o.window("pcmanfm-qt", { float = true, center = true, size = { 980, 610 } })
  local function finder(downloads)
    local path = downloads and [[dir=$(xdg-user-dir DOWNLOAD 2>/dev/null); ]] or [[dir="$HOME"; ]]
    return path .. [=[
      [ -d "$dir" ] || dir="$HOME"
      if command -v pcmanfm-qt >/dev/null && command -v tahoe-files >/dev/null; then
        exec tahoe-files "$dir"
      elif command -v folio >/dev/null; then
        exec folio "$dir"
      else
        exec xdg-open "$dir"
      fi
    ]=]
  end
  -- Maximize inside usable screen bounds, leaving the bar and Always dock visible.
  o.rebind("SUPER + D", "Maximize window", hl.dsp.window.fullscreen({ mode = "maximized" }))
  o.rebind("SUPER + E", "Finder", finder(false))
  o.rebind("SUPER + SPACE", "Omarchy command menu", "tahoe-menu")
  o.rebind("SUPER + SHIFT + SPACE", "Spotlight", "desktop-search")
  o.rebind("SUPER + UP", "Show all windows", toggle_panel("overview", "desktop-search windows"))
  o.rebind("SUPER + Y", "Quick Look", "tahoe-quicklook")
  o.rebind("SUPER + SHIFT + A", "Applications", "omarchy menu toggle apps")
  o.rebind("SUPER + SHIFT + H", "Home", finder(false))
  o.rebind("SUPER + SHIFT + D", "Downloads", finder(true))
  hl.layer_rule({ match = { namespace = "^tahoe-command-menu$" }, blur = true, ignore_alpha = 0.32, no_anim = true })
  hl.layer_rule({ match = { namespace = "^tahoe-search$" }, blur = true, ignore_alpha = 0.1 })
  -- The bar's clock is madn.clock, so the calendar binding follows it.
  o.rebind("SUPER + CTRL + ALT + D", "Calendar", { panel = "madn.clock" })

  -- Frost the visible menu cards, leaving transparent overlay areas clear.
  hl.layer_rule({ match = { namespace = "^(madn-apple-menu|omarchy-keyboard-panel|omarchy-menu)$" }, blur = true, ignore_alpha = 0.3 })

  -- >>> tahoe-shell layer rules (~/.local/share/tahoe/shell) >>>
  -- Its glass is a flat translucent fill; the blur behind it comes from here.
  -- A surface may add an output name to its namespace.
  -- Other tahoe-shell namespaces (tahoe-desktop, ...) are deliberately not blurred.
  hl.layer_rule({ match = { namespace = "^tahoe-(notch|switcher|notifcenter|widgets|overview|quicklook)(-.*)?$" }, blur = true, ignore_alpha = 0.15 })
  -- <<< tahoe-shell layer rules <<<

  -- >>> tahoe-shell bindings and window rules >>>
  -- Dispatch synchronously so a fast Alt release cannot beat the Tab press.
  -- A missing global shortcut still reports success. Check the module marker
  -- and its owner before dispatching, including after a Quickshell crash.
  local function first_line(path)
    local file = io.open(path, "r")
    if not file then return nil end
    local value = file:read("*l")
    file:close()
    return value
  end
  local function cycle(forward)
    return function()
      local runtime = os.getenv("XDG_RUNTIME_DIR")
      local pid = runtime and first_line(runtime .. "/tahoe-switcher.pid")
      local proc = pid and pid:match("^%d+$") and first_line("/proc/" .. pid .. "/comm")
      if proc == "qs" or proc == "quickshell" then
        hl.dispatch(hl.dsp.global(forward and "tahoe:switcher-next" or "tahoe:switcher-prev"))
      else
        hl.dispatch(hl.dsp.window.cycle_next({ next = forward }))
        hl.dispatch(hl.dsp.window.bring_to_top())
      end
    end
  end
  o.rebind("ALT + TAB", "Window switcher: next", cycle(true), { repeating = true })
  o.rebind("ALT + SHIFT + TAB", "Window switcher: previous", cycle(false), { repeating = true })
  -- Preserve the push-to-talk binds on Alt_R.
  for _, key in ipairs({ "Alt_L", "Alt_R" }) do
    o.bind("ALT + " .. key, "Window switcher: switch on ALT release", hl.dsp.global("tahoe:switcher-commit"),
      { release = true, transparent = true, ignore_mods = true, non_consuming = true })
  end
  o.bind("ALT + ESCAPE", "Window switcher: cancel", hl.dsp.global("tahoe:switcher-cancel"), { non_consuming = true })
  o.rebind("SUPER + N", "Notification Centre", toggle_panel("notifcenter", "omarchy-shell notifications showHistory"))
  o.rebind("SUPER + COMMA", "System Settings", "tahoe-shell settings")
  o.window("^tahoe-settings$", { float = true, center = true, size = { 940, 660 } })
  -- <<< tahoe-shell bindings and window rules <<<
end

return M
