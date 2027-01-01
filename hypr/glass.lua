-- Layer-only lens glass, enabled only by the generated Glass surface table.
local file = os.getenv("HOME") .. "/.config/uling-dots/hypr-theme.lua"
local ok, theme = pcall(dofile, file)
if not ok or type(theme) ~= "table" or type(theme.glass) ~= "table" then
    return
end

local glass = theme.glass
local lens = glass.lens
if type(lens) ~= "table" or (glass.mode ~= "dark" and glass.mode ~= "light") then
    return
end

local so = os.getenv("HOME") .. "/.local/lib/uling-dots/hyprglass-" .. hl.version() .. ".so"
local plugin_file = io.open(so, "r")
if not plugin_file then
    return
end
plugin_file:close()
pcall(hl.plugin.load, so)
local hg = hl.plugin.hyprglass
if not hg then
    return
end

local namespaces = {
    "uling-dots-islands",
    "uling-dots-dock",
    "uling-dots-dock-menu",
    "uling-dots-launcher",
    "uling-dots-runner",
    "uling-dots-switcher",
    "uling-dots-popup-clipboard",
    "uling-dots-widgets",
    "uling-dots-popup-ai-usage",
    "uling-dots-popup-calendar",
    "uling-dots-popup-clock",
    "uling-dots-popup-dock-preview",
    "uling-dots-popup-media",
    "uling-dots-popup-media-pill",
    "uling-dots-popup-menu",
    "uling-dots-popup-sysmonitor",
    "uling-dots-popup-tray",
    "uling-dots-popup-weather",
    "uling-dots-notification-center",
    "uling-dots-toasts",
    "uling-dots-control-center",
}

-- The bar is too low for the edges of the larger panels: they would meet in the middle.
hg.preset("bar", lens.bar)
for _, namespace in ipairs(namespaces) do
    hg.layer(namespace, {
        preset = namespace == "uling-dots-islands" and "bar" or nil,
        mask_mode = "contour",
        mask_threshold = lens.mask_threshold,
        popups = { enabled = false },
    })
end

local config = {
    enabled = false,
    default_theme = glass.mode,
    layers = {
        enabled = true,
        popups = { enabled = false },
    },
}
for key, value in pairs(lens) do
    if key ~= "mask_threshold" and key ~= "bar" then
        config[key] = value
    end
end
hg.config(config)
