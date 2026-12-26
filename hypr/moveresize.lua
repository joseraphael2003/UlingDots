-- X11 apps that draw their own title bar (Steam, ...) ask the window manager to move/resize
-- them with _NET_WM_MOVERESIZE, which Hyprland ignores. Our x11-titlebar-drag plugin
-- (hypr/plugins/x11-titlebar-drag, built by hypr/scripts/build-x11-titlebar-drag) hands that request
-- to Hyprland's own drag, so those bars drag and snap like any other window.
-- A missing or stale .so is skipped: those title bars just don't drag (Super+drag still does).
local so = os.getenv("HOME") .. "/.local/lib/uling-dots/x11-titlebar-drag-" .. hl.version() .. ".so"
local f = io.open(so, "r")
if not f then
    return
end
f:close()
-- Not loaded by `Hyprland --verify-config`; on `hyprctl reload` it is already loaded.
pcall(hl.plugin.load, so)
