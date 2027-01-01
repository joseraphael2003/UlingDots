pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import "islandLayout.js" as IslandLayout

Singleton {
    id: root

    readonly property string configDir: Quickshell.env("HOME") + "/.config/uling-dots"
    readonly property string path: configDir + "/settings.json"
    readonly property bool ready: _ready
    readonly property bool saving: _writing.length > 0 || _pending.length > 0

    readonly property string weatherCity: _data.weather?.city ?? ""
    readonly property real weatherLat: _data.weather?.lat ?? NaN
    readonly property real weatherLon: _data.weather?.lon ?? NaN
    readonly property bool hasLocation: weatherCity.length > 0 && Number.isFinite(weatherLat) && Number.isFinite(weatherLon)
    readonly property string weatherRegionLabel: _data.weather?.regionLabel
        ?? (hasLocation ? `${weatherLat.toFixed(2)}, ${weatherLon.toFixed(2)}` : "")
    readonly property var launcherHidden: _data.launcher?.hidden ?? []

    readonly property var _usageTokens: Theme.component.aiUsage ?? ({})
    readonly property int usageRefreshMinutes: _data.aiUsage?.refreshMinutes ?? _usageTokens.refreshMinutes ?? 5
    readonly property var usageHidden: _data.aiUsage?.hidden ?? []
    readonly property int warnLeftPct: _data.aiUsage?.warnLeftPct ?? _usageTokens.warnLeftPct ?? 20
    readonly property int critLeftPct: _data.aiUsage?.critLeftPct ?? _usageTokens.critLeftPct ?? 5
    readonly property int maxRefreshMinutes: 60

    readonly property var _widgets: ["dock", "mediaPill"]
    // The top bar: [{ zone, screen, items }], see islandLayout.js.
    readonly property var islands: _data.widgets?.islands ?? IslandLayout.defaults()
    // Internal panel: first output named like eDP/LVDS/DSI.
    readonly property string builtInOutput: Quickshell.screens.map(screen => screen.name)
        .find(name => /^(eDP|LVDS|DSI)/i.test(name)) ?? ""
    readonly property var corners: ["top-left", "top-right", "bottom-left", "bottom-right"]
    // Desktop widgets: sizes each type offers, in grid cells (columns x rows).
    readonly property var desktopWidgetSizes: ({
        clock: ["2x1", "2x2"], agenda: ["2x1", "2x2"],
        weather: ["1x1", "2x1", "2x2"], media: ["1x1", "2x1"], focus: ["1x1", "2x1"],
        usage: ["2x1"], system: ["2x2", "4x6"]
    })
    readonly property bool desktopWidgetsEnabled: _data.desktopWidgets?.enabled ?? true
    // Layout key (see DesktopWidgets.layoutKey) -> [{ type, size, col, row }]
    readonly property var desktopWidgetLayouts: _data.desktopWidgets?.layouts ?? ({})
    readonly property int calendarRefreshMinutes: _data.calendar?.refreshMinutes ?? 15
    readonly property int maxWorldZones: 8
    readonly property var worldZones: _data.clock?.worldZones ?? []
    readonly property string preferredPrimaryScreen: _data.displays?.primaryScreen ?? ""
    readonly property var inputOverrides: _data.input?.overrides ?? ({})
    readonly property var monitorOverrides: _data.displays?.overrides ?? ({})
    readonly property var idleOverrides: _data.idle?.overrides ?? ({})
    readonly property var notificationApps: _data.notifications?.apps ?? ({})
    readonly property var quietSchedule: _data.quiet?.schedule ?? ({ enabled: false, start: "22:00", end: "07:00", days: [true, true, true, true, true, true, true] })
    readonly property bool quietAllowCritical: _data.quiet?.allowCritical ?? true
    readonly property string lidAc: _data.power?.lidAc ?? "suspend"
    readonly property string lidBattery: _data.power?.lidBattery ?? "suspend"
    readonly property string profileAc: _data.power?.profileAc ?? "unchanged"
    readonly property string profileBattery: _data.power?.profileBattery ?? "unchanged"
    readonly property string terminalApp: _data.apps?.terminal ?? ""
    readonly property bool use12Hour: _data.time?.use12Hour ?? false
    readonly property bool showSeconds: _data.time?.showSeconds ?? false
    readonly property real textScale: _data.accessibility?.textScale ?? 1
    readonly property bool reducedMotion: _data.accessibility?.reducedMotion ?? false
    readonly property int cursorSize: _data.accessibility?.cursorSize ?? 24
    readonly property string loadError: _loadError // settings.json is invalid; nothing is written until it is repaired or reset
    readonly property string saveError: _saveError || _validationError
    // Shortcut rebinds: default key string -> new key string ("" = unbound).
    readonly property var shortcutOverrides: _data.shortcuts?.overrides ?? ({})
    // Look: { appearance, windows, contrast }. SettingsSystem saves it once the helper has applied
    // it outside the shell; `lookDraft` shows a change here at once while that is still running.
    readonly property var savedLook: ({ appearance: _savedAppearance, windows: _data.windows ?? {}, contrast: _data.accessibility?.contrast ?? false })
    property var lookDraft: null
    readonly property var look: lookDraft ?? savedLook
    readonly property var appearance: Object.assign({}, _lookDefaults.appearance, look.appearance)
    readonly property var windows: Object.assign({}, _lookDefaults.windows, look.windows)
    readonly property bool contrast: look.contrast
    readonly property var _lookDefaults: ({
        appearance: { scheme: "dark", accents: {}, surface: "default", dim: false, style: "dots", typography: "uling", fonts: {}, symbols: "standard", theme: "" },
        windows: { titleBars: true, barHeight: 30, titleAlign: "center", buttonSide: "right", buttonStyle: "dots", rounding: 12, border: 1, accentBorder: false, gaps: "standard" }
    })
    // v0.1 had one accent for one scheme. It is read as the accent of Dark, and SettingsSystem
    // moves it once the theme outside the shell has been applied from the new place.
    // The font sets of v0.1 and v0.2 previews are gone and read as the default, in the same way.
    readonly property bool legacyLook: _data.appearance?.accent !== undefined || _oldTypographies.includes(_data.appearance?.typography)
    readonly property var _oldTypographies: ["swiss", "industrial", "editorial"]
    readonly property var _savedAppearance: {
        const own = Object.assign({}, _data.appearance);
        if (own.accent !== undefined)
            own.accents = Object.assign({ dark: own.accent }, own.accents);
        delete own.accent;
        if (_oldTypographies.includes(own.typography))
            own.typography = "uling";
        return own;
    }
    readonly property bool workspacesEnabled: _data.workspaces?.enabled ?? true
    readonly property var workspaceRules: _data.workspaces?.rules ?? []
    readonly property int maxWorkspaceRules: 64
    // Safety binds that can never be changed (canonical form): Meta tap, leave session,
    // fallback terminal, Settings itself. Mirrors LOCKED_CANONICAL in scripts/settings-shortcuts.py.
    readonly property var lockedShortcuts: ["super_l", "super_r", "super + shift + escape", "super + shift + return", "super + comma"]
    readonly property var _modifierAliases: ({ "super": "super", "meta": "super", "mod4": "super", "logo": "super", "win": "super",
        "ctrl": "ctrl", "control": "ctrl", "alt": "alt", "mod1": "alt", "shift": "shift" })
    readonly property var _keyAliases: ({ "enter": "return", "kp_enter": "return", "esc": "escape", "page_up": "prior", "pgup": "prior",
        "page_down": "next", "pgdn": "next", "pgdown": "next" })
    readonly property var _weatherFields: ["city", "lat", "lon", "regionLabel"]
    readonly property var _usageFields: ["refreshMinutes", "hidden", "warnLeftPct", "critLeftPct"]
    property var _data: ({ version: 1 })
    property bool _ready: false
    property string _pending: ""
    property string _writing: ""
    property var _lastWritten: null
    property var _observed: null
    property string _loadError: ""
    property string _saveError: ""
    property string _validationError: ""

    function widgetEnabled(name: string): bool {
        return _data.widgets?.[name]?.enabled ?? true;
    }

    function widgetScreen(name: string): string {
        return _data.widgets?.[name]?.screen ?? "primary";
    }

    function itemShown(item: string): bool {
        return IslandLayout.shown(islands, item);
    }

    function setIslands(list) {
        return set("widgets.islands", list);
    }

    // Shows a bar item again next to the ones it belongs to, or hides it.
    function setItemShown(item, shown) {
        const result = shown ? IslandLayout.show(islands, item) : IslandLayout.move(islands, { item: item });
        return !result.error && setIslands(result.islands);
    }

    function calendarSourceShown(name: string, legacyId: string): bool {
        const hidden = _data.calendar?.hiddenSources ?? [];
        return !hidden.includes(name) && (!legacyId || !hidden.includes(legacyId));
    }

    // Structural check only; existence is verified by WorldClock.validateZone before adding.
    function _validTz(tz) {
        return typeof tz === "string" && tz.length <= 64
            && /^[A-Za-z][A-Za-z0-9_+-]*(?:\/[A-Za-z0-9_+-]+)*$/.test(tz);
    }

    function _validWorldZones(value) {
        if (!Array.isArray(value) || value.length > maxWorldZones)
            return false;
        const seen = new Set();
        for (const zone of value) {
            if (!_object(zone) || !_validTz(zone.tz) || seen.has(zone.tz))
                return false;
            if (typeof zone.label !== "string")
                return false;
            const label = zone.label.trim();
            if (label.length < 1 || label.length > 32)
                return false;
            seen.add(zone.tz);
        }
        return true;
    }

    function addZone(tz, label) {
        const zones = worldZones;
        if (!_validTz(tz) || zones.length >= maxWorldZones || zones.some(zone => zone.tz === tz))
            return false;
        let text = typeof label === "string" ? label.trim() : "";
        if (!text)
            text = tz.split("/").pop().replace(/_/g, " ");
        if (text.length > 32)
            return false;
        return set("clock.worldZones", zones.concat([{ tz: tz, label: text }]));
    }

    function removeZone(tz) {
        const zones = worldZones;
        if (!zones.some(zone => zone.tz === tz))
            return false;
        return set("clock.worldZones", zones.filter(zone => zone.tz !== tz));
    }

    function setCalendarSourceShown(name, shown, legacyId) {
        const hidden = (_data.calendar?.hiddenSources ?? []).filter(item => item !== name && item !== legacyId);
        if (!shown)
            hidden.push(name);
        set("calendar.hiddenSources", hidden);
    }

    function migrateCalendarSources(sources) {
        if (!ready || !_data.calendar?.hiddenSources?.length)
            return;
        const aliases = new Map(sources.filter(source => source.legacyId).map(source => [source.legacyId, source.id]));
        const hidden = _data.calendar.hiddenSources;
        if (hidden.some(id => aliases.has(id)))
            set("calendar.hiddenSources", Array.from(new Set(hidden.map(id => aliases.get(id) ?? id))));
    }

    // Order-, case- and alias-insensitive form of a key combination; "" when it has no key.
    function canonicalKey(keys) {
        const mods = [];
        const rest = [];
        for (const raw of String(keys ?? "").trim().split(/\s*\+\s*/)) {
            const part = raw.trim().toLowerCase();
            if (!part)
                continue;
            if (_modifierAliases[part] !== undefined) {
                if (!mods.includes(_modifierAliases[part]))
                    mods.push(_modifierAliases[part]);
            } else {
                rest.push(_keyAliases[part] ?? part);
            }
        }
        if (!rest.length)
            return "";
        return ["super", "ctrl", "alt", "shift"].filter(m => mods.includes(m)).concat(rest).join(" + ");
    }

    function _validInteger(value, low, high) {
        return Number.isInteger(value) && value >= low && value <= high;
    }

    function _validOverrides(group, value) {
        if (!_object(value))
            return false;
        for (const key of Object.keys(value)) {
            const v = value[key];
            if (group === "input") {
                if (key === "kbLayouts") {
                    if (!Array.isArray(v) || v.length < 1 || v.length > 4)
                        return false;
                    const seen = new Set();
                    for (const item of v) {
                        if (!_object(item) || typeof item.layout !== "string" || !/^[a-z]{2,8}$/.test(item.layout)
                                || typeof (item.variant ?? "") !== "string" || !/^[A-Za-z0-9_-]{0,32}$/.test(item.variant ?? "")
                                || Object.keys(item).some(k => !["layout", "variant"].includes(k)))
                            return false;
                        const identity = `${item.layout}/${item.variant ?? ""}`;
                        if (seen.has(identity))
                            return false;
                        seen.add(identity);
                    }
                } else if (key === "kbSwitch") {
                    if (!["none", "grp:win_space_toggle", "grp:alt_shift_toggle", "grp:caps_toggle"].includes(v))
                        return false;
                } else if (["leftHanded", "disableWhileTyping", "workspaceSwipe", "mouseNaturalScroll", "touchpadNaturalScroll", "tapToClick"].includes(key)) {
                    if (typeof v !== "boolean")
                        return false;
                } else if (["mouseScrollFactor", "touchpadScrollFactor"].includes(key)) {
                    if (!Number.isFinite(v) || v < 0.1 || v > 3 || Math.abs(v * 10 - Math.round(v * 10)) > 1e-6)
                        return false;
                } else if (key === "sensitivity") {
                    if (!Number.isFinite(v) || Math.abs(v) > 1)
                        return false;
                } else if (key === "devices") {
                    if (!_object(v) || Object.keys(v).some(name => !/^[A-Za-z0-9._:/+-]{1,96}$/.test(name) || !_object(v[name])
                            || Object.keys(v[name]).some(field => field === "sensitivity" ? !(Number.isFinite(v[name][field]) && Math.abs(v[name][field]) <= 1)
                                : field === "accelProfile" ? !["flat", "adaptive"].includes(v[name][field]) : true)))
                        return false;
                } else if (key === "repeatRate" ? !_validInteger(v, 1, 100)
                        : key === "repeatDelay" ? !_validInteger(v, 100, 2000) : true) {
                    return false;
                }
            } else if (group === "idle") {
                if (!["dim", "lock", "off", "suspend", "dimBattery", "lockBattery", "offBattery", "suspendAc"].includes(key) || !_validInteger(v, 0, 180))
                    return false;
            } else if (group === "shortcuts") {
                const format = /^[A-Za-z0-9_:+ -]{1,120}$/;
                if (!format.test(key) || lockedShortcuts.includes(canonicalKey(key)) || typeof v !== "string"
                        || (v !== "" && !format.test(v)))
                    return false;
                // Two shortcuts on one key are the helper's business: it knows which are asleep.
                if (v && (!canonicalKey(v) || lockedShortcuts.includes(canonicalKey(v))))
                    return false;
            } else if (group === "displays") {
                if (!/^[A-Za-z0-9._-]+$/.test(key) || !_object(v)
                        || Object.keys(v).some(k => k === "scale" ? ![1, 1.25, 1.5, 2].includes(v[k])
                            : k === "vrr" || k === "disabled" ? typeof v[k] !== "boolean"
                            : k === "mode" ? typeof v[k] !== "string" || !/^\d+x\d+@\d+(?:\.\d+)?$/.test(v[k])
                            : k === "position" ? typeof v[k] !== "string" || !/^\d+x\d+$/.test(v[k])
                            : k === "transform" ? !_validInteger(v[k], 0, 3)
                            : k === "mirror" ? typeof v[k] !== "string" || !/^[A-Za-z0-9._-]+$/.test(v[k]) : true))
                    return false;
            } else {
                return false;
            }
        }
        return true;
    }

    // Entries either have a cell, or the corner and offsets of the System monitor from before
    // the grid; DesktopWidgets turns those into a cell once it knows the screen.
    function _validWidgetLayouts(value) {
        if (!_object(value))
            return false;
        return Object.keys(value).every(key => {
            const entries = value[key];
            if (!/^[A-Za-z0-9._-]+(\+solo)?$/.test(key) || !Array.isArray(entries))
                return false;
            const seen = new Set();
            return entries.every(entry => {
                if (!_object(entry) || !Object.keys(desktopWidgetSizes).includes(entry.type)
                        || !desktopWidgetSizes[entry.type].includes(entry.size) || seen.has(entry.type))
                    return false;
                seen.add(entry.type);
                const fields = Object.keys(entry).sort().join();
                if (fields === "col,row,size,type")
                    return _validInteger(entry.col, 0, 99) && _validInteger(entry.row, 0, 99);
                return fields === "corner,offsetX,offsetY,size,type" && corners.includes(entry.corner)
                    && _validInteger(entry.offsetX, 0, 200) && _validInteger(entry.offsetY, 0, 200);
            });
        });
    }

    // An id from tokens.json. When reading the file only its form counts: tokens.json may not have
    // loaded yet, and Theme shows the default for an id that no longer exists.
    property bool _reading: false
    function _known(catalogue, id) {
        return typeof id === "string" && /^[a-z0-9-]{1,40}$/.test(id) && (_reading || Object.keys(catalogue).includes(id));
    }

    // QML has no \p{L}: it would match nothing.
    function _validFont(family) {
        return typeof family === "string" && /^[0-9A-Za-z\u00aa-\uffff ._+&'()-]{1,80}$/.test(family);
    }

    function _validAppearance(key, value) {
        switch (key) {
        case "accent": return typeof value === "string" && _reading;
        case "scheme": return _known(Theme.schemes, value);
        case "surface": return _known(Theme.surfaces, value);
        case "typography": return _known(Theme.typographies, value);
        case "fonts": return _object(value) && Object.keys(value).every(role => ["ui", "hero", "numeral", "mono"].includes(role) && _validFont(value[role]));
        case "accents": return _object(value) && Object.keys(value).every(scheme => _known(Theme.schemes, scheme)
            && typeof value[scheme] === "string" && (/^#[0-9A-Fa-f]{6}$/.test(value[scheme])
                || (_reading ? _known({}, value[scheme]) : (Theme.schemes[scheme].accents ?? []).some(p => p.id === value[scheme]))));
        case "dim": return typeof value === "boolean";
        case "style": return ["dots", "segmented", "level"].includes(value);
        case "symbols": return ["standard", "bold"].includes(value);
        case "theme": return typeof value === "string" && /^[a-z0-9-]{0,40}$/.test(value);
        }
        return false;
    }

    function _validWindows(key, value) {
        switch (key) {
        case "titleBars":
        case "accentBorder": return typeof value === "boolean";
        case "barHeight": return _validInteger(value, 24, 38) && value % 2 === 0;
        case "rounding": return _validInteger(value, 0, 20) && value % 2 === 0;
        case "border": return _validInteger(value, 0, 2);
        case "titleAlign": return ["left", "center"].includes(value);
        case "buttonSide": return ["right", "left", "hidden"].includes(value);
        case "buttonStyle": return ["dots", "mono", "glyphs"].includes(value);
        case "gaps": return ["none", "tight", "standard", "spacious"].includes(value);
        }
        return false;
    }

    function _validWorkspaces(key, value) {
        if (key !== "rules")
            return key === "enabled" && typeof value === "boolean";
        if (!Array.isArray(value) || value.length > maxWorkspaceRules)
            return false;
        const seen = new Set();
        return value.every(rule => {
            if (!_object(rule) || Object.keys(rule).sort().join() !== "app,follow,workspace" || typeof rule.app !== "string"
                    || !/^[^\x00-\x1f\x7f]{1,128}$/.test(rule.app) || seen.has(rule.app)
                    || !_validInteger(rule.workspace, 1, 10) || typeof rule.follow !== "boolean")
                return false;
            seen.add(rule.app);
            return true;
        });
    }

    function _object(value) {
        return value !== null && typeof value === "object" && !Array.isArray(value);
    }

    function _validValue(parts, value) {
        const key = parts[1];
        if (parts[0] === "widgets") {
            if (parts.length === 2)
                return key === "islands" && IslandLayout.valid(value);
            if (parts.length !== 3 || !_widgets.includes(key))
                return false;
            if (parts[2] === "enabled")
                return typeof value === "boolean";
            if (parts[2] === "screen")
                return key !== "mediaPill" && typeof value === "string" && !["laptop", "both"].includes(value)
                    && /^[A-Za-z0-9._-]+$/.test(value);
            return false;
        }
        if (parts.length !== 2 && !(parts[0] === "input" && parts[1] === "overrides" && parts.length === 3))
            return false;
        if (parts[0] === "desktopWidgets")
            return key === "enabled" ? typeof value === "boolean" : key === "layouts" && _validWidgetLayouts(value);
        if (parts[0] === "notifications" && key === "apps")
            return _object(value) && Object.keys(value).every(app => typeof app === "string" && app.trim().length > 0 && app.length <= 128 && _object(value[app])
                && ["enabled", "banners", "history", "sound", "critical"].every(k => typeof value[app][k] === "boolean")
                && Object.keys(value[app]).every(k => ["enabled", "banners", "history", "sound", "critical"].includes(k)));
        if (parts[0] === "quiet") {
            if (key === "allowCritical") return typeof value === "boolean";
            if (key === "schedule") return _object(value) && typeof value.enabled === "boolean"
                && typeof value.start === "string" && /^([01][0-9]|2[0-3]):[0-5][0-9]$/.test(value.start)
                && typeof value.end === "string" && /^([01][0-9]|2[0-3]):[0-5][0-9]$/.test(value.end)
                && value.start !== value.end && Array.isArray(value.days) && value.days.length === 7 && value.days.every(day => typeof day === "boolean")
                && Object.keys(value).every(k => ["enabled", "start", "end", "days"].includes(k));
        }
        if (parts[0] === "power") return key === "lidAc" || key === "lidBattery"
            ? ["suspend", "nothing"].includes(value)
            : (key === "profileAc" || key === "profileBattery") && ["unchanged", "power-saver", "balanced", "performance"].includes(value);
        if (parts[0] === "apps") return key === "terminal" && typeof value === "string" && (value === "" || /^[A-Za-z0-9._-]+$/.test(value));
        if (parts[0] === "launcher") return key === "hidden" && Array.isArray(value)
            && value.every(id => typeof id === "string" && /^[A-Za-z0-9._-]+$/.test(id));
        if (parts[0] === "time") return ["use12Hour", "showSeconds"].includes(key) && typeof value === "boolean";
        if (parts[0] === "accessibility") return key === "textScale" ? [1, 1.1, 1.25].includes(value)
            : key === "reducedMotion" || key === "contrast" ? typeof value === "boolean" : key === "cursorSize" && [24, 32, 48].includes(value);
        if (parts[0] === "input" && key === "overrides" && parts.length === 3)
            return _validOverrides("input", { [parts[2]]: value });
        if (parts[0] === "calendar")
            return key === "refreshMinutes" ? _validInteger(value, 1, 120)
                : key === "hiddenSources" && Array.isArray(value) && value.every(s => typeof s === "string");
        if (parts[0] === "clock")
            return key === "worldZones" && _validWorldZones(value);
        if (parts[0] === "appearance")
            return _validAppearance(key, value);
        if (parts[0] === "windows")
            return _validWindows(key, value);
        if (parts[0] === "workspaces")
            return _validWorkspaces(key, value);
        if (parts[0] === "displays" && key === "primaryScreen")
            return typeof value === "string" && (value === "" || /^[A-Za-z0-9._-]+$/.test(value));
        if (key === "overrides" && ["input", "displays", "idle", "shortcuts"].includes(parts[0]))
            return _validOverrides(parts[0], value);
        if (parts[0] === "weather") {
            if (key === "city" || key === "regionLabel")
                return typeof value === "string" && value.trim().length > 0;
            if (key === "lat" || key === "lon")
                return Number.isFinite(value) && Math.abs(value) <= (key === "lat" ? 90 : 180);
        } else if (parts[0] === "aiUsage" && _usageFields.includes(key)) {
            if (key === "hidden")
                return Array.isArray(value) && value.every(id => typeof id === "string");
            const minutes = key.endsWith("Minutes");
            return Number.isInteger(value) && value >= (minutes ? 1 : 0) && value <= (minutes ? maxRefreshMinutes : 100);
        }
        return false;
    }

    function _validDocument(doc) {
        if (!_object(doc) || doc.version !== 1)
            return false;
        for (const group of ["widgets", "desktopWidgets", "weather", "aiUsage", "calendar", "clock", "input", "displays", "idle", "shortcuts", "appearance", "windows", "workspaces", "notifications", "quiet", "power", "apps", "launcher", "time", "accessibility"]) {
            const section = doc[group];
            if (section === undefined)
                continue;
            if (!_object(section))
                return false;
            const keys = group === "widgets" ? _widgets : group === "desktopWidgets" ? ["enabled", "layouts"] : group === "weather" ? _weatherFields
                : group === "aiUsage" ? _usageFields : group === "calendar" ? ["refreshMinutes", "hiddenSources"]
                : group === "clock" ? ["worldZones"]
                : group === "displays" ? ["primaryScreen", "overrides"] : group === "appearance" ? ["accent"].concat(Object.keys(_lookDefaults.appearance))
                : group === "windows" ? Object.keys(_lookDefaults.windows) : group === "workspaces" ? ["enabled", "rules"]
                : group === "notifications" ? ["apps"] : group === "quiet" ? ["schedule", "allowCritical"]
                : group === "power" ? ["lidAc", "lidBattery", "profileAc", "profileBattery"]
                : group === "apps" ? ["terminal"] : group === "launcher" ? ["hidden"]
                : group === "time" ? ["use12Hour", "showSeconds"]
                : group === "accessibility" ? ["textScale", "reducedMotion", "cursorSize", "contrast"] : ["overrides"];
            for (const key of keys) {
                const value = section[key];
                if (value === undefined)
                    continue;
                if (group === "widgets") {
                    if (!_object(value) || ["enabled", "screen"].some(
                            leaf => value[leaf] !== undefined && !_validValue([group, key, leaf], value[leaf])))
                        return false;
                } else if (!_validValue([group, key], value)) {
                    return false;
                }
            }
        }
        return true;
    }

    function set(path, value) {
        const parts = path.split(".");
        if (typeof value === "string")
            value = value.trim();
        if (!_ready || _loadError)
            return false;
        if (!_validValue(parts, value)) {
            _validationError = "That settings value was rejected.";
            return false;
        }
        _validationError = "";
        const [group, key, leaf] = parts;
        const current = _data[group]?.[key];
        if ((leaf ? current?.[leaf] : current) === value && path !== "input.overrides")
            return true;
        const section = Object.assign({}, _data[group]);
        section[key] = leaf ? Object.assign({}, current, { [leaf]: value }) : value;
        _data = Object.assign({}, _data, { [group]: section });
        _save();
        return true;
    }

    // The whole look at once: a scheme and its accent belong together.
    function setLook(next) {
        if (!_ready || _loadError)
            return false;
        for (const group of ["appearance", "windows"]) {
            if (Object.keys(next[group]).some(key => !_validValue([group, key], next[group][key]))) {
                _validationError = "That settings value was rejected.";
                return false;
            }
        }
        _validationError = "";
        const doc = Object.assign({}, _data, { appearance: next.appearance, windows: next.windows });
        if (next.contrast !== (_data.accessibility?.contrast ?? false))
            doc.accessibility = Object.assign({}, _data.accessibility, { contrast: next.contrast });
        for (const group of ["appearance", "windows"]) {
            if (!Object.keys(doc[group]).length)
                delete doc[group];
        }
        if (JSON.stringify(doc) === JSON.stringify(_data))
            return true;
        _data = doc;
        _save();
        return true;
    }

    // City lookup sets the whole location at once so the forecast never sees half of it.
    function setWeather(city, lat, lon, regionLabel) {
        if (!_ready || _loadError)
            return false;
        const text = value => typeof value === "string" ? value.trim() : value;
        const next = { city: text(city), lat: lat, lon: lon, regionLabel: text(regionLabel) };
        if (!_validValue(["weather", "city"], next.city) || !_validValue(["weather", "lat"], next.lat)
                || !_validValue(["weather", "lon"], next.lon) || !_validValue(["weather", "regionLabel"], next.regionLabel)) {
            _validationError = "That settings value was rejected.";
            return false;
        }
        _validationError = "";
        _data = Object.assign({}, _data, { weather: next });
        _save();
        return true;
    }

    function reset(): void {
        if (!_ready)
            return;
        _loadError = "";
        _saveError = "";
        _validationError = "";
        // The default terminal is a default-apps choice, like the xdg ones, so reset keeps it.
        const terminal = _data.apps?.terminal;
        const fresh = terminal ? { version: 1, apps: { terminal: terminal } } : { version: 1 };
        lookDraft = null;
        _data = fresh;
        _save();
    }

    function openConfigFolder(): void {
        Apps.run(["sh", "-c", 'mkdir -p -- "$1" && exec xdg-open "$1"', "_", configDir]);
    }

    function _save() {
        if (_loadError)
            return;
        _pending = JSON.stringify(_data, null, 2) + "\n";
        _writeNext();
    }

    function _writeNext() {
        if (_writing || !_pending)
            return;
        _writing = _pending;
        _pending = "";
        writer.command = ["sh", "-c",
            'umask 077; mkdir -p -- "$1" || exit; tmp=$(mktemp -- "$2.XXXXXX") || exit; '
            + 'trap \'rm -f -- "$tmp"\' EXIT; trap \'exit 1\' HUP INT TERM; '
            + 'printf "%s" "$3" > "$tmp" && mv -fT -- "$tmp" "$2"', "_", configDir, path, _writing];
        writer.running = true;
    }

    function _firstPhysicalScreen() {
        return Quickshell.screens.map(screen => screen.name)
            .find(name => name !== "FALLBACK" && !name.startsWith("HEADLESS-")) ?? "";
    }

    function _migrateWidgetScreens(widgets) {
        if (!_object(widgets))
            return false;
        let changed = false;
        // The fixed islands of older versions too: IslandLayout.migrate reads them next.
        for (const key of _widgets.concat(["leftIsland", "statsIsland", "aiUsageIsland", "centreIsland", "rightIsland"])) {
            const widget = widgets[key];
            if (!_object(widget) || widget.screen === undefined)
                continue;
            if (key === "mediaPill") {
                delete widget.screen;
                changed = true;
            } else if (widget.screen === "laptop") {
                const target = builtInOutput || _firstPhysicalScreen();
                if (target)
                    widget.screen = target;
                else
                    delete widget.screen;
                changed = true;
            }
        }
        return changed;
    }

    // The first desktop layout is the System monitor where it was before the grid. New widgets
    // are only ever added by the user. Returns whether the document changed.
    function _seedDesktopWidgets(doc) {
        if (!_object(doc) || doc.desktopWidgets !== undefined || !_object(doc.widgets?.sysMonitor))
            return false;
        const old = doc.widgets.sysMonitor;
        if ((old.enabled !== undefined && typeof old.enabled !== "boolean")
                || (old.screen !== undefined && typeof old.screen !== "string"))
            throw new Error("invalid sysMonitor");
        const layouts = {};
        if (old.enabled !== false) {
            const entry = () => ({
                type: "system", size: "4x6",
                corner: old.corner ?? corners[0], offsetX: old.offsetX ?? 0, offsetY: old.offsetY ?? 0
            });
            const builtIn = builtInOutput || _firstPhysicalScreen();
            const screen = old.screen === undefined || old.screen === "laptop" ? builtIn
                : old.screen === "primary" ? (doc.displays?.primaryScreen || builtIn) : old.screen;
            if (screen) {
                layouts[screen] = [entry()];
                // Without a chosen screen it was hidden while the laptop was used alone.
                if (old.screen !== undefined && [builtIn, "laptop", "primary"].includes(old.screen))
                    layouts[builtIn + "+solo"] = [entry()];
            }
        }
        doc.desktopWidgets = { layouts: layouts };
        if (_object(doc.widgets))
            delete doc.widgets.sysMonitor;
        return true;
    }

    function _acceptFile(text) {
        if (text === _observed)
            return;
        _observed = text;
        if (text === _lastWritten)
            return;
        _lastWritten = null;
        try {
            const parsed = JSON.parse(text);
            const screensMigrated = _migrateWidgetScreens(parsed?.widgets);
            const seeded = _seedDesktopWidgets(parsed);
            const widgetsMigrated = IslandLayout.migrate(parsed) || seeded || screensMigrated;
            // A bar that cannot be read is no reason to refuse the other settings.
            if (parsed?.widgets?.islands !== undefined && !IslandLayout.valid(parsed.widgets.islands)) {
                console.warn("Settings: invalid widgets.islands; using the default top bar");
                delete parsed.widgets.islands;
            }
            // Nor is an own font: the set's font takes its place.
            const fonts = parsed?.appearance?.fonts;
            if (fonts !== undefined && !_validAppearance("fonts", fonts)) {
                parsed.appearance.fonts = _object(fonts) ? ["ui", "hero", "numeral", "mono"].filter(role => _validFont(fonts[role]))
                    .reduce((kept, role) => Object.assign(kept, { [role]: fonts[role] }), {}) : {};
            }
            _reading = true;
            const valid = _validDocument(parsed);
            _reading = false;
            if (!valid)
                throw new Error("invalid settings");
            _data = parsed;
            _loadError = "";
            _saveError = "";
            _validationError = "";
            if (widgetsMigrated)
                _save();
            return;
        } catch (e) {
            _reading = false;
        }
        _loadError = "Invalid settings.json. Repair the file or reset settings to continue.";
        console.warn("Settings: invalid settings.json; keeping the last good settings");
    }

    // Ensure the directory exists before watching: settings.json may not exist yet.
    Process {
        id: prepareDir
        command: ["mkdir", "-p", "--", root.configDir]
        running: true
        onExited: () => store.path = root.path
    }

    // Theme must not import Settings (Settings reads Theme), so we feed it the choices.
    Binding {
        target: Theme
        property: "choices"
        value: Object.assign({ contrast: root.contrast }, root.appearance)
    }
    Binding { target: Theme; property: "textScale"; value: root.textScale }
    Binding { target: Theme; property: "reducedMotion"; value: root.reducedMotion }

    FileView {
        id: store
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            // A reload after the last pending write reads the final on-disk version.
            if (!root.saving)
                root._acceptFile(text());
            root._ready = true;
        }
        onLoadFailed: error => {
            if (root.saving)
                return;
            root._observed = null;
            root._lastWritten = null;
            if (error === FileViewError.FileNotFound) {
                if (!root._ready) {
                    root._data = { version: 1 };
                    root._saveError = "";
                    root._validationError = "";
                }
                // Deleting a valid file at runtime leaves the last good data editable.
                root._loadError = "";
            } else {
                root._loadError = "Settings could not be loaded. Repair the file or reset settings to continue.";
                console.warn("Settings: could not load settings.json; keeping the last good settings");
            }
            // Keep Reset available; set() and _save() refuse to write while loadError is set.
            root._ready = true;
        }
    }

    Process {
        id: writer
        onExited: code => {
            if (code === 0) {
                root._lastWritten = root._writing;
                root._saveError = "";
            } else {
                root._saveError = "Settings could not be saved.";
                console.warn("Settings: could not save", root.path);
            }
            root._writing = "";
            if (root._pending)
                Qt.callLater(root._writeNext);
            else
                store.reload();
        }
    }
}
