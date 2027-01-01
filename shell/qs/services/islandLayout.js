.pragma library

// The top bar as data: a list of islands { zone, screen, items }, in order. The bar and its editor
// both use these functions, so the preview cannot differ from the bar. No Qt types in here:
// scripts/test_island_layout.py runs this file on its own.

var ITEMS = ["launcher", "workspaces", "activeApp", "cpu", "gpu", "ram", "network", "aiUsage", "clock", "date",
    "weather", "wifi", "bluetooth", "volume", "battery", "tray", "notifications"];
var ZONES = ["left", "centre", "right"];
var LIMITS = { left: 4, centre: 2, right: 4, total: 8 };

var STATS = ["cpu", "gpu", "ram", "network"];
var STATUS = ["wifi", "bluetooth", "volume", "battery"];
var ALERTS = ["tray", "notifications"];

// When a zone is too wide: first shrink in this order, then hide. The launcher is never hidden.
var SHRINK = [["activeApp", 1], ["activeApp", 2], ["workspaces", 1], ["cpu", 1], ["gpu", 1], ["date", 1], ["aiUsage", 1]];
var HIDE = ["network", "gpu", "aiUsage", "activeApp", "weather", "ram", "cpu", "date", "workspaces", "bluetooth",
    "tray", "wifi", "battery", "volume", "notifications", "clock"];

// Where an item goes when it is shown again.
var HOMES = [
    { zone: "left", items: ["launcher", "workspaces", "activeApp"] },
    { zone: "left", items: STATS },
    { zone: "left", items: ["aiUsage"] },
    { zone: "centre", items: ["clock", "date", "weather"] },
    { zone: "right", items: STATUS.concat(ALERTS) }
];

function defaults() {
    return [
        { zone: "left", screen: "primary", items: ["launcher", "activeApp"] },
        { zone: "left", screen: "primary", items: STATS.slice() },
        { zone: "left", screen: "primary", items: ["aiUsage"] },
        { zone: "centre", screen: "both", items: ["clock", "date", "weather"] },
        { zone: "right", screen: "primary", items: STATUS.concat(ALERTS) }
    ];
}

function _object(value) {
    return value !== null && typeof value === "object" && !Array.isArray(value);
}

function _validScreen(name) {
    return typeof name === "string" && name !== "laptop" && /^[A-Za-z0-9._-]{1,64}$/.test(name);
}

// "" or what stands in the way: "zone" or "total".
function _overLimit(list) {
    for (const zone of ZONES) {
        if (list.filter(island => island?.zone === zone).length > LIMITS[zone])
            return "zone";
    }
    return list.length > LIMITS.total ? "total" : "";
}

function valid(list) {
    if (!Array.isArray(list) || _overLimit(list))
        return false;
    const seen = [];
    return list.every(island => _object(island) && Object.keys(island).sort().join() === "items,screen,zone"
        && ZONES.includes(island.zone) && _validScreen(island.screen)
        && Array.isArray(island.items) && island.items.length > 0
        && island.items.every(item => {
            if (!ITEMS.includes(item) || seen.includes(item))
                return false;
            seen.push(item);
            return true;
        }));
}

// Settings from before `widgets.islands`: one entry per fixed island, the order of the left side,
// and the workspace indicator. Changes `doc`; returns whether it did.
function migrate(doc) {
    if (!_object(doc) || (doc.widgets !== undefined && !_object(doc.widgets))
            || (doc.workspaces !== undefined && !_object(doc.workspaces)))
        return false;
    const widgets = doc.widgets ?? {};
    const oldKeys = ["leftIsland", "statsIsland", "aiUsageIsland", "centreIsland", "rightIsland", "leftSideOrder"];
    if (!oldKeys.some(key => widgets[key] !== undefined) && doc.workspaces?.indicator === undefined)
        return false;
    if (!valid(widgets.islands)) {
        const found = ["left", "stats", "ai"];
        const order = String(widgets.leftSideOrder ?? "").split("-");
        if (found.every(id => order.includes(id)) && order.length === 3)
            found.splice(0, 3, order[0], order[1], order[2]);
        const [left, stats, ai, centre, right] = defaults();
        if (doc.workspaces?.indicator === true)
            left.items.splice(1, 0, "workspaces");
        const parts = { left: ["leftIsland", left], stats: ["statsIsland", stats], ai: ["aiUsageIsland", ai] };
        widgets.islands = found.map(id => parts[id]).concat([["centreIsland", centre], ["rightIsland", right]])
            .filter(([key, island]) => {
                const old = _object(widgets[key]) ? widgets[key] : {};
                if (_validScreen(old.screen))
                    island.screen = old.screen;
                return old.enabled !== false;
            }).map(([key, island]) => island);
    }
    for (const key of oldKeys)
        delete widgets[key];
    if (doc.workspaces) {
        delete doc.workspaces.indicator;
        if (!Object.keys(doc.workspaces).length)
            delete doc.workspaces;
    }
    doc.widgets = widgets;
    return true;
}

function divided(a, b) {
    return !(STATUS.includes(a) && STATUS.includes(b)) && !(ALERTS.includes(a) && ALERTS.includes(b));
}

// ---- fitting -----------------------------------------------------------------------------

function _pad(item, m) {
    return STATS.includes(item) || STATUS.includes(item) || ALERTS.includes(item) ? m.tightPad : m.pad;
}

function _gap(a, b, m) {
    return STATS.includes(a) && STATS.includes(b) ? m.statGap : m.gap;
}

function _islandWidth(items, levels, widths, m) {
    let width = 0;
    let last = "";
    for (const item of items) {
        if (levels[item] === undefined)
            continue;
        width += last ? _gap(last, item, m) * (divided(last, item) ? 2 : 1) + (divided(last, item) ? m.divider : 0) : _pad(item, m);
        width += widths[item][levels[item]];
        last = item;
    }
    return last ? width + _pad(last, m) : 0;
}

function _zonesWidth(islands, zones, levels, widths, m) {
    let width = 0;
    for (const island of islands) {
        const own = zones.includes(island.zone) ? _islandWidth(island.items, levels, widths, m) : 0;
        if (own)
            width += own + (width ? m.islandGap : 0);
    }
    return width;
}

// Takes steps until the zones fit. Nothing comes back before there is `slack` to spare, so a width
// that wavers around the limit does not make items flicker.
function _solve(islands, zones, budget, levels, widths, m, previous) {
    const items = [].concat(...islands.filter(island => zones.includes(island.zone)).map(island => island.items))
        .filter(item => levels[item] !== undefined);
    const steps = SHRINK.filter(([item, level]) => items.includes(item) && widths[item][level] < widths[item][level - 1])
        .concat(HIDE.filter(item => items.includes(item)).map(item => [item, -1]));
    const key = steps.join(" ");
    const apply = ([item, level]) => {
        if (level < 0)
            delete levels[item];
        else
            levels[item] = level;
    };
    const start = Object.assign({}, levels);
    const needed = limit => {
        for (const item of items)
            levels[item] = start[item];
        let count = 0;
        while (count < steps.length && _zonesWidth(islands, zones, levels, widths, m) > limit)
            apply(steps[count++]);
        return count;
    };
    let count = needed(budget);
    if (previous?.key === key && count < previous.count) {
        count = Math.min(previous.count, needed(budget - m.slack));
        for (const item of items)
            levels[item] = start[item];
        steps.slice(0, count).forEach(apply);
    }
    return { key: key, count: count };
}

// islands: those of one screen. widths: item -> its width at full size and at each smaller size,
// or null while it has nothing to show. m: see ShellRegistry.islandMetrics. previous: `state` of
// the last result for this screen. reserveRight: space at the right edge that is taken.
//
// items: item -> { level, gap, divider, x (inside its island) } for what is shown.
// islands: in the given order { width, padLeft, padRight, last }, width 0 = not shown.
// overflow: items that have something to show but no room.
function fit(islands, widths, screenWidth, m, previous, reserveRight) {
    const levels = {};
    const all = [].concat(...islands.map(island => island.items)).filter(item => widths[item]?.length > 0);
    for (const item of all)
        levels[item] = 0;
    const state = {};
    const inner = screenWidth - m.side * 2;
    const launcherAtSide = islands.some(island => island.zone !== "centre" && island.items.includes("launcher")) && all.includes("launcher");
    const launcherRoom = launcherAtSide ? 2 * (m.pad * 2 + widths.launcher[0] + m.islandGap) : 0;
    state.centre = _solve(islands, ["centre"], inner - launcherRoom, levels, widths, m, previous?.centre);
    const centre = _zonesWidth(islands, ["centre"], levels, widths, m);
    const reserve = reserveRight ?? 0;
    if (centre > 0) {
        const side = Math.floor((screenWidth - centre) / 2) - m.islandGap - m.side;
        state.left = _solve(islands, ["left"], side, levels, widths, m, previous?.left);
        state.right = _solve(islands, ["right"], side - reserve, levels, widths, m, previous?.right);
    } else {
        state.sides = _solve(islands, ["left", "right"], inner - reserve, levels, widths, m, previous?.sides);
    }

    const items = {};
    const shapes = islands.map(island => {
        let x = 0;
        let last = "";
        let first = "";
        for (const item of island.items) {
            if (levels[item] === undefined)
                continue;
            const divider = last !== "" && divided(last, item);
            const gap = last ? _gap(last, item, m) : _pad(item, m);
            x += gap * (divider ? 2 : 1) + (divider ? m.divider : 0);
            items[item] = { level: levels[item], gap: gap, divider: divider, x: x };
            x += widths[item][levels[item]];
            first = first || item;
            last = item;
        }
        return { width: last ? x + _pad(last, m) : 0, padLeft: first ? _pad(first, m) : 0, padRight: last ? _pad(last, m) : 0, last: last };
    });
    return { items: items, islands: shapes, overflow: all.filter(item => levels[item] === undefined), state: state };
}

// The status items around `volume` as one group: the volume display takes their place.
function segments(items) {
    const at = items.indexOf("volume");
    if (at < 0)
        return items.map(item => [item]);
    let from = at;
    let to = at + 1;
    while (from > 0 && STATUS.includes(items[from - 1]))
        from--;
    while (to < items.length && STATUS.includes(items[to]))
        to++;
    return items.slice(0, from).map(item => [item]).concat([items.slice(from, to)], items.slice(to).map(item => [item]));
}

// ---- changes -----------------------------------------------------------------------------

function shown(list, item) {
    return list.some(island => island.items.includes(item));
}

// Every change returns { islands, error }; with an error ("zone", "total" or "gone") the list is
// the old one. `at` counts the islands of a zone, `index` the items of an island, both as they
// are before the change.
//   { item, zone, at, index }          into an island
//   { item, zone, at, fresh: true }    into a new island in front of `at`
//   { item }                           hide
//   { island: { zone, at }, to, index } a whole island in front of `index` in zone `to`
//   { island: { zone, at }, hide: true }
//   { island: { zone, at }, screen }
function move(list, change) {
    const gone = { islands: list, error: "gone" };
    const zones = {};
    for (const zone of ZONES)
        zones[zone] = list.filter(island => island.zone === zone)
            .map(island => ({ zone: zone, screen: island.screen, items: island.items.slice() }));
    if (change.island) {
        const from = zones[change.island.zone];
        const island = from?.[change.island.at];
        if (!island)
            return gone;
        if (change.screen !== undefined) {
            if (!_validScreen(change.screen))
                return gone;
            island.screen = change.screen;
        } else if (change.hide) {
            from.splice(change.island.at, 1);
        } else {
            if (!zones[change.to])
                return gone;
            zones[change.to].splice(change.index, 0, { zone: change.to, screen: island.screen, items: island.items });
            from.splice(from.indexOf(island), 1);
        }
    } else {
        if (!ITEMS.includes(change.item))
            return gone;
        const source = list.find(island => island.items.includes(change.item));
        let target = null;
        if (change.zone !== undefined) {
            if (!zones[change.zone])
                return gone;
            if (change.fresh) {
                target = { zone: change.zone, screen: source?.screen ?? "primary", items: [""] };
                zones[change.zone].splice(change.at, 0, target);
            } else {
                target = zones[change.zone][change.at];
                if (!target)
                    return gone;
                target.items.splice(change.index, 0, "");
            }
        }
        for (const zone of ZONES) {
            for (const island of zones[zone])
                island.items = island.items.filter(item => item !== change.item).map(item => item || change.item);
        }
    }
    const next = [].concat(...ZONES.map(zone => zones[zone])).filter(island => island.items.length > 0);
    const error = _overLimit(next);
    return error ? { islands: list, error: error } : { islands: next, error: "" };
}

// Shows a hidden item again, next to the items it belongs to.
function show(list, item) {
    const home = HOMES.find(entry => entry.items.includes(item));
    if (!home || shown(list, item))
        return { islands: list, error: home ? "" : "gone" };
    const place = neighbour => {
        const island = list.find(entry => entry.items.includes(neighbour));
        return { item: item, zone: island.zone, at: list.filter(entry => entry.zone === island.zone).indexOf(island), index: island.items.indexOf(neighbour) };
    };
    const own = home.items.indexOf(item);
    const before = home.items.slice(0, own).reverse().find(other => shown(list, other));
    if (before) {
        const spot = place(before);
        spot.index++;
        return move(list, spot);
    }
    const after = home.items.slice(own + 1).find(other => shown(list, other));
    if (after)
        return move(list, place(after));
    const count = list.filter(island => island.zone === home.zone).length;
    const fresh = move(list, { item: item, zone: home.zone, at: count, fresh: true });
    if (!fresh.error)
        return fresh;
    const last = list.filter(island => count ? island.zone === home.zone : true).pop();
    const spot = place(last.items[last.items.length - 1]);
    spot.index++;
    return move(list, spot);
}
