pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules

// AI plan usage for the island, popup and widget. scripts/ai-usage.py knows the providers (Claude,
// Codex, Antigravity and the user's own in ~/.config/uling-dots/usage.d) and reports percent LEFT.
// Fetches only while something shows it (`islandVisible` / `panelVisible` / `widgetVisible`).
// Last good data is cached at ~/.local/state/uling-dots/ai-usage.json and shown until it is stale;
// a window whose reset time has passed reads 100 % until the next fetch.
Singleton {
    id: root

    readonly property bool islandVisible: ShellRegistry.islandInstances.some(island => island.aiUsageShown)
    property bool panelVisible: false
    property bool widgetVisible: false // set by DesktopWidgets
    readonly property bool active: islandVisible || panelVisible || widgetVisible
    readonly property bool busy: fetchProc.running || listProc.running

    readonly property var tok: Theme.component.aiUsage ?? ({})
    readonly property int intervalMs: Settings.usageRefreshMinutes * 60000
    readonly property int staleMs: Math.max(tok.staleMinutes ?? 15, Settings.usageRefreshMinutes + 5) * 60000

    readonly property string script: Quickshell.shellDir + "/../../scripts/ai-usage.py"
    readonly property string statePath: Quickshell.env("HOME") + "/.local/state/uling-dots/ai-usage.json"

    // Installed providers: [{ id, name, color, icon }]
    property var providers: []
    readonly property var enabledProviders: providers.filter(p => !Settings.usageHidden.includes(p.id))
    readonly property bool available: enabledProviders.length > 0
    // id -> { plan, windows: [{ label, group, leftPct | value, resetsAtMs }], fetchedAtMs }
    property var _data: ({})
    // id -> why the latest fetch failed
    property var errors: ({})
    property double _attemptMs: 0

    // Ticks every minute so countdowns, staleness and passed resets re-evaluate.
    SystemClock {
        id: clock
        precision: SystemClock.Minutes
    }
    readonly property double nowMs: Math.max(Date.now(), clock.date.getTime())

    // ---- public model --------------------------------------------------------------------

    // [{ id, name, color, icon, plan, error, fetched, fresh, groups: [{ title, windows }] }]
    // window: { label, value, leftPct (-1 = none), resetsAtMs, status: ok | warn | crit | unavailable }
    readonly property var services: enabledProviders.map(p => {
        const data = _data[p.id];
        const fresh = !!data && nowMs - data.fetchedAtMs < staleMs;
        const groups = [];
        for (const w of fresh ? data.windows : []) {
            const passed = w.resetsAtMs > 0 && w.resetsAtMs <= nowMs;
            const left = w.leftPct === undefined ? -1 : passed ? 100 : w.leftPct;
            let group = groups.find(g => g.title === w.group);
            if (!group)
                groups.push(group = { title: w.group, windows: [] });
            group.windows.push({
                label: w.label,
                value: w.value ?? "",
                leftPct: left,
                resetsAtMs: passed ? 0 : w.resetsAtMs,
                status: w.value ? "ok" : statusFor(left)
            });
        }
        return {
            id: p.id,
            name: p.name,
            color: Theme.color.aiUsage[p.id] ?? (p.color || Theme.color.text),
            icon: _brandIcons[p.id] ?? p.icon,
            plan: data?.plan ?? "",
            error: errors[p.id] ?? "",
            fetched: !!data,
            fresh: fresh,
            groups: groups
        };
    })
    readonly property var _brandIcons: ({
        claude: Qt.resolvedUrl("../assets/brand/claude.svg"),
        codex: Qt.resolvedUrl("../assets/brand/openai.svg"),
        antigravity: Qt.resolvedUrl("../assets/brand/antigravity.svg")
    })

    // The window at `index` (0 = shortest) of the group with the least left; null when unknown.
    function lowest(service, index) {
        let found = null;
        for (const group of service.groups) {
            const w = group.windows[index];
            if (w && (!found || (w.leftPct >= 0 && (found.leftPct < 0 || w.leftPct < found.leftPct))))
                found = w;
        }
        return found;
    }

    // Island meters, top to bottom. Services that only report a balance have no meter.
    readonly property var islandRows: services
        .filter(s => !s.groups.length || lowest(s, 0)?.leftPct >= 0)
        .slice(0, tok.islandMaxRows ?? 4)
        .map(s => ({ color: s.color, leftPct: lowest(s, 0)?.leftPct ?? -1 }))

    function statusFor(left) {
        if (!(left >= 0))
            return "unavailable";
        if (left <= Settings.critLeftPct)
            return "crit";
        if (left <= Settings.warnLeftPct)
            return "warn";
        return "ok";
    }

    // "2h 28m", "5d 16h", "12m"; "–" when unknown.
    function resetLabel(resetsAtMs) {
        if (!(resetsAtMs > nowMs))
            return "–";
        const mins = Math.ceil((resetsAtMs - nowMs) / 60000);
        if (mins < 60)
            return `${mins}m`;
        const hrs = Math.floor(mins / 60);
        if (hrs < 24)
            return `${hrs}h ${mins % 60}m`;
        return `${Math.floor(hrs / 24)}d ${hrs % 24}h`;
    }

    // Opening a panel is throttled; Settings' explicit refresh is not, and also looks for new providers.
    function refresh() {
        if (Date.now() - _attemptMs > 60000)
            _fetch();
    }

    function refreshNow() {
        _attemptMs = 0;
        listProc.running = true;
    }

    // ---- fetching ------------------------------------------------------------------------

    function _fetch() {
        if (fetchProc.running || !available)
            return;
        _attemptMs = Date.now();
        fetchProc.command = ["python3", script, "fetch", ...enabledProviders.map(p => p.id)];
        fetchProc.running = true;
    }

    function _fetchDue() {
        if (!active || !_cacheRead)
            return;
        const missing = enabledProviders.some(p => !_data[p.id] && !errors[p.id]);
        if (missing || Date.now() - _attemptMs >= intervalMs)
            _fetch();
    }

    function _apply(result) {
        const data = Object.assign({}, _data);
        const failed = Object.assign({}, errors);
        for (const id in result) {
            if (result[id].error) {
                failed[id] = result[id].error;
            } else {
                delete failed[id];
                data[id] = Object.assign({ fetchedAtMs: Date.now() }, result[id]);
            }
        }
        errors = failed;
        _data = data;
        _saveCache();
    }

    property bool _cacheRead: false
    onActiveChanged: _fetchDue()
    onIntervalMsChanged: Qt.callLater(_fetchDue)
    onEnabledProvidersChanged: Qt.callLater(_fetchDue)

    Timer {
        interval: 30000
        repeat: true
        running: root.active
        onTriggered: root._fetchDue()
    }

    Process {
        id: listProc
        running: true
        command: ["python3", root.script, "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.providers = JSON.parse(text);
                } catch (e) {}
                root._fetchDue();
            }
        }
    }

    Process {
        id: fetchProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root._apply(JSON.parse(text));
                } catch (e) {}
            }
        }
    }

    // ---- cache ---------------------------------------------------------------------------

    function _saveCache() {
        const dir = statePath.slice(0, statePath.lastIndexOf("/"));
        saveProc.command = ["sh", "-c", 'mkdir -p "$1" && printf "%s" "$2" > "$3"', "_",
            dir, JSON.stringify({ version: 4, attemptMs: _attemptMs, data: _data }), statePath];
        saveProc.running = true;
    }

    Process { id: saveProc }

    FileView {
        path: root.statePath
        printErrors: false
        onLoaded: {
            try {
                const c = JSON.parse(text());
                if (c.version === 4) {
                    root._data = c.data;
                    root._attemptMs = c.attemptMs;
                }
            } catch (e) {}
            root._cacheRead = true;
            root._fetchDue();
        }
        onLoadFailed: {
            root._cacheRead = true;
            root._fetchDue();
        }
    }
}
