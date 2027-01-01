-- Drag-to-edge snapping for floating windows, and a guard that keeps windows off the islands.
--
-- Our hyprbars patch (hypr/patches/hyprbars-drag-end.patch) calls the global on_drag_end()
-- when a mouse move or resize ends (Lua can't see mouse buttons). A light timer watches the
-- focused floating window to show the snap outline while it moves. Without the plugin, the
-- timer also drops the window once it has been still for SETTLE ticks. On drop (release):
--   cursor at the left / right screen edge  -> left / right half
--   cursor at the top edge                  -> maximize; it also opens a bar of small layouts
--   cursor on a zone of that bar            -> that zone
--   cursor at the bottom edge               -> bottom half
--   cursor in a corner                      -> that quarter
--   otherwise, if the title bar ended up in the island strip -> pushed just below it
-- Dragging a snapped window away gives it back its size from before the snap.
-- On the end of a resize: the window never reaches into the island strip; an edge that was
-- shared with a neighbour (gap apart) moves the neighbour's edge too; otherwise the window stops
-- a gap short of any window it would newly overlap.

local TICK     = 60   -- ms
local SETTLE   = 3    -- still ticks before a move counts as dropped (~180 ms)
local SETTLE_EDGE = 6 -- same at a snap edge (~360 ms), so the shell's snap outline is seen first
local HOLD     = 12   -- ticks to sit out after a screen came or went (~700 ms)
local SHARE    = 6    -- px tolerance for two edges to count as shared (a gap apart)
local MIN_SIDE = 200  -- a neighbour is never squeezed below this
local EDGE     = 4    -- px from the screen edge that counts as "at the edge"
local PLACE_SLACK = 2 -- px Hyprland may round our own resize/move by
-- Layout picker, in logical px: its small layouts and the space around and between them.
local PICK = { w = 64, h = 40, pad = 10, gap = 10, split = 2, top = 8 }
local csd      = require("csd") -- apps with their own title bar (no hyprbars)

local function gap(side)
    local gaps = hl.get_config("general.gaps_out")
    if type(gaps) == "table" then return gaps[side] or 0 end
    return gaps or 0
end

local function reserved_top(m)
    local reserved = m and m.reserved
    if type(reserved) == "table" then return reserved.top or reserved[1] or 0 end
    return reserved or 0
end

local function bar_height(w)
    if csd.has_own_bar(w.class) then return 0 end
    if not (hl.plugin and hl.plugin.hyprbars) then return 0 end
    local enabled = hl.get_config("plugin:hyprbars:enabled")
    if enabled == false or enabled == 0 then return 0 end
    local height = hl.get_config("plugin:hyprbars:bar_height")
    return type(height) == "number" and height > 0 and height or 0
end

-- Logical size; Hyprland reports width and height unrotated.
local function monitor_size(m)
    local width, height = m.width / m.scale, m.height / m.scale
    if (m.transform or 0) % 2 == 1 then return height, width end
    return width, height
end

local last     = {}   -- address, x, y, w, h, moving, still, before
local presnap  = {}   -- address -> { x, y, w, h } before it was snapped
local maxed    = {}   -- address -> { x, y, w, h } before it was maximized
local zones    = {}   -- address -> the snap zone we put it in
local targets  = {}   -- address -> { zone, x, y, w, h } old geometry across a reload
local hold     = 0    -- ticks to sit out
local keyboard_cycle = {} -- address -> { direction, index }
local zone_geometry
-- Number of the last message to the shell. Each one is its own process, so they can arrive out
-- of order and the shell drops older ones. It must never go back, not even after a reload.
local sequence = os.time()

-- A Hyprland reload starts this file from scratch; these tables cross it in a state file.
local STATE = os.getenv("XDG_RUNTIME_DIR") .. "/uling-dots-snap-"
    .. (os.getenv("HYPRLAND_INSTANCE_SIGNATURE") or "none") .. ".lua"

local function serialize(value)
    if type(value) ~= "table" then
        return type(value) == "string" and string.format("%q", value) or tostring(value)
    end
    local out = {}
    for k, v in pairs(value) do
        out[#out + 1] = string.format("[%q]=%s", k, serialize(v))
    end
    return "{" .. table.concat(out, ",") .. "}"
end

local function save_state()
    local file = io.open(STATE, "w")
    if not file then return end
    targets = {}
    for _, w in ipairs(hl.get_windows()) do
        local zone = zones[w.address]
        if zone and (presnap[w.address] or maxed[w.address]) then
            local r = zone_geometry(w, zone)
            if r then
                targets[w.address] = { zone = zone, x = math.floor(r.x), y = math.floor(r.y),
                    w = math.floor(r.w), h = math.floor(r.h) }
            end
        end
    end
    file:write("return ", serialize({ presnap = presnap, maxed = maxed, keyboard_cycle = keyboard_cycle,
        zones = zones, targets = targets, sequence = sequence }), "\n")
    file:close()
end

local function load_state()
    local ok, state = pcall(dofile, STATE)
    os.remove(STATE)
    if not ok or type(state) ~= "table" then return end
    local function restored(key)
        local saved, out = state[key], {}
        if type(saved) ~= "table" then return out end
        for _, w in ipairs(hl.get_windows()) do
            if saved[w.address] ~= nil then out[w.address] = saved[w.address] end
        end
        return out
    end
    presnap, maxed, keyboard_cycle = restored("presnap"), restored("maxed"), restored("keyboard_cycle")
    zones, targets = restored("zones"), restored("targets")
    sequence = math.max(sequence, (math.tointeger(state.sequence) or 0) + 1)
end

local function sel(w) return "address:" .. w.address end

local function snapshot(w)
    return { x = w.at.x, y = w.at.y, w = w.size.x, h = w.size.y }
end

local function place(w, x, y, width, height)
    x, y, width, height = math.floor(x), math.floor(y), math.floor(width), math.floor(height)
    hl.dispatch(hl.dsp.window.resize({ x = width, y = height, window = sel(w) }))
    hl.dispatch(hl.dsp.window.move({ x = x, y = y, window = sel(w) }))
    -- Our own geometry change: tell the watcher, or its next tick takes the new size for a
    -- resize by hand and forgets the size to restore (presnap / maxed). Hyprland may round
    -- the size by a pixel, so the next tick accepts a small difference as ours (`placed`).
    if last.address == w.address then
        if not last.moving then last.before = nil end
        last.x, last.y, last.w, last.h = x, y, width, height
        last.placed = true
    end
end

-- Geometry for every snap zone; rects describe window content (title bars sit above y).
-- Existing drag-zone names stay unchanged for the shell's preview IPC.
-- `m` is the monitor to snap on: the cursor's while dragging, else the window's.
function zone_geometry(w, zone, m)
    m = m or w.monitor
    if not m then return nil end

    local bar = bar_height(w)
    local left, right, bottom = gap("left"), gap("right"), gap("bottom")
    local reserved = reserved_top(m)
    local monitor_width, monitor_height = monitor_size(m)
    local x0, y0 = m.x + left, m.y + reserved + bar
    local fw = monitor_width - left - right
    local fh = monitor_height - reserved - bar - bottom
    local gap_x = math.max(left, right)
    local half_w = (fw - gap_x) / 2
    local half_h = (fh - bottom - bar) / 2
    local lower_y = y0 + half_h + bottom + bar

    if zone == "top" or zone == "maximize" then
        return { x = x0, y = y0, w = fw, h = fh }, bar
    elseif zone == "left" then
        return { x = x0, y = y0, w = half_w, h = fh }, bar
    elseif zone == "right" then
        return { x = x0 + half_w + gap_x, y = y0, w = half_w, h = fh }, bar
    elseif zone == "bottom" then
        return { x = x0, y = lower_y, w = fw, h = half_h }, bar
    elseif zone == "tl" or zone == "top-left" then
        return { x = x0, y = y0, w = half_w, h = half_h }, bar
    elseif zone == "tr" or zone == "top-right" then
        return { x = x0 + half_w + gap_x, y = y0, w = half_w, h = half_h }, bar
    elseif zone == "bl" or zone == "bottom-left" then
        return { x = x0, y = lower_y, w = half_w, h = half_h }, bar
    elseif zone == "br" or zone == "bottom-right" then
        return { x = x0 + half_w + gap_x, y = lower_y, w = half_w, h = half_h }, bar
    elseif monitor_width >= 2400 then
        local third_w = (fw - 2 * gap_x) / 3
        if zone == "left-third" then
            return { x = x0, y = y0, w = third_w, h = fh }, bar
        elseif zone == "centre-third" then
            return { x = x0 + third_w + gap_x, y = y0, w = third_w, h = fh }, bar
        elseif zone == "right-third" then
            return { x = x0 + 2 * (third_w + gap_x), y = y0, w = third_w, h = fh }, bar
        elseif zone == "left-two-thirds" then
            return { x = x0, y = y0, w = 2 * third_w + gap_x, h = fh }, bar
        elseif zone == "right-two-thirds" then
            return { x = x0 + third_w + gap_x, y = y0, w = 2 * third_w + gap_x, h = fh }, bar
        end
    end
    return nil
end

local function refit()
    if not next(targets) then return end
    for _, w in ipairs(hl.get_windows()) do
        local old = targets[w.address]
        if old and old.zone and w.floating and (w.fullscreen or 0) == 0 then
            local r = zone_geometry(w, old.zone)
            if r then
                local x, y, width, height = math.floor(r.x), math.floor(r.y), math.floor(r.w), math.floor(r.h)
                if x ~= old.x or y ~= old.y or width ~= old.w or height ~= old.h then
                    place(w, x, y, width, height)
                end
            end
        end
    end
    targets = {}
end

-- Work area for windows that open maximized or request maximize.
local function work_area(w)
    local r = zone_geometry(w, "maximize")
    return r.x, r.y, r.w, r.h
end

local function centre_on(m, rect)
    local width, height = monitor_size(m)
    local cx, cy = rect.x + rect.w / 2, rect.y + rect.h / 2
    return cx >= m.x and cx < m.x + width and cy >= m.y and cy < m.y + height
end

-- Put back a saved rect, inside the work area of the monitor it was on. If the screens have
-- been rearranged and it is on none of them, use the window's monitor.
local function place_restored(w, rect, home)
    if not home then
        home = w.monitor
        for _, m in ipairs(hl.get_monitors()) do
            if centre_on(m, rect) then
                home = m
                break
            end
        end
    end
    local area = zone_geometry(w, "maximize", home)
    if area then
        local width, height = math.min(rect.w, area.w), math.min(rect.h, area.h)
        rect = {
            x = math.max(area.x, math.min(rect.x, area.x + area.w - width)),
            y = math.max(area.y, math.min(rect.y, area.y + area.h - height)),
            w = width, h = height,
        }
    end
    place(w, rect.x, rect.y, rect.w, rect.h)
end

local QS = "qs -p " .. os.getenv("HOME") .. "/.local/share/uling-dots/shell/qs ipc call snap "

-- Tell the shell what to draw: `command <number> <arguments>`.
local function send(command, format, ...)
    sequence = sequence + 1
    local arguments = format and " " .. string.format(format, ...) or ""
    hl.dispatch(hl.dsp.exec_cmd(string.format("%s%s %d%s", QS, command, sequence, arguments)))
end

-- Outer frame (title bar included) of a zone, as the integers the shell expects.
local function frame_args(r, bar)
    return math.floor(r.x), math.floor(r.y - bar), math.floor(r.w), math.floor(r.h + bar)
end

-- Small layouts: each zone as fractions of the thumbnail.
local LAYOUTS = {
    { { "left", 0, 0, 1/2, 1 }, { "right", 1/2, 0, 1/2, 1 } },
    { { "tl", 0, 0, 1/2, 1/2 }, { "tr", 1/2, 0, 1/2, 1/2 }, { "bl", 0, 1/2, 1/2, 1/2 }, { "br", 1/2, 1/2, 1/2, 1/2 } },
}
local WIDE_LAYOUTS = {
    { { "left-two-thirds", 0, 0, 2/3, 1 }, { "right-third", 2/3, 0, 1/3, 1 } },
    { { "left-third", 0, 0, 1/3, 1 }, { "centre-third", 1/3, 0, 1/3, 1 }, { "right-third", 2/3, 0, 1/3, 1 } },
}

local picker = nil -- open bar: { monitor, x, y, w, h, zones = { { zone, x, y, w, h } }, spec, hot }

local function open_picker(m)
    local layouts = { table.unpack(LAYOUTS) }
    local monitor_width = monitor_size(m)
    if monitor_width >= 2400 then
        table.move(WIDE_LAYOUTS, 1, #WIDE_LAYOUTS, #layouts + 1, layouts)
    end
    local width = 2 * PICK.pad + #layouts * PICK.w + (#layouts - 1) * PICK.gap
    local bar = {
        monitor = m.name, zones = {},
        x = math.floor(m.x + (monitor_width - width) / 2), y = math.floor(m.y + reserved_top(m) + PICK.top),
        w = width, h = 2 * PICK.pad + PICK.h,
    }
    local spec = { string.format("bar,%d,%d,%d,%d", bar.x, bar.y, bar.w, bar.h) }
    for i, layout in ipairs(layouts) do
        local x0, y0 = bar.x + PICK.pad + (i - 1) * (PICK.w + PICK.gap), bar.y + PICK.pad
        for _, z in ipairs(layout) do
            -- Half of `split` off each inner edge, so neighbours are always `split` apart.
            local l, t = math.floor(z[2] * PICK.w + 0.5), math.floor(z[3] * PICK.h + 0.5)
            local r, b = math.floor((z[2] + z[4]) * PICK.w + 0.5), math.floor((z[3] + z[5]) * PICK.h + 0.5)
            if l > 0 then l = l + PICK.split // 2 end
            if t > 0 then t = t + PICK.split // 2 end
            if r < PICK.w then r = r - PICK.split // 2 end
            if b < PICK.h then b = b - PICK.split // 2 end
            local zone = { zone = z[1], x = x0 + l, y = y0 + t, w = r - l, h = b - t }
            bar.zones[#bar.zones + 1] = zone
            spec[#spec + 1] = string.format("%s,%d,%d,%d,%d", zone.zone, zone.x, zone.y, zone.w, zone.h)
        end
    end
    bar.spec = table.concat(spec, ";")
    return bar
end

-- The small zone of the open bar under the cursor, and its index.
local function picker_zone(m, c)
    if not picker or picker.monitor ~= m.name then return nil end
    for i, z in ipairs(picker.zones) do
        if c.x >= z.x and c.x < z.x + z.w and c.y >= z.y and c.y < z.y + z.h then return z.zone, i end
    end
    return nil
end

-- Open, keep or close the bar for the cursor position; nil closes it.
local function update_picker(m, c)
    local next_bar = picker
    if not m or not c then
        next_bar = nil
    else
        if picker and picker.monitor ~= m.name then next_bar = nil end
        local monitor_width = monitor_size(m)
        local at_top = c.y <= m.y + EDGE and c.x > m.x + EDGE and c.x < m.x + monitor_width - 1 - EDGE
        if at_top then
            next_bar = next_bar or open_picker(m)
        elseif next_bar and not (c.x >= next_bar.x and c.x < next_bar.x + next_bar.w
                and c.y < next_bar.y + next_bar.h) then
            next_bar = nil
        end
    end
    if not next_bar then
        if picker then send("hidePicker") end
        picker = nil
        return
    end
    picker = next_bar
    local _, hot = picker_zone(m, c)
    if picker.hot ~= (hot or 0) then
        picker.hot = hot or 0
        send("picker", "%s %d '%s'", picker.monitor, picker.hot, picker.spec)
    end
end

-- Snap zone under the cursor and the frame it would give the window, or nil off the edges
-- and off the layout picker.
-- Uses the cursor's monitor: a window dragged across still belongs to the one it came from.
-- Returns zone, content rect {x, y, w, h} (title bar above y), bar height, monitor.
local function target(w)
    local m, c = hl.get_monitor_at_cursor(), hl.get_cursor_pos()
    if not m or not c then return nil end
    local picked = picker_zone(m, c)
    if picked then
        local r, bar = zone_geometry(w, picked, m)
        return picked, r, bar, m
    end
    local monitor_width, monitor_height = monitor_size(m)
    local L    = c.x <= m.x + EDGE
    local R    = c.x >= m.x + monitor_width - 1 - EDGE
    local T    = c.y <= m.y + EDGE
    local B    = c.y >= m.y + monitor_height - 1 - EDGE
    if not (L or R or T or B) then return nil end

    local zone
    if T and not (L or R) then
        zone = "top"
    elseif T then
        zone = L and "tl" or "tr"
    elseif B and (L or R) then
        zone = L and "bl" or "br"
    elseif B then
        zone = "bottom"
    else
        zone = L and "left" or "right"
    end
    local r, zone_bar = zone_geometry(w, zone, m)
    return zone, r, zone_bar, m
end

-- Shell outline of the pending snap and the layout picker; only sent when they change.
local shown = nil
local function preview(w)
    local zone, r, bar, m
    if w then
        update_picker(hl.get_monitor_at_cursor(), hl.get_cursor_pos())
        zone, r, bar, m = target(w)
    else
        update_picker(nil)
    end
    local key = zone and (m.name .. zone) or nil
    if key == shown then return end
    shown = key
    if zone then
        send("preview", "%s %s %d %d %d %d", m.name, zone, frame_args(r, bar))
    else
        send("hide")
    end
end

local function drop(w)
    local zone, r = target(w) -- before the picker closes
    preview(nil)
    local before = last.address == w.address and last.before or nil
    if last.address == w.address then last.before = nil end
    keyboard_cycle[w.address] = nil
    local m = w.monitor
    if not m then return end
    if zone == "top" then
        local restore = presnap[w.address] or before or snapshot(w)
        presnap[w.address] = restore
        maxed[w.address] = maxed[w.address] or restore
        zones[w.address] = "maximize"
        place(w, r.x, r.y, r.w, r.h)
        return
    end
    if zone then
        presnap[w.address] = presnap[w.address] or before or snapshot(w)
        maxed[w.address] = nil
        zones[w.address] = zone
        place(w, r.x, r.y, r.w, r.h)
        return
    end

    -- Not snapped: keep the title bar out of the island strip.
    local bar = bar_height(w)
    local minY = m.y + reserved_top(m) + bar
    if w.at.y < minY then
        place(w, w.at.x, minY, w.size.x, w.size.y)
    end
end

local function restore_pre_snap(w)
    local before = presnap[w.address]
    if not before then return end
    presnap[w.address] = nil
    maxed[w.address] = nil
    zones[w.address] = nil
    keyboard_cycle[w.address] = nil
    place_restored(w, before)
end

-- Bound from binds.lua after this module is loaded.
function snap_keyboard(direction)
    local w = hl.get_active_window()
    if not w or not w.floating or (w.fullscreen or 0) > 0 or not w.monitor then return end

    if direction == "down" then
        restore_pre_snap(w)
        return
    end

    local zone
    if direction == "up" then
        zone = "maximize"
        keyboard_cycle[w.address] = nil
    elseif direction == "left" or direction == "right" then
        local monitor_width = monitor_size(w.monitor)
        local wide = monitor_width >= 2400
        local state = keyboard_cycle[w.address]
        local index = state and state.direction == direction and state.index + 1 or 1
        local count = wide and 3 or 1
        if index > count then index = 1 end
        if index == 1 then
            zone = direction
        elseif index == 2 then
            zone = direction .. "-two-thirds"
        else
            zone = direction .. "-third"
        end
        keyboard_cycle[w.address] = { direction = direction, index = index }
    else
        return
    end

    local r, bar = zone_geometry(w, zone)
    if not r then return end
    local before = presnap[w.address] or maxed[w.address] or snapshot(w)
    presnap[w.address] = before
    if direction == "up" then
        maxed[w.address] = maxed[w.address] or before
    else
        maxed[w.address] = nil
    end
    zones[w.address] = zone
    place(w, r.x, r.y, r.w, r.h)
    send("flash", "%s %s %d %d %d %d", w.monitor.name, zone, frame_args(r, bar))
end

local function tick()
    if hold > 0 then -- the screens just changed: Hyprland moves windows, nobody drags them
        hold = hold - 1
        last = {}
        return
    end
    local w = hl.get_active_window()
    if not w or not w.floating or (w.fullscreen or 0) > 0 then
        preview(nil)
        last = {}
        return
    end
    local x, y, width, height = w.at.x, w.at.y, w.size.x, w.size.y
    if w.address ~= last.address then
        last = { address = w.address, x = x, y = y, w = width, h = height, still = 0 }
        return
    end

    local moved   = x ~= last.x or y ~= last.y
    local resized = width ~= last.w or height ~= last.h
    local placed = last.placed
    if placed then
        last.placed = nil
        if math.abs(width - last.w) <= PLACE_SLACK and math.abs(height - last.h) <= PLACE_SLACK
                and math.abs(x - last.x) <= PLACE_SLACK and math.abs(y - last.y) <= PLACE_SLACK then
            moved, resized = false, false
        else
            placed = false
        end
    end
    if (moved or resized) and not placed and not last.before then
        last.before = { x = last.x, y = last.y, w = last.w, h = last.h }
    end
    if moved and not resized then
        if not last.moving then
            last.moving = true
            keyboard_cycle[w.address] = nil
            zones[w.address] = nil
            -- Pulled out of a snap: restore the earlier size under the cursor.
            maxed[w.address] = nil
            local old = presnap[w.address]
            if old then
                presnap[w.address] = nil
                local c = hl.get_cursor_pos()
                local fx = c and (c.x - x) / width or 0.5
                place(w, (c and c.x or x) - fx * old.w, y, old.w, old.h)
                width, height = old.w, old.h
                last.before = old -- dropped on another edge: this size comes back, not the snapped one
            end
        end
        last.still = 0
        preview(w)
    elseif resized then
        presnap[w.address] = nil -- resized by hand: no longer a snap
        maxed[w.address] = nil
        zones[w.address] = nil
        keyboard_cycle[w.address] = nil
    elseif last.moving and not moved and not hl.plugin.hyprbars then
        last.still = last.still + 1
        if last.still >= (shown and SETTLE_EDGE or SETTLE) then
            last.moving = false
            drop(w)
            return -- the values read above are from before the snap
        end
    end
    last.x, last.y, last.w, last.h = x, y, width, height
end

-- Frame of a window: content plus its title bar above.
local function frame(w)
    local bar = bar_height(w)
    return { l = w.at.x, t = w.at.y - bar, r = w.at.x + w.size.x, b = w.at.y + w.size.y, bar = bar }
end

local function neighbours(w)
    local out = {}
    for _, o in ipairs(hl.get_windows()) do
        if o.address ~= w.address and o.floating and not o.hidden and o.workspace and w.workspace
            and o.workspace.id == w.workspace.id and (o.fullscreen or 0) == 0 then
            out[#out + 1] = o
        end
    end
    return out
end

local function overlaps(a1, a2, b1, b2) return a1 < b2 and b1 < a2 end

local function resize_end(w, before)
    local m = w.monitor
    if not m then return end
    local bar = bar_height(w)
    local gap_x = math.max(gap("left"), gap("right"))
    local gap_y = gap("bottom")
    local now = frame(w)
    local old = { l = before.x, t = before.y - bar, r = before.x + before.w, b = before.y + before.h }
    local f = { l = now.l, t = now.t, r = now.r, b = now.b }

    -- Never into the island strip.
    f.t = math.max(f.t, m.y + reserved_top(m))

    for _, o in ipairs(neighbours(w)) do
        local n = frame(o)
        local nf = { l = n.l, t = n.t, r = n.r, b = n.b }
        local vert = overlaps(old.t, old.b, n.t, n.b)
        local horiz = overlaps(old.l, old.r, n.l, n.r)
        local shared = false
        -- right edge
        if f.r ~= old.r and vert then
            if math.abs(n.l - (old.r + gap_x)) <= SHARE then
                nf.l = math.min(f.r + gap_x, n.r - MIN_SIDE); f.r = nf.l - gap_x; shared = true
            elseif n.l >= old.r and f.r > n.l - gap_x then f.r = n.l - gap_x end
        end
        -- left edge
        if f.l ~= old.l and vert then
            if math.abs(n.r - (old.l - gap_x)) <= SHARE then
                nf.r = math.max(f.l - gap_x, n.l + MIN_SIDE); f.l = nf.r + gap_x; shared = true
            elseif n.r <= old.l and f.l < n.r + gap_x then f.l = n.r + gap_x end
        end
        -- bottom edge
        if f.b ~= old.b and horiz then
            if math.abs(n.t - (old.b + gap_y)) <= SHARE then
                nf.t = math.min(f.b + gap_y, n.b - MIN_SIDE); f.b = nf.t - gap_y; shared = true
            elseif n.t >= old.b and f.b > n.t - gap_y then f.b = n.t - gap_y end
        end
        -- top edge
        if f.t ~= old.t and horiz then
            if math.abs(n.b - (old.t - gap_y)) <= SHARE then
                nf.b = math.max(f.t - gap_y, n.t + MIN_SIDE, m.y + reserved_top(m) + n.bar + MIN_SIDE); f.t = nf.b + gap_y; shared = true
            elseif n.b <= old.t and f.t < n.b + gap_y then f.t = n.b + gap_y end
        end
        if shared then
            presnap[o.address] = nil
            keyboard_cycle[o.address] = nil
            maxed[o.address] = nil
            zones[o.address] = nil
            place(o, nf.l, nf.t + n.bar, nf.r - nf.l, nf.b - nf.t - n.bar)
        end
    end

    if f.l ~= now.l or f.t ~= now.t or f.r ~= now.r or f.b ~= now.b then
        place(w, f.l, f.t + bar, f.r - f.l, f.b - f.t - bar)
    end
end

-- Called by the hyprbars plugin when a mouse move ("move") or resize ("resize") ends.
function on_drag_end(address, mode)
    local w = hl.get_window("address:" .. address)
    if not w or not w.floating or (w.fullscreen or 0) > 0 then
        preview(nil)
        return
    end
    if mode == "move" then
        if last.address == address then
            last.moving = false
        end
        drop(w)
    elseif mode == "resize" and last.address == address then
        local before = last.before or { x = last.x, y = last.y, w = last.w, h = last.h }
        last.before = nil
        presnap[address] = nil
        maxed[address] = nil
        zones[address] = nil
        keyboard_cycle[address] = nil
        resize_end(w, before)
    end
end

for _, event in ipairs({ "monitor.added", "monitor.removed" }) do
    hl.on(event, function() hold = HOLD end)
end

-- Start the watcher only in a running compositor: `Hyprland --verify-config` has no event loop
-- and crashes on hl.timer (0.57.2). At login the config is parsed before monitors exist, so
-- start on hyprland.start; on `hyprctl reload` monitors exist and it starts right away.
local function start()
    hl.timer(tick, { timeout = TICK, type = "repeat" })
end
if #hl.get_monitors() > 0 then
    load_state()
    start()
else
    hl.on("hyprland.start", start)
end

hl.on("config.unload", function()
    if shown or picker then
        send("hide")
        send("hidePicker")
    end
    save_state()
end)

hl.on("config.reloaded", refit)

hl.on("window.close", function(w)
    if w then
        presnap[w.address] = nil
        maxed[w.address] = nil
        zones[w.address] = nil
        keyboard_cycle[w.address] = nil
    end
end)

-- Browsers and the image viewer open maximized (same geometry maximize as below, so Alt+Tab
-- and the dock can raise them). Only main windows: modal dialogs, picture-in-picture and the
-- browser's own secondary windows (bookmark library, page info, downloads) keep their size.
-- Browsers map their main window small and grow it, so size can't tell them apart; titles
-- can. Restoring gives a centred 70% window.
local MAXIMIZE_ON_OPEN = {
    "^zen$", "^firefox$", "^[Cc]hromium$", "^google%-chrome$", "^brave%-browser$",
    "^org%.kde%.gwenview$",
}
local function opens_maximized(w)
    if not w.floating or w.pinned or not w.class then
        return false
    end
    local t = w.title or ""
    if t:match("[Pp]icture.?in.?[Pp]icture") or t == "Library" or t:match("^Page Info")
        or t:match("^Downloads") or t:match("^Extension:") then
        return false
    end
    for _, p in ipairs(MAXIMIZE_ON_OPEN) do
        if w.class:match(p) then
            return true
        end
    end
    return false
end

hl.on("window.open", function(w)
    if not w or not opens_maximized(w) then
        return
    end
    local x, y, width, height = work_area(w)
    local rw, rh = math.floor(width * 0.7), math.floor(height * 0.7)
    local restore = { x = x + (width - rw) / 2, y = y + (height - rh) / 2, w = rw, h = rh }
    maxed[w.address] = restore
    presnap[w.address] = restore
    zones[w.address] = "maximize"
    place(w, x, y, width, height)
end)

-- Maximize = fill the work area as an ordinary floating window. Hyprland's own "maximized"
-- mode draws the window in a separate layer: other floating windows can sit above it and
-- focusing it (Alt+Tab, dock) can't bring it back to the front. Every maximize request
-- (title-bar button, Meta+Up, dock menu, or the app itself) passes through here:
-- it is undone at once and replaced by a resize; maximizing again restores the old size.
-- Real fullscreen (Meta+F, F11) is left alone. Tiled windows keep Hyprland's behaviour.
hl.on("window.fullscreen", function(w)
    -- Hyprland's remembered place of a fullscreen window is off by a screen after that screen was
    -- unplugged and came back.
    if w and w.fullscreen == 0 and w.floating and w.monitor and not centre_on(w.monitor, snapshot(w)) then
        place_restored(w, snapshot(w), w.monitor)
    end
    if not w or w.fullscreen ~= 1 or not w.floating then
        return
    end
    hl.dispatch(hl.dsp.window.fullscreen({ mode = "maximized", action = "unset", window = sel(w) }))
    local prev = maxed[w.address]
    if prev then
        maxed[w.address] = nil
        presnap[w.address] = nil
        zones[w.address] = nil
        place_restored(w, prev)
        return
    end
    -- After unset, Hyprland has put back the floating geometry from before the maximize.
    local restore = snapshot(w)
    maxed[w.address] = restore
    presnap[w.address] = restore
    zones[w.address] = "maximize"
    local x, y, width, height = work_area(w)
    place(w, x, y, width, height)
end)

-- For workspaces.lua, which moves windows between screens: these keep the sizes to restore.
return { place = place, fit = function(w) place_restored(w, snapshot(w), w.monitor) end, serialize = serialize }
