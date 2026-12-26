-- Desktop shortcuts for Hyprland 0.57 (Lua binds).
-- Loaded after core_binds.lua, which already owns:
--   SUPER+Return / SUPER+Shift+Return (default/emergency terminal), SUPER+Q (close),
--   SUPER+F (fullscreen), SUPER+V (float toggle), SUPER+arrows (focus direction),
--   SUPER+1..4 / SUPER+Shift+1..4 (workspaces 1-4), SUPER+mouse:272/273 (drag/resize).

local mod = "SUPER"

local function launch_default(role)
    return hl.dsp.exec_cmd("$HOME/.local/share/uling-dots/scripts/launch-default " .. role)
end

-- Same config path as autostart.lua; without -p, `qs ipc` can't find the running shell.
local QS = "qs -p $HOME/.local/share/uling-dots/shell/qs ipc call "

local function qs(target, action)
    return hl.dsp.exec_cmd(QS .. target .. " " .. action)
end

------------------------------------------------------------
-- Applications
------------------------------------------------------------

-- Default browser and file manager.
hl.bind(mod .. " + B", launch_default("browser"))
hl.bind(mod .. " + E", launch_default("files"))

------------------------------------------------------------
-- Launcher / runner (Quickshell IPC placeholders)
------------------------------------------------------------

-- Application launcher (Meta, Alt+F1) and runner (Alt+Space, Alt+F2).
hl.bind("Super_L", qs("launcher", "toggle"), { release = true })
hl.bind("Super_R", qs("launcher", "toggle"), { release = true })
hl.bind("ALT + F1", qs("launcher", "toggle"))
hl.bind("ALT + Space", qs("runner", "toggle"))
hl.bind("ALT + F2", qs("runner", "toggle"))
hl.bind(mod .. " + N", qs("notifications", "toggle"))

------------------------------------------------------------
-- Quickshell widgets / panels (IPC placeholders)
------------------------------------------------------------

-- Control Center (Meta+Alt+C, Meta+A); weather opens from the centre island.
hl.bind(mod .. " + ALT + C", qs("controlcenter", "toggle"))
hl.bind(mod .. " + A", qs("controlcenter", "toggle"))
hl.bind(mod .. " + comma", qs("settings", "toggle"))

------------------------------------------------------------
-- Clipboard history
------------------------------------------------------------

-- Clipboard history (Meta+Shift+V): core_binds uses SUPER+V for float toggle.
hl.bind(mod .. " + SHIFT + V", qs("clipboard", "toggle"))

------------------------------------------------------------
-- Session / power
------------------------------------------------------------

-- Cycle power-profiles-daemon profiles (Meta+Shift+P).
hl.bind(mod .. " + SHIFT + P", hl.dsp.exec_cmd(
    'p=$(powerprofilesctl get); '
    .. 'case "$p" in power-saver) n=balanced;; balanced) n=performance;; *) n=power-saver;; esac; '
    .. 'powerprofilesctl set "$n"'
))

-- Lock the session (Meta+L): logind lock; hypridle/hyprlock handle the locker.
hl.bind(mod .. " + L", hl.dsp.exec_cmd("loginctl lock-session"))

------------------------------------------------------------
-- Workspaces
------------------------------------------------------------

-- Workspaces 5-10 (10 maps to key 0); core_binds owns 1-4.
for i = 5, 10 do
    local key = tostring(i % 10)
    hl.bind(mod .. " + " .. key,          hl.dsp.focus({ workspace = i }))
    hl.bind(mod .. " + SHIFT + " .. key,  hl.dsp.window.move({ workspace = i }))
end

-- Meta+scroll switches workspaces (same e+1/e-1 pattern as the shipped example).
hl.bind(mod .. " + mouse_down", hl.dsp.focus({ workspace = "e+1" }))
hl.bind(mod .. " + mouse_up",   hl.dsp.focus({ workspace = "e-1" }))

------------------------------------------------------------
-- Window management
------------------------------------------------------------

-- Meta+Up maximize (fullscreen mode 1 = maximized). core_binds has SUPER+up bound
-- to focus direction, so unbind that copy first to avoid executing both.
-- Meta+Alt+arrows: directional focus.
-- (Prior = PgUp, Next = PgDown in XKB keysym names.)
hl.unbind("SUPER + up")
hl.bind(mod .. " + Up",   hl.dsp.window.fullscreen({ mode = "maximized", action = "toggle" }))
hl.bind(mod .. " + Prior", hl.dsp.window.fullscreen({ mode = "maximized", action = "toggle" }))
hl.bind(mod .. " + SHIFT + Left", function() snap_keyboard("left") end)
hl.bind(mod .. " + SHIFT + Right", function() snap_keyboard("right") end)
hl.bind(mod .. " + SHIFT + Up", function() snap_keyboard("up") end)
hl.bind(mod .. " + SHIFT + Down", function() snap_keyboard("down") end)
hl.bind(mod .. " + ALT + Left",  hl.dsp.focus({ direction = "left" }))
hl.bind(mod .. " + ALT + Right", hl.dsp.focus({ direction = "right" }))
hl.bind(mod .. " + ALT + Up",    hl.dsp.focus({ direction = "up" }))
hl.bind(mod .. " + ALT + Down",  hl.dsp.focus({ direction = "down" }))

-- Meta+PgDown minimize equivalent via special:minimized (Hyprland Lua snippet):
-- hides the active window in the special workspace, or brings tagged windows back.
hl.bind(mod .. " + Next", function()
    if hl.get_workspace("special:minimized") then
        local ws = hl.get_active_workspace()
        if ws then
            hl.dispatch(hl.dsp.window.move({ workspace = ws, window = "tag:minimized" }))
        end
        hl.dispatch(hl.dsp.window.tag({ tag = "-minimized", window = "tag:minimized" }))
    else
        local win = hl.get_active_window()
        if win then
            hl.dispatch(hl.dsp.window.tag({ tag = "+minimized", window = win }))
            hl.dispatch(hl.dsp.window.move({ workspace = "special:minimized", follow = false }))
        end
    end
end)

-- Alt+F4 close.
hl.bind("ALT + F4", hl.dsp.window.close())

-- Kill the active window (Meta+Ctrl+Esc) and focus the urgent or last window (Meta+Ctrl+A).
hl.bind(mod .. " + CTRL + Escape", hl.dsp.window.kill())
hl.bind(mod .. " + CTRL + A",      hl.dsp.focus({ urgent_or_last = true }))

-- Alt+Tab: Quickshell switcher (shell/qs/modules/Switcher.qml). Tab / Shift+Tab step through
-- recently used windows while Alt is held; releasing Alt switches (a quick tap flips to the
-- previous window without showing the switcher). Esc inside the switcher cancels.
-- Hyprland skips a modifier's release bind when another key (Tab) was pressed in between, so
-- Alt release is detected by polling the key while the switcher is open.
local alt_watch
local ticks_since_step = 0
local function alt_released()
    -- Not before 3 ticks (60 ms) after the last step, so the commit IPC can't overtake next/prev.
    ticks_since_step = ticks_since_step + 1
    if hl.is_key_down("Alt_L") or hl.is_key_down("Alt_R") or ticks_since_step < 3 then
        return
    end
    alt_watch:set_enabled(false)
    hl.dispatch(hl.dsp.exec_cmd(QS .. "switcher commit"))
end
local function switcher_step(dir)
    return function()
        ticks_since_step = 0
        hl.dispatch(hl.dsp.exec_cmd(QS .. "switcher " .. dir))
        if alt_watch then
            alt_watch:set_enabled(true)
        else
            alt_watch = hl.timer(alt_released, { timeout = 20, type = "repeat" })
        end
    end
end
hl.bind("ALT + Tab",         switcher_step("next"))
hl.bind("ALT + SHIFT + Tab", switcher_step("prev"))
-- Meta+Tab keeps plain window cycling: releasing Meta opens the launcher, so it can't commit.
hl.bind(mod .. " + Tab",     hl.dsp.window.cycle_next())

------------------------------------------------------------
-- Screenshots (Spectacle-like, grim + slurp)
------------------------------------------------------------

-- Meta+Shift+S = region to clipboard + ~/Pictures/Screenshots, then opens it in Spectacle's
-- editor if installed. Spectacle's editor only opens the file under XWayland
-- (QT_QPA_PLATFORM=xcb). Meta+Print = full screen, no editor.
-- `capture begin/end` keeps open shell popups open while slurp takes the pointer (they drop
-- their focus grab instead of closing), so a popup can be snipped. `end` runs on cancel too.
local snip = hl.dsp.exec_cmd(
    QS .. 'capture begin; '
    .. 'mkdir -p "$HOME/Pictures/Screenshots"; '
    .. 'f="$HOME/Pictures/Screenshots/region-$(date +%Y%m%d-%H%M%S).png"; '
    .. 'geom=$(slurp); ' .. QS .. 'capture end; '
    .. '[ -n "$geom" ] && grim -g "$geom" "$f" && wl-copy -t image/png < "$f" '
    .. '&& command -v spectacle >/dev/null 2>&1 '
    .. '&& QT_QPA_PLATFORM=xcb uwsm app -- spectacle --edit-existing "$f"'
)
hl.bind(mod .. " + SHIFT + S", snip)
hl.bind(mod .. " + Print", hl.dsp.exec_cmd(
    'mkdir -p "$HOME/Pictures/Screenshots" && '
    .. 'f="$HOME/Pictures/Screenshots/full-$(date +%Y%m%d-%H%M%S).png" && '
    .. 'grim "$f" && wl-copy -t image/png < "$f"'
))

------------------------------------------------------------
-- Media / brightness keys
------------------------------------------------------------

-- Audio: wpctl.
hl.bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd("wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%+"), { locked = true, repeating = true })
hl.bind("XF86AudioLowerVolume", hl.dsp.exec_cmd("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-"),      { locked = true, repeating = true })
hl.bind("SHIFT + XF86AudioRaiseVolume", hl.dsp.exec_cmd("wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 1%+"), { locked = true, repeating = true })
hl.bind("SHIFT + XF86AudioLowerVolume", hl.dsp.exec_cmd("wpctl set-volume @DEFAULT_AUDIO_SINK@ 1%-"),      { locked = true, repeating = true })
hl.bind("XF86AudioMute",    hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"),   { locked = true })
hl.bind("XF86AudioMicMute", hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"), { locked = true })

-- Media playback: playerctl.
hl.bind("XF86AudioNext",    hl.dsp.exec_cmd("playerctl next"),         { locked = true })
hl.bind("XF86AudioPrev",    hl.dsp.exec_cmd("playerctl previous"),     { locked = true })
hl.bind("XF86AudioPlay",    hl.dsp.exec_cmd("playerctl play-pause"),   { locked = true })
hl.bind("XF86AudioPause",   hl.dsp.exec_cmd("playerctl play-pause"),   { locked = true })
hl.bind("XF86AudioStop",    hl.dsp.exec_cmd("playerctl stop"),         { locked = true })
hl.bind("XF86AudioRewind",  hl.dsp.exec_cmd("playerctl position 5-"),  { locked = true })
hl.bind("XF86AudioForward", hl.dsp.exec_cmd("playerctl position 5+"),  { locked = true })

-- Screen brightness: brightnessctl.
hl.bind("XF86MonBrightnessUp",   hl.dsp.exec_cmd("brightnessctl -e4 -n2 set 5%+"), { locked = true, repeating = true })
hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd("brightnessctl -e4 -n2 set 5%-"), { locked = true, repeating = true })
hl.bind("SHIFT + XF86MonBrightnessUp",   hl.dsp.exec_cmd("brightnessctl -e4 -n2 set 1%+"), { locked = true, repeating = true })
hl.bind("SHIFT + XF86MonBrightnessDown", hl.dsp.exec_cmd("brightnessctl -e4 -n2 set 1%-"), { locked = true, repeating = true })
