-- Default rule for every monitor: preferred mode, placed to the right. Saved layouts come
-- from Settings (hypr-settings.lua); the shell decides which screen gets the islands and
-- dock (shell/qs Config.primaryScreen).

-- Top islands (shell/qs) are layer surfaces anchored to a corner, which cannot reserve space,
-- so keep maximized and tiled windows out from under them here: island topGap 6 + height 28
-- + an 8 px gap (tokens layout.island.gap) so windows do not touch the islands.
local RESERVE = { top = 42, right = 0, bottom = 0, left = 0 }

hl.monitor({ output = "", mode = "preferred", position = "auto-right", scale = 1, reserved_area = RESERVE })

-- Screens the user turned off in Settings. One is off only while another real screen is on,
-- so unplugging the last one always brings the laptop panel back. hypr-settings.lua calls
-- keep_off() on every (re)load; the choice stays saved there and applies again on replug.
local wanted_off = {}

local function off_candidates()
    local found, another_on = {}, false
    for _, m in ipairs(hl.get_monitors({ all = true })) do
        -- FALLBACK and headless outputs are invisible stand-ins, not screens.
        if m.name ~= "FALLBACK" and not m.name:match("^HEADLESS%-") then
            if wanted_off[m.name] then
                found[#found + 1] = m
            elseif m.enabled and not m.is_mirror then
                another_on = true
            end
        end
    end
    return found, another_on
end

local settle = nil
local function on_hotplug()
    if not next(wanted_off) then return end
    if settle then settle:set_enabled(false) end
    -- Let a burst of events settle; turning a screen off fires them too.
    settle = hl.timer(function()
        local found, another_on = off_candidates()
        for _, m in ipairs(found) do
            if another_on and m.enabled then
                hl.monitor({ output = m.name, disabled = true })
            elseif not another_on and not m.enabled then
                -- Rules set here only apply when some screen draws a frame, and none may be left.
                -- A reload applies them at once, and keep_off() then leaves this screen on.
                hl.exec_cmd("hyprctl reload")
                return
            end
        end
    end, { timeout = 100, type = "oneshot" })
end

-- Not on config.reloaded: keep_off() has just decided, and a screen that cannot turn on
-- would otherwise reload forever.
for _, event in ipairs({ "hyprland.start", "monitor.added", "monitor.removed" }) do
    hl.on(event, on_hotplug)
end

return {
    keep_off = function(names)
        for _, name in ipairs(names) do wanted_off[name] = true end
        -- Decide while parsing, so a reload does not flash the screen on.
        local found, another_on = off_candidates()
        if another_on then
            for _, m in ipairs(found) do hl.monitor({ output = m.name, disabled = true }) end
        end
    end,
}
