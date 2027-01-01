-- Hyprland config (Hyprland 0.57+, Lua). Entry point: only requires topic modules.
-- Lives in the repo (hypr/), symlinked to ~/.config/hypr. Started by uwsm
-- ("Hyprland (uwsm-managed)" at login); environment is in hypr/uwsm/.
--
-- Emergency: Super+Shift+Return = default terminal, Super+Shift+Escape = leave Hyprland.
-- If nothing responds: Ctrl+Alt+F3, log in, `loginctl terminate-user "$USER"`.

-- Tells the shell our Hyprland config is loaded.
hl.env("ULING_DOTS_SESSION", "1")

require("monitors")
require("input")
require("core_binds")

-- Topic modules (one owner each):
require("binds")
require("rules")
require("look")
require("glass")
require("bars")
require("moveresize")
require("snap")
require("workspaces")
require("autostart")

hl.config({
    ecosystem = {
        no_update_news  = true,
        no_donation_nag = true,
    },
    misc = {
        disable_hyprland_logo    = true,
        disable_splash_rendering = true,
        force_default_wallpaper  = 0,
        background_color         = "0x000000",
    },
})

-- Private overrides for this machine, then Settings app overrides (Input, Displays):
-- generated, verified before it is written.
local local_cfg = os.getenv("HOME") .. "/.config/uling-dots/local.lua"
local local_file = io.open(local_cfg, "r")
if local_file then
    local_file:close()
    local chunk, load_error = loadfile(local_cfg)
    local ok, failure = false, load_error
    if chunk then
        ok, failure = pcall(chunk)
    end
    if not ok then
        hl.notification.create({
            text = "local.lua: " .. tostring(failure),
            timeout = 10000,
        })
    end
end

pcall(dofile, os.getenv("HOME") .. "/.config/uling-dots/hypr-settings.lua")
