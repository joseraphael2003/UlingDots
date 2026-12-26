-- Minimal binds so the first session is always usable. The full shortcut set goes in binds.lua.
local mod = "SUPER"

local function launch_default(role) return hl.dsp.exec_cmd("$HOME/.local/share/uling-dots/scripts/launch-default " .. role) end

hl.bind(mod .. " + Return",           launch_default("terminal"))
hl.bind(mod .. " + SHIFT + Return",   launch_default("terminal"))
hl.bind(mod .. " + Q",                hl.dsp.window.close())
hl.bind(mod .. " + SHIFT + Escape",   hl.dsp.exec_cmd("uwsm stop"))
hl.bind(mod .. " + F",                hl.dsp.window.fullscreen())
hl.bind(mod .. " + V",                hl.dsp.window.float({ action = "toggle" }))

for _, dir in ipairs({ "left", "right", "up", "down" }) do
    hl.bind(mod .. " + " .. dir, hl.dsp.focus({ direction = dir }))
end

for i = 1, 4 do
    hl.bind(mod .. " + " .. i,         hl.dsp.focus({ workspace = i }))
    hl.bind(mod .. " + SHIFT + " .. i, hl.dsp.window.move({ workspace = i }))
end

-- Super+drag moves, Super+right-drag resizes
hl.bind(mod .. " + mouse:272", hl.dsp.window.drag(),   { mouse = true })
hl.bind(mod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true })
