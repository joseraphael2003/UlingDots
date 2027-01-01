-- Title bars with minimize / maximize / close (hyprbars plugin).
-- The plugin is built in user space by hypr/scripts/build-hyprbars against the installed
-- Hyprland headers; it must match the running Hyprland exactly, so the pacman hook rebuilds
-- it after every Hyprland update. A missing or stale .so is skipped: windows just have no bars.
local so = os.getenv("HOME") .. "/.local/lib/uling-dots/hyprbars-" .. hl.version() .. ".so"
local f = io.open(so, "r")
if not f then
    return
end
f:close()
-- `Hyprland --verify-config` does not load plugins: the hyprbars API is absent there too.
-- On `hyprctl reload` the plugin is already loaded and load() may refuse; that's fine.
pcall(hl.plugin.load, so)
if not hl.plugin.hyprbars then
    return
end

-- Defaults match the pre-theme UlingDots bars; they apply when hypr-theme.lua is missing or
-- malformed (the generated table comes from hypr/scripts/gen-look.py --bars).
local function default_theme()
    return {
        enabled = true,
        height = 30,
        titleAlign = "center",
        buttonSide = "right",
        buttonStyle = "dots",
        font = "Space Grotesk",
        sizes = { barText = 10, padding = 12, buttonPadding = 10 },
        colors = { bar = "rgb(0d0d0f)", title = "rgb(a1a1aa)", inactiveButton = "rgb(6e6e76)" },
        buttons = {
            { color = "rgb(ff3b30)", fg = "rgb(f5f5f7)", icon = "", size = 12 },
            { color = "rgb(2f6aff)", fg = "rgb(f5f5f7)", icon = "", size = 12 },
            { color = "rgb(ffb000)", fg = "rgb(f5f5f7)", icon = "", size = 12 },
        },
    }
end

local function valid_color(value)
    return type(value) == "string" and (value:match("^rgb%(%x%x%x%x%x%x%)$") ~= nil
        or value:match("^rgba%(%x%x%x%x%x%x%x%x%)$") ~= nil)
end

local function valid_integer(value, low, high)
    return type(value) == "number" and value == math.floor(value) and value >= low and value <= high
end

local function valid_buttons(buttons)
    if type(buttons) ~= "table" or #buttons ~= 3 then
        return false
    end
    for _, button in ipairs(buttons) do
        if type(button) ~= "table" or not valid_color(button.color) or not valid_color(button.fg)
                or type(button.icon) ~= "string" or #button.icon > 8 or not valid_integer(button.size, 4, 48) then
            return false
        end
    end
    return true
end

local function load_theme()
    local ok, theme = pcall(dofile, os.getenv("HOME") .. "/.config/uling-dots/hypr-theme.lua")
    if not ok or type(theme) ~= "table" then
        return default_theme()
    end
    local sizes = theme.sizes
    local valid = type(theme.enabled) == "boolean"
        and valid_integer(theme.height, 16, 64)
        and (theme.titleAlign == "left" or theme.titleAlign == "center")
        and (theme.buttonSide == "right" or theme.buttonSide == "left" or theme.buttonSide == "hidden")
        and (theme.buttonStyle == "dots" or theme.buttonStyle == "mono" or theme.buttonStyle == "glyphs")
        and type(theme.font) == "string" and #theme.font > 0 and #theme.font <= 128
        and type(sizes) == "table"
        and valid_integer(sizes.barText, 6, 24)
        and valid_integer(sizes.padding, 0, 32)
        and valid_integer(sizes.buttonPadding, 0, 32)
        and type(theme.colors) == "table"
        and valid_color(theme.colors.bar) and valid_color(theme.colors.title)
        and valid_color(theme.colors.inactiveButton)
        and valid_buttons(theme.buttons)
    if not valid then
        return default_theme()
    end
    return theme
end

local theme = load_theme()

-- UlingDots: the bar is the window's surface, title in the UI font, flat window controls
-- with a hover ring.
hl.config({
    plugin = {
        hyprbars = {
            enabled                    = theme.enabled,
            bar_height                 = theme.height,
            bar_color                  = theme.colors.bar,
            ["col.text"]               = theme.colors.title,
            bar_text_font              = theme.font,
            bar_text_size              = theme.sizes.barText,
            bar_text_weight            = "medium",
            bar_text_align             = theme.titleAlign,
            bar_padding                = theme.sizes.padding,
            bar_button_padding         = theme.sizes.buttonPadding,
            bar_part_of_window         = true,
            bar_precedence_over_border = true,
            -- Local patch (hypr/patches/optional/hyprbars-corners.patch): square top corners by overdraw,
            -- except for listed apps whose translucent pixels need the core blur mask behind them.
            -- Ghostty is listed in square_corners_skip for that reason.
            square_top_corners         = true,
            square_corners_skip        = "[Gg]hostty",
            bar_blur                   = false,
            button_style               = true, -- optional hyprbars-bevel.patch
            inactive_button_color      = theme.colors.inactiveButton,
            bar_buttons_alignment      = theme.buttonSide == "left" and "left" or "right",
            on_double_click            = [[hyprctl dispatch 'hl.dsp.window.fullscreen({ mode = "maximized", action = "toggle" })']],
        },
    },
})

-- Bars off: the window rule applies to open windows on reload too (a plugin option change
-- alone or a skipped add_button would leave the old bars in place).
if not theme.enabled then
    hl.window_rule({
        name = "no-hyprbars-all-windows",
        match = { class = ".*" },
        ["hyprbars:no_bar"] = true,
    })
end

-- Buttons are listed in add order from the aligned side: close, maximize, minimize.
-- Unfocused windows get inactive_button_color; monochrome buttons use that grey themselves.
local actions = {
    [[hyprctl dispatch 'hl.dsp.window.close()']],
    [[hyprctl dispatch 'hl.dsp.window.fullscreen({ mode = "maximized", action = "toggle" })']],
    [[hyprctl --batch "dispatch hl.dsp.window.tag({ tag = '+minimized' }) ; dispatch hl.dsp.window.move({ workspace = 'special:minimized', follow = false })"]],
}
if theme.enabled and theme.buttonSide ~= "hidden" then
    for index, button in ipairs(theme.buttons) do
        hl.plugin.hyprbars.add_button({
            bg_color = button.color,
            fg_color = button.fg,
            size     = button.size,
            icon     = button.icon,
            action   = actions[index],
        })
    end
end

-- Apps that draw their own title bar (hypr/csd.lua) get no second bar.
hl.window_rule({
    name  = "no-hyprbars-csd-apps",
    match = { class = require("csd").regex },
    ["hyprbars:no_bar"] = true,
})
