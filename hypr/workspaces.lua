-- Workspaces switched off (Settings > Workspaces). Shortcuts, wheel and swipe are gone then, so a
-- window on a hidden workspace could not be reached: nothing may stay on one.
--   Switching off      brings every hidden window to the workspace its screen shows.
--   A screen goes away Hyprland moves its workspaces to another screen, hidden. Their windows
--                      join the visible workspace there, inside the screen.
--   It comes back      they return to where they were, except those the user has moved, resized,
--                      minimized or closed since.
-- hypr-settings.lua calls configure() on every load; without a call workspaces are on and this
-- file does nothing.

local snap = require("snap")

local NOTE_EVERY = 2000 -- ms between looks at where the windows are
local SETTLE     = 400  -- ms after the last screen event; monitors.lua takes its turn at 100
local PLACED     = 150  -- ms until our own moves have landed
local SLACK      = 2    -- px Hyprland may round a move by

local off   = false
local ready = false -- timers run
local notes = {}    -- address -> { screen, x, y (relative to the screen), w, h, fullscreen, minimized }
local away  = {}    -- screen -> { address -> note, with `placed`: where we put the window meanwhile }
local settling = nil

-- A Hyprland reload starts this file from scratch; this crosses it.
local STATE = os.getenv("XDG_RUNTIME_DIR") .. "/uling-dots-workspaces-"
    .. (os.getenv("HYPRLAND_INSTANCE_SIGNATURE") or "none") .. ".lua"

-- FALLBACK stands in while no screen is on.
local function screens()
    local found = {}
    for _, m in ipairs(hl.get_monitors()) do
        if m.name ~= "FALLBACK" then found[m.name] = m end
    end
    return found
end

local function rect(w)
    return { x = w.at.x, y = w.at.y, w = w.size.x, h = w.size.y }
end

local function same(a, b)
    return math.abs(a.x - b.x) <= SLACK and math.abs(a.y - b.y) <= SLACK
        and math.abs(a.w - b.w) <= SLACK and math.abs(a.h - b.h) <= SLACK
end

local function hidden(w)
    local m = w.monitor
    return m and w.workspace and not w.workspace.special and not w.pinned
        and m.active_workspace and w.workspace.id ~= m.active_workspace.id
end

local function bring(w, workspace)
    hl.dispatch(hl.dsp.window.move({ workspace = tostring(workspace.id), window = "address:" .. w.address, follow = false }))
end

local function gather()
    for _, w in ipairs(hl.get_windows()) do
        if hidden(w) then bring(w, w.monitor.active_workspace) end
    end
end

local function waiting(address)
    for _, windows in pairs(away) do
        if windows[address] then return windows[address] end
    end
end

local function take_notes()
    if not off or settling then return end
    local present, seen = screens(), {}
    for _, w in ipairs(hl.get_windows()) do
        local m = w.monitor
        if m and present[m.name] and w.workspace then
            local r = rect(w)
            seen[w.address] = { screen = m.name, x = r.x - m.x, y = r.y - m.y, w = r.w, h = r.h,
                fullscreen = w.fullscreen or 0, minimized = w.workspace.special == true }
        end
    end
    notes = seen
end

-- One pass that compares the screens there are with the notes, so it does not matter how many
-- events or reloads came before it.
local function settle()
    settling = nil
    if not off then return end
    local present = screens()
    if not next(present) then return end -- the next screen event tries again

    local windows = {}
    for _, w in ipairs(hl.get_windows()) do windows[w.address] = w end

    local moved = {}
    for address, note in pairs(notes) do
        if not present[note.screen] and windows[address] and not note.minimized then
            if not waiting(address) then
                away[note.screen] = away[note.screen] or {}
                away[note.screen][address] = note
            end
            moved[address] = true
        end
    end

    for name, entries in pairs(away) do
        local m = present[name]
        for address, note in pairs(m and entries or {}) do
            local w = windows[address]
            local untouched = w and w.workspace and not w.workspace.special and not w.pinned
                and (w.fullscreen or 0) == note.fullscreen
                and (moved[address] or note.fullscreen > 0 or note.placed and same(rect(w), note.placed))
            if untouched then
                if w.workspace.id ~= m.active_workspace.id then bring(w, m.active_workspace) end
                if w.floating and note.fullscreen == 0 then
                    snap.place(w, m.x + note.x, m.y + note.y, note.w, note.h)
                end
            end
            moved[address] = nil
        end
        if m then away[name] = nil end
    end

    gather()
    for address in pairs(moved) do
        local w = windows[address]
        if w.floating and (w.fullscreen or 0) == 0 then snap.fit(w) end
    end
    hl.timer(function()
        for address in pairs(moved) do
            local w, note = hl.get_window("address:" .. address), waiting(address)
            if w and note then note.placed = rect(w) end
        end
        take_notes()
    end, { timeout = PLACED, type = "oneshot" })
end

local function screens_changed()
    if not off or not ready then return end
    if settling then settling:set_enabled(false) end
    settling = hl.timer(settle, { timeout = SETTLE, type = "oneshot" })
end

local function save_state()
    local file = io.open(STATE, "w")
    if not file then return end
    file:write("return ", snap.serialize({ off = off, notes = notes, away = away }), "\n")
    file:close()
end

local was_off = false
local ok, state = pcall(dofile, STATE)
os.remove(STATE)
if ok and type(state) == "table" and state.off then
    was_off, notes, away = true, state.notes or {}, state.away or {}
end

local function start()
    ready = true
    if not off then return end
    hl.timer(take_notes, { timeout = NOTE_EVERY, type = "repeat" })
    -- A reload may have come between a screen event and its turn.
    screens_changed()
end

hl.on("hyprland.start", start)
hl.on("monitor.added", screens_changed)
hl.on("monitor.removed", screens_changed)
hl.on("config.unload", save_state)
-- A window that opens just before its screen goes must have a note too.
hl.on("window.open", function()
    if off and ready then hl.timer(take_notes, { timeout = PLACED, type = "oneshot" }) end
end)

return {
    configure = function(options)
        off = options.enabled == false
        -- Like snap.lua: no timers while `--verify-config` runs or before the screens exist.
        if not off or #hl.get_monitors() == 0 then return end
        if not was_off then
            notes, away = {}, {}
            hl.timer(gather, { timeout = 50, type = "oneshot" })
        end
        start()
    end,
}
