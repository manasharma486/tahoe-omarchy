dofile((os.getenv("OMARCHY_PATH") or "/usr/share/omarchy") .. "/default/hypr/bootstrap.lua")
require("default.hypr.omarchy")
require("hypr.monitors")
require("hypr.input")
require("hypr.bindings")
require("hypr.looknfeel")
require("hypr.autostart")
-- Tahoe title bars must be prepared before Omarchy's toggles.
local tahoe_ok, tahoe = pcall(require, "hypr.tahoe")
local tahoe_err = not tahoe_ok and tahoe or nil
if tahoe_ok then
  local ok, err = pcall(tahoe.before)
  if not ok then tahoe_err = err end
end
require("default.hypr.toggles")

-- Apply Tahoe last.
if tahoe_err then error(tahoe_err) end
tahoe.after()
