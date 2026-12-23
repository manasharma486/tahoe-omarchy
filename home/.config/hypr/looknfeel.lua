-- =========================================================
-- MADN LOOK & FEEL
-- Behaviour and animations. The window look itself (gaps, border, layout,
-- rounding, opacity, shadow, blur strength) is set in hypr/tahoe.lua, which
-- is applied last and wins over anything set here.
-- =========================================================


-- =========================================================
-- GENERAL
-- =========================================================

hl.config({
  general = {
    -- Easier border resizing
    resize_on_border = true,
    extend_border_grab_area = 14,
    hover_icon_on_border = true,
  },
})


-- =========================================================
-- FLOATING WINDOW SNAP
-- =========================================================

hl.config({
  general = {
    snap = {
      enabled = true,
      window_gap = 10,
      monitor_gap = 12,
      respect_gaps = true,
    },
  },
})


-- =========================================================
-- DECORATION
-- =========================================================

hl.config({
  decoration = {
    -- Strength used if dim_inactive is ever switched on
    dim_strength = 0.08,

    -- Special workspace dim
    dim_special = 0.30,

    -- Floating-window surroundings
    dim_around = 0.40,
  },
})


-- =========================================================
-- SHADOW
-- =========================================================

hl.config({
  decoration = {
    shadow = {
      sharp = false,
    },
  },
})


-- =========================================================
-- BLUR
-- =========================================================

hl.config({
  decoration = {
    blur = {
      xray = false,

      -- Nice for menus / special workspace
      special = true,
      popups = true,
      popups_ignorealpha = 0.20,
    },
  },
})


-- =========================================================
-- SCROLLING LAYOUT
-- =========================================================

hl.config({
  scrolling = {
    -- Main window width
    column_width = 0.88,

    -- Useful presets when manually changing widths
    explicit_column_widths = "0.33, 0.50, 0.67, 0.88, 1.0",

    -- Don't force one window to full screen
    fullscreen_on_one_column = false,

    -- Keep focused window centered
    follow_focus = true,
    focus_fit_method = 0,

    -- Don't move the layout unnecessarily
    follow_min_visible = 0.40,
  },
})


-- =========================================================
-- GROUPS / TABBED WINDOWS
-- =========================================================

hl.config({
  group = {
    groupbar = {
      enabled = true,
      render_titles = true,

      font_size = 11,
      height = 22,

      indicator_height = 3,
      gradients = false,

      -- More polished groupbar
      rounding = 8,
      rounding_power = 3.0,

      gaps_in = 3,
      gaps_out = 4,

      keep_upper_gap = true,
      scrolling = true,
      middle_click_close = true,
      blur = true,
    },
  },
})


-- =========================================================
-- CURSOR
-- =========================================================

hl.config({
  cursor = {
    -- Hide cursor after inactivity
    inactive_timeout = 3,

    -- Cleaner when typing
    hide_on_key_press = true,
  },
})


-- =========================================================
-- BINDS BEHAVIOUR
-- =========================================================

hl.config({
  binds = {
    -- Re-enter the previous workspace with the same key
    workspace_back_and_forth = true,

    -- Allow workspace cycling
    allow_workspace_cycles = true,
  },
})


-- =========================================================
-- MISC
-- =========================================================

hl.config({
  misc = {
    -- Remove Hyprland branding
    disable_hyprland_logo = true,
    disable_splash_rendering = true,

    -- Smooth manual interactions
    animate_manual_resizes = true,
    animate_mouse_windowdragging = true,

    -- Wake display from input
    mouse_move_enables_dpms = true,
    key_press_enables_dpms = true,

    -- Respect application activation requests
    focus_on_activate = true,
  },
})


-- =========================================================
-- PERFORMANCE
-- =========================================================

hl.config({
  debug = {
    -- VFR reduces unnecessary rendering while idle.
    -- This is the correct location on current Hyprland.
    vfr = true,
  },
})


-- =========================================================
-- ANIMATIONS
-- =========================================================

hl.config({
  animations = {
    enabled = true,
  },
})


-- =========================================================
-- CUSTOM BEZIER CURVES
-- =========================================================

-- ---------------------------------------------------------
-- Main smooth curve
-- ---------------------------------------------------------

hl.curve("madnSmooth", {
  type = "bezier",
  points = {
    { 0.16, 1.00 },
    { 0.30, 1.00 },
  },
})


-- ---------------------------------------------------------
-- Fast response / clean finish
-- ---------------------------------------------------------

hl.curve("madnEaseOut", {
  type = "bezier",
  points = {
    { 0.22, 1.00 },
    { 0.36, 1.00 },
  },
})


-- ---------------------------------------------------------
-- Very quick UI transitions
-- ---------------------------------------------------------

hl.curve("madnQuick", {
  type = "bezier",
  points = {
    { 0.10, 0.90 },
    { 0.20, 1.00 },
  },
})


-- ---------------------------------------------------------
-- Workspace movement
-- ---------------------------------------------------------

hl.curve("madnWorkspace", {
  type = "bezier",
  points = {
    { 0.25, 0.85 },
    { 0.35, 1.00 },
  },
})


-- ---------------------------------------------------------
-- Soft overshoot
-- ---------------------------------------------------------

hl.curve("madnOvershoot", {
  type = "bezier",
  points = {
    { 0.34, 1.15 },
    { 0.64, 1.00 },
  },
})


-- ---------------------------------------------------------
-- Exit curve
-- ---------------------------------------------------------

hl.curve("madnExit", {
  type = "bezier",
  points = {
    { 0.40, 0.00 },
    { 0.80, 0.30 },
  },
})


-- =========================================================
-- SPRING CURVES
-- =========================================================

-- Everyday window movement.
-- Fast, controlled, almost no bounce.

hl.curve("madnSpring", {
  type = "spring",
  mass = 1,
  stiffness = 210,
  dampening = 24,
})


-- Window opening.
-- Slightly more lively.

hl.curve("madnSpringPop", {
  type = "spring",
  mass = 1,
  stiffness = 260,
  dampening = 20,
})


-- Layout rearrangement.
-- Slower and calmer.

hl.curve("madnSpringSoft", {
  type = "spring",
  mass = 1.2,
  stiffness = 170,
  dampening = 26,
})


-- =========================================================
-- ANIMATION STACK
-- =========================================================

-- ---------------------------------------------------------
-- GLOBAL
-- ---------------------------------------------------------

hl.animation({
  leaf = "global",
  enabled = true,
  speed = 8,
  bezier = "madnSmooth",
})


-- ---------------------------------------------------------
-- WINDOWS
-- ---------------------------------------------------------

hl.animation({
  leaf = "windows",
  enabled = true,
  speed = 5.0,
  bezier = "madnSmooth",
  style = "slide",
})


-- ---------------------------------------------------------
-- WINDOW MOVEMENT / RESIZE
-- ---------------------------------------------------------

hl.animation({
  leaf = "windowsMove",
  enabled = true,
  speed = 5.0,
  spring = "madnSpringSoft",
})


-- ---------------------------------------------------------
-- WINDOW CLOSE
-- ---------------------------------------------------------

hl.animation({
  leaf = "windowsOut",
  enabled = true,
  speed = 2.6,
  bezier = "madnExit",
  style = "popin 90%",
})


-- =========================================================
-- FADE
-- =========================================================

hl.animation({
  leaf = "fade",
  enabled = true,
  speed = 3.0,
  bezier = "madnQuick",
})


hl.animation({
  leaf = "fadeIn",
  enabled = true,
  speed = 2.0,
  bezier = "madnSmooth",
})


hl.animation({
  leaf = "fadeOut",
  enabled = true,
  speed = 1.7,
  bezier = "madnQuick",
})


hl.animation({
  leaf = "fadeSwitch",
  enabled = true,
  speed = 3.0,
  bezier = "madnSmooth",
})


hl.animation({
  leaf = "fadeShadow",
  enabled = true,
  speed = 3.5,
  bezier = "madnSmooth",
})


hl.animation({
  leaf = "fadeDim",
  enabled = true,
  speed = 4.0,
  bezier = "madnSmooth",
})


-- ---------------------------------------------------------
-- POPUPS
-- ---------------------------------------------------------

hl.animation({
  leaf = "fadePopups",
  enabled = true,
  speed = 2.5,
  bezier = "madnQuick",
})


hl.animation({
  leaf = "fadePopupsIn",
  enabled = true,
  speed = 2.0,
  bezier = "madnSmooth",
})


hl.animation({
  leaf = "fadePopupsOut",
  enabled = true,
  speed = 1.7,
  bezier = "madnQuick",
})


-- ---------------------------------------------------------
-- DPMS
-- ---------------------------------------------------------

hl.animation({
  leaf = "fadeDpms",
  enabled = true,
  speed = 4.0,
  bezier = "madnSmooth",
})


-- =========================================================
-- BORDER
-- =========================================================

hl.animation({
  leaf = "border",
  enabled = true,
  speed = 4.0,
  bezier = "madnEaseOut",
})


-- =========================================================
-- LAYERS / MENUS / BARS
-- =========================================================

hl.animation({
  leaf = "layers",
  enabled = true,
  speed = 4.0,
  bezier = "madnEaseOut",
})


hl.animation({
  leaf = "layersIn",
  enabled = true,
  speed = 3.5,
  bezier = "madnEaseOut",
  style = "popin 94%",
})


hl.animation({
  leaf = "layersOut",
  enabled = true,
  speed = 2.8,
  bezier = "madnQuick",
  style = "fade",
})


hl.animation({
  leaf = "fadeLayers",
  enabled = true,
  speed = 3.0,
  bezier = "madnQuick",
})


hl.animation({
  leaf = "fadeLayersIn",
  enabled = true,
  speed = 2.0,
  bezier = "madnSmooth",
})


hl.animation({
  leaf = "fadeLayersOut",
  enabled = true,
  speed = 1.7,
  bezier = "madnQuick",
})


-- =========================================================
-- WORKSPACES
-- =========================================================

hl.animation({
  leaf = "workspacesIn",
  enabled = true,
  speed = 3.8,
  bezier = "madnWorkspace",
  style = "slidefade 18%",
})


hl.animation({
  leaf = "workspacesOut",
  enabled = true,
  speed = 3.5,
  bezier = "madnQuick",
  style = "slidefade 18%",
})


-- =========================================================
-- SPECIAL WORKSPACE / SCRATCHPAD
-- =========================================================

hl.animation({
  leaf = "specialWorkspace",
  enabled = true,
  speed = 4.0,
  bezier = "madnOvershoot",
  style = "slidevert 20%",
})


hl.animation({
  leaf = "specialWorkspaceIn",
  enabled = true,
  speed = 3.8,
  bezier = "madnOvershoot",
  style = "slidevert 20%",
})


hl.animation({
  leaf = "specialWorkspaceOut",
  enabled = true,
  speed = 3.2,
  bezier = "madnExit",
  style = "slidevert 20%",
})


-- =========================================================
-- MONITOR / ZOOM
-- =========================================================

hl.animation({
  leaf = "monitorAdded",
  enabled = true,
  speed = 5.0,
  bezier = "madnSmooth",
})


hl.animation({
  leaf = "zoomFactor",
  enabled = true,
  speed = 7.0,
  bezier = "madnEaseOut",
})
-- Opt another application in to Omarchy's standard transparency.
-- Find its class with: hyprctl clients
-- o.transparent_window("my-app")
-- o.transparent_window("my-app", "0.9 0.85") -- Custom active/inactive opacity.
