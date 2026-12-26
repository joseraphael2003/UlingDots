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

-- UlingDots: bar is the window's own surface (tokens color.tile), title in Space Grotesk,
-- flat window controls with a hover ring.
hl.config({
    plugin = {
        hyprbars = {
            bar_height                 = 30,
            bar_color                  = "rgb(0d0d0f)",
            ["col.text"]               = "rgb(a1a1aa)",
            bar_text_font              = "Space Grotesk",
            bar_text_size              = 10,
            bar_text_weight            = "medium",
            bar_text_align             = "center",
            bar_padding                = 12,
            bar_button_padding         = 10,
            bar_part_of_window         = true,
            bar_precedence_over_border = true,
            -- Local patch (hypr/patches/optional/hyprbars-corners.patch): square top corners by overdraw,
            -- except for listed apps whose translucent pixels need the core blur mask behind them.
            -- Ghostty is listed in square_corners_skip for that reason.
            square_top_corners         = true,
            square_corners_skip        = "[Gg]hostty",
            bar_blur                   = false,
            button_style               = true, -- optional hyprbars-bevel.patch
            inactive_button_color      = "rgb(6e6e76)",
            on_double_click            = [[hyprctl dispatch 'hl.dsp.window.fullscreen({ mode = "maximized", action = "toggle" })']],
        },
    },
})

-- Buttons are listed right to left. On the focused window each dot carries its colour
-- (close red, maximize accent, minimize amber); unfocused windows get inactive_button_color.
-- Plain dots: no glyph, also on hover.
local function button(colour, action)
    hl.plugin.hyprbars.add_button({
        bg_color    = colour,
        fg_color    = "rgb(f5f5f7)",
        size        = 12,
        icon        = "", -- plain dots, no glyphs
        action      = action,
    })
end

local function accent_hex()
    local ok, hex = pcall(dofile, os.getenv("HOME") .. "/.config/uling-dots/hypr-accent.lua")
    if ok and type(hex) == "string" and hex:match("^%x%x%x%x%x%x$") then
        return hex:lower()
    end
    return "2f6aff"
end

button("rgb(ff3b30)", [[hyprctl dispatch 'hl.dsp.window.close()']])
button("rgb(" .. accent_hex() .. ")", [[hyprctl dispatch 'hl.dsp.window.fullscreen({ mode = "maximized", action = "toggle" })']])
-- Minimize = the dock's model: tag the window, park it on special:minimized.
button("rgb(ffb000)", [[hyprctl --batch "dispatch hl.dsp.window.tag({ tag = '+minimized' }) ; dispatch hl.dsp.window.move({ workspace = 'special:minimized', follow = false })"]])

-- Apps that draw their own title bar (hypr/csd.lua) get no second bar.
hl.window_rule({
    name  = "no-hyprbars-csd-apps",
    match = { class = require("csd").regex },
    ["hyprbars:no_bar"] = true,
})
