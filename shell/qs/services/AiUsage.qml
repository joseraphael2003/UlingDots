pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules

// AI plan usage for the AI usage island.
//   Claude + Codex: `omp usage --json` (omp's own OAuth logins; one call returns every provider).
//   Antigravity:    `agy usage --json` (two model groups, each with a 5-hour and a weekly bucket).
// Everything is normalised to percent LEFT. Account emails/ids never leave the parser.
// Fetches only while the island, panel or widget is visible (`islandVisible` / `panelVisible` / `widgetVisible`).
// Last good data is cached at ~/.local/state/uling-dots/ai-usage.json and shown until it is
// `staleMinutes` old; a window whose reset time has passed reads 0 % until the next fetch.
Singleton {
    id: root

    readonly property bool islandVisible: ShellRegistry.islandInstances.some(island => island.aiUsageShown)
    property bool panelVisible: false
    property bool widgetVisible: false // set by DesktopWidgets
    readonly property bool active: islandVisible || panelVisible || widgetVisible
    readonly property bool busy: ompProc.running || agyProc.running

    readonly property var tok: Theme.component.aiUsage ?? ({})
    readonly property int warnLeftPct: Settings.warnLeftPct
    readonly property int critLeftPct: Settings.critLeftPct
    readonly property int ompIntervalMs: Settings.ompRefreshMinutes * 60000
    readonly property int agyIntervalMs: Settings.agyRefreshMinutes * 60000
    readonly property int staleMs: Math.max(1, tok.staleMinutes ?? 15) * 60000
    readonly property string timeoutSec: String(tok.fetchTimeoutSec ?? 20)

    readonly property string home: Quickshell.env("HOME")
    property string ompBin: ""
    property string agyBin: ""
    // True once `omp` or `agy` is found on PATH or in ~/.local/bin.
    readonly property bool available: ompBin.length > 0 || agyBin.length > 0
    readonly property string statePath: home + "/.local/state/uling-dots/ai-usage.json"

    // Normalised source data: { plan, windows: { "5h": [ { leftPct, resetsAtMs }, ... ], "7d": [...] } }
    // (one candidate per signed-in account, no identifiers; the lowest after reset handling wins)
    property var claude: null
    property var codex: null
    // { groups: { gemini: { "5h": [...], "7d": [...] }, thirdParty: { ... } } }
    property var antigravity: null
    // Last successful fetch (freshness) vs last attempt (scheduling, so failures don't retry every tick).
    property double ompFetchedAtMs: 0
    property double agyFetchedAtMs: 0
    property double _ompAttemptMs: 0
    property double _agyAttemptMs: 0
    property bool ompFailed: false
    property bool agyFailed: false

    // Ticks every minute so countdowns, staleness and passed resets re-evaluate.
    SystemClock {
        id: clock
        precision: SystemClock.Minutes
    }
    readonly property double nowMs: Math.max(Date.now(), clock.date.getTime())

    // A failed latest fetch makes the source unavailable; the cached values stay for recovery.
    readonly property bool ompFresh: !ompFailed && ompFetchedAtMs > 0 && (nowMs - ompFetchedAtMs) < staleMs
    readonly property bool agyFresh: !agyFailed && agyFetchedAtMs > 0 && (nowMs - agyFetchedAtMs) < staleMs

    // ---- public model --------------------------------------------------------------------

    // leftPct is -1 when unavailable; status: "ok" | "warn" | "crit" | "unavailable"
    function _metric(id, service, title, subtitle, candidates, fresh) {
        let left = -1;
        let resets = 0;
        if (fresh && Array.isArray(candidates)) {
            for (const c of candidates) {
                if (!Number.isFinite(c?.leftPct))
                    continue;
                let r = Number(c.resetsAtMs) || 0;
                const passed = r > 0 && r <= nowMs;
                const l = passed ? 100 : c.leftPct;
                if (passed)
                    r = 0;
                if (left < 0 || l < left) {
                    left = l;
                    resets = r;
                }
            }
        }
        return {
            id: id,
            service: service,
            title: title,
            subtitle: subtitle,
            leftPct: left,
            resetsAtMs: resets,
            status: statusFor(left)
        };
    }

    readonly property var metrics: {
        const cw = claude?.windows ?? {};
        const xw = codex?.windows ?? {};
        const g = antigravity?.groups ?? {};
        const cPlan = claude?.plan ?? "Claude";
        const xPlan = codex?.plan ?? "ChatGPT";
        return [
            _metric("claude-5h", "claude", "Claude · 5h", cPlan, cw["5h"], ompFresh),
            _metric("claude-7d", "claude", "Claude · 7d", cPlan, cw["7d"], ompFresh),
            _metric("codex-5h", "codex", "Codex · 5h", xPlan, xw["5h"], ompFresh),
            _metric("codex-7d", "codex", "Codex · 7d", xPlan, xw["7d"], ompFresh),
            _metric("ag-gemini-5h", "antigravity", "Antigravity · 5h", "Gemini models", g.gemini?.["5h"], agyFresh),
            _metric("ag-gemini-7d", "antigravity", "Antigravity · Weekly", "Gemini models", g.gemini?.["7d"], agyFresh),
            _metric("ag-3p-5h", "antigravity", "Antigravity · 5h", "Claude & GPT models", g.thirdParty?.["5h"], agyFresh),
            _metric("ag-3p-7d", "antigravity", "Antigravity · Weekly", "Claude & GPT models", g.thirdParty?.["7d"], agyFresh)
        ];
    }

    // Collapsed island: 5-hour % left per service, top to bottom. Antigravity = the group
    // with less left (unavailable groups ignored).
    readonly property var islandRows: {
        const m = metrics;
        const ag = [m[4].leftPct, m[6].leftPct].filter(v => v >= 0);
        return [
            { service: "claude", leftPct: m[0].leftPct },
            { service: "codex", leftPct: m[2].leftPct },
            { service: "antigravity", leftPct: ag.length ? Math.min(...ag) : -1 }
        ];
    }

    function statusFor(left) {
        if (!(left >= 0))
            return "unavailable";
        if (left <= critLeftPct)
            return "crit";
        if (left <= warnLeftPct)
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

    // Opening a panel is throttled; Settings' explicit refresh bypasses the timer.
    function refresh() {
        const now = Date.now();
        if (now - _ompAttemptMs > 20000)
            _fetchOmp();
        if (now - _agyAttemptMs > 20000)
            _fetchAgy();
    }

    function refreshNow() {
        _fetchOmp();
        _fetchAgy();
    }

    // ---- fetching ------------------------------------------------------------------------
    // Output is applied only once the process has exited 0 AND stdout has been collected
    // (the two signals can arrive in either order).

    function _cmd(bin) {
        return ["timeout", "--kill-after=5", timeoutSec, bin, "usage", "--json"];
    }

    property var _ompExit: null
    property var _ompText: null
    property var _agyExit: null
    property var _agyText: null

    function _fetchOmp() {
        if (ompProc.running || !ompBin)
            return;
        _ompAttemptMs = Date.now();
        _ompExit = null;
        _ompText = null;
        ompProc.command = _cmd(ompBin);
        ompProc.running = true;
    }

    function _fetchAgy() {
        if (agyProc.running || !agyBin)
            return;
        _agyAttemptMs = Date.now();
        _agyExit = null;
        _agyText = null;
        agyProc.command = _cmd(agyBin);
        agyProc.running = true;
    }

    function _finishOmp() {
        if (_ompExit === null || _ompText === null)
            return;
        let ok = false;
        if (_ompExit === 0) {
            try {
                ok = _applyOmp(_ompText);
            } catch (e) {}
        }
        _ompText = "";
        ompFailed = !ok;
        if (ok) {
            ompFetchedAtMs = Date.now();
            _saveCache();
        }
    }

    function _finishAgy() {
        if (_agyExit === null || _agyText === null)
            return;
        let ok = false;
        if (_agyExit === 0) {
            try {
                ok = _applyAgy(_agyText);
            } catch (e) {}
        }
        _agyText = "";
        agyFailed = !ok;
        if (ok) {
            agyFetchedAtMs = Date.now();
            _saveCache();
        }
    }

    function _fetchDue() {
        const now = Date.now();
        if (now - Math.max(ompFetchedAtMs, _ompAttemptMs) >= ompIntervalMs)
            _fetchOmp();
        if (now - Math.max(agyFetchedAtMs, _agyAttemptMs) >= agyIntervalMs)
            _fetchAgy();
    }

    property bool _cacheRead: false
    onActiveChanged: if (active && _cacheRead) _fetchDue()
    onOmpIntervalMsChanged: if (active && _cacheRead) Qt.callLater(_fetchDue)
    onAgyIntervalMsChanged: if (active && _cacheRead) Qt.callLater(_fetchDue)

    Timer {
        interval: 30000
        repeat: true
        running: root.active
        onTriggered: root._fetchDue()
    }

    // ---- parsing -------------------------------------------------------------------------

    function _planLabel(provider, meta) {
        if (provider === "anthropic") {
            const p = String(meta?.subscriptionPlan ?? "").trim();
            return p ? `Claude ${p}` : "Claude";
        }
        const p = String(meta?.planType ?? "").trim();
        return p ? `ChatGPT ${p.charAt(0).toUpperCase()}${p.slice(1)}` : "ChatGPT";
    }

    // One candidate per signed-in account and window; _metric picks the lowest after resets.
    function _ompSource(reports, provider) {
        const mine = reports.filter(r => r?.provider === provider);
        if (mine.length === 0)
            return null;
        const windows = {};
        let plan = "";
        for (const r of mine) {
            if (!plan)
                plan = _planLabel(provider, r.metadata);
            for (const l of (r.limits ?? [])) {
                const wid = l?.scope?.windowId;
                if (wid !== "5h" && wid !== "7d")
                    continue;
                const a = l.amount ?? {};
                const num = v => typeof v === "number" && Number.isFinite(v);
                let frac = NaN;
                if (num(a.remainingFraction))
                    frac = a.remainingFraction;
                else if (num(a.usedFraction))
                    frac = 1 - a.usedFraction;
                else if (num(a.used) && num(a.limit) && a.limit > 0)
                    frac = 1 - a.used / a.limit;
                if (!Number.isFinite(frac))
                    continue;
                windows[wid] = windows[wid] ?? [];
                windows[wid].push({
                    leftPct: Math.max(0, Math.min(100, Math.round(frac * 100))),
                    resetsAtMs: Number(l.window?.resetsAt) || 0
                });
            }
        }
        return { plan: plan, windows: windows };
    }

    function _applyOmp(text) {
        const data = JSON.parse(text);
        const reports = Array.isArray(data?.reports) ? data.reports : null;
        if (!reports)
            return false;
        claude = _ompSource(reports, "anthropic");
        codex = _ompSource(reports, "openai-codex");
        return true;
    }

    // Bucket ids look like "gemini-weekly", "gemini-5h", "3p-weekly", "3p-5h".
    function _applyAgy(text) {
        const data = JSON.parse(text);
        if (data?.status !== "SUCCESS" || !Array.isArray(data?.command?.data?.groups))
            return false;
        const groups = {};
        for (const g of data.command.data.groups) {
            for (const b of (g?.buckets ?? [])) {
                const id = String(b?.id ?? "");
                const key = id.startsWith("gemini-") ? "gemini" : id.startsWith("3p-") ? "thirdParty" : "";
                const wid = b?.window === "5h" ? "5h" : b?.window === "weekly" ? "7d" : "";
                const rem = b?.remaining_fraction;
                if (!key || !wid || typeof rem !== "number" || !Number.isFinite(rem))
                    continue;
                const reset = b.reset_time ? Date.parse(b.reset_time) : 0;
                groups[key] = groups[key] ?? {};
                groups[key][wid] = [{
                    leftPct: Math.max(0, Math.min(100, Math.round(rem * 100))),
                    resetsAtMs: Number.isFinite(reset) ? reset : 0
                }];
            }
        }
        antigravity = { groups: groups };
        return true;
    }

    Process {
        id: ompProc
        stdout: StdioCollector {
            onStreamFinished: {
                root._ompText = text;
                root._finishOmp();
            }
        }
        onExited: code => {
            root._ompExit = code;
            root._finishOmp();
        }
    }

    Process {
        id: agyProc
        stdout: StdioCollector {
            onStreamFinished: {
                root._agyText = text;
                root._finishAgy();
            }
        }
        onExited: code => {
            root._agyExit = code;
            root._finishAgy();
        }
    }

    Process {
        id: binProbe
        running: true
        command: ["sh", "-c",
            'for name in omp agy; do '
            + 'bin=$(command -v "$name" 2>/dev/null || true); '
            + 'if [ -z "$bin" ] && [ -x "$HOME/.local/bin/$name" ]; then bin="$HOME/.local/bin/$name"; fi; '
            + 'printf "%s\\n" "$bin"; done']
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.split("\n");
                root.ompBin = (lines[0] ?? "").trim();
                root.agyBin = (lines[1] ?? "").trim();
                if (root.active && root._cacheRead)
                    root._fetchDue();
            }
        }
    }

    // ---- cache ---------------------------------------------------------------------------
    // One writer at a time; a save requested while one runs is written (with the latest
    // combined snapshot) when it finishes.

    property bool _savePending: false

    function _saveCache() {
        if (saveProc.running) {
            _savePending = true;
            return;
        }
        _savePending = false;
        const dir = statePath.slice(0, statePath.lastIndexOf("/"));
        const serialized = JSON.stringify({
            version: 3,
            ompFetchedAtMs: ompFetchedAtMs,
            agyFetchedAtMs: agyFetchedAtMs,
            claude: claude,
            codex: codex,
            antigravity: antigravity
        });
        saveProc.command = ["sh", "-c", 'mkdir -p "$1" && printf "%s" "$2" > "$3"', "_", dir, serialized, statePath];
        saveProc.running = true;
    }

    Process {
        id: saveProc
        onExited: if (root._savePending) root._saveCache()
    }

    FileView {
        id: cacheView
        path: root.statePath
        printErrors: false
        onLoaded: {
            try {
                const c = JSON.parse(text());
                if (c.version !== 3)
                    throw "old cache format, refetch";
                root.claude = c.claude ?? null;
                root.codex = c.codex ?? null;
                root.antigravity = c.antigravity ?? null;
                root.ompFetchedAtMs = Number(c.ompFetchedAtMs) || 0;
                root.agyFetchedAtMs = Number(c.agyFetchedAtMs) || 0;
            } catch (e) {}
            root._cacheRead = true;
            if (root.active)
                root._fetchDue();
        }
        onLoadFailed: {
            root._cacheRead = true;
            if (root.active)
                root._fetchDue();
        }
    }
}
