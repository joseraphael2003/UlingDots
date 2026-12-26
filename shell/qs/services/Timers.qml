pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    readonly property string stateDir: Quickshell.env("HOME") + "/.local/state/uling-dots"
    readonly property string wakeHelper: "/usr/local/bin/uling-dots-wake"
    readonly property int minuteMs: 60000
    readonly property int roundsPerCycle: 4
    readonly property int longBreakMinutes: 15
    readonly property int maxMinutes: 99 // Keep MM:SS on the island.
    readonly property var dayLetters: ["M", "T", "W", "T", "F", "S", "S"]
    readonly property var dayNames: ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]

    // False until alarms.json has loaded. It stays false after loadError, which keeps every edit,
    // tick, wake-up change and save off, so a damaged file is never overwritten.
    property bool ready: false
    property string loadError: ""
    // unchecked until the startup probe (or a wake request) resolves it.
    property string wakeHelperState: "unchecked"
    readonly property bool wakeHelperPresent: wakeHelperState === "present"
    readonly property bool wakeHelperChecked: wakeHelperState !== "unchecked"
    property bool lastWakeOk: true
    property var alarms: []
    property var _lastFired: ({})
    property var _lastProgrammed: null
    property var _wakeRequest: null
    property double _lastAlarmCheck: 0
    property bool _wakePending: false


    // endsAt is Unix epoch milliseconds; pausedRemaining is a duration in milliseconds.
    readonly property var _defaultPreferences: ({ workMinutes: 25, breakMinutes: 5, shimmer: true })
    property var _pomodoro: Object.assign({ endsAt: 0, phase: "work", round: 1, pausedRemaining: 0 }, _defaultPreferences)
    readonly property int workMinutes: _pomodoro.workMinutes
    readonly property int breakMinutes: _pomodoro.breakMinutes
    readonly property bool shimmer: _pomodoro.shimmer
    readonly property string phase: _pomodoro.phase
    readonly property int round: _pomodoro.round
    readonly property bool running: _pomodoro.endsAt > 0
    readonly property bool paused: _pomodoro.pausedRemaining > 0
    readonly property bool active: running || paused
    readonly property int phaseMinutes: phase === "work" ? workMinutes : phase === "longBreak" ? longBreakMinutes : breakMinutes
    readonly property string phaseLabel: phase === "work" ? "Focus" : phase === "longBreak" ? "Long break" : "Break"
    property int _runningSeconds: 0
    readonly property int totalPhaseSeconds: Math.max(1, phaseMinutes * 60)
    readonly property int remainingSeconds: running ? _runningSeconds
        : paused ? Math.ceil(_pomodoro.pausedRemaining / 1000) : totalPhaseSeconds
    readonly property real progress: active ? Math.max(0, Math.min(1, 1 - remainingSeconds / totalPhaseSeconds)) : 0
    readonly property string endsAtLabel: running && _pomodoro.endsAt > 0
        ? TimeFormat.time(new Date(_pomodoro.endsAt)) : ""
    readonly property string countdown: formatDuration(remainingSeconds)

    function formatDuration(seconds) {
        return String(Math.floor(seconds / 60)).padStart(2, "0") + ":" + String(seconds % 60).padStart(2, "0");
    }

    function _validLength(value, fallback) {
        return Number.isInteger(value) && value >= 1 && value <= maxMinutes ? value : fallback;
    }

    function _updatePomodoro(changes) {
        _pomodoro = Object.assign({}, _pomodoro, changes);
        _save();
    }

    function setLength(forWork, minutes) {
        if (ready && !active && _validLength(minutes, 0))
            _updatePomodoro(forWork ? { workMinutes: minutes } : { breakMinutes: minutes });
    }

    function setShimmer(on) {
        if (ready && shimmer !== on)
            _updatePomodoro({ shimmer: on });
    }

    // Focus lengths and shimmer back to their defaults; alarms and wake records stay.
    function resetPreferences() {
        if (ready && !active)
            _updatePomodoro(_defaultPreferences);
    }

    function start() {
        if (!ready || running)
            return;
        const remaining = paused ? _pomodoro.pausedRemaining : phaseMinutes * minuteMs;
        _runningSeconds = Math.ceil(remaining / 1000);
        _updatePomodoro({ endsAt: Date.now() + remaining, pausedRemaining: 0 });
    }

    function pause() {
        if (!running)
            return;
        const now = Date.now();
        const remaining = _pomodoro.endsAt - now;
        if (remaining <= 0)
            _tickPomodoro(now);
        else
            _updatePomodoro({ endsAt: 0, pausedRemaining: remaining });
    }

    function reset() {
        if (ready)
            _updatePomodoro({ endsAt: 0, pausedRemaining: 0, phase: "work", round: 1 });
    }

    function skip() {
        if (!ready)
            return;
        const next = phase === "work" ? (round === roundsPerCycle ? "longBreak" : "break") : "work";
        const nextRound = next === "work" ? round % roundsPerCycle + 1 : round;
        _runningSeconds = 0;
        _updatePomodoro({ endsAt: 0, pausedRemaining: 0, phase: next, round: nextRound });
    }

    function nextInLabel(alarm, nowDate) {
        if (!alarm || !alarm.enabled)
            return "";
        const nowMs = nowDate ? nowDate.getTime() : Date.now();
        const at = _occurrence(alarm, nowMs, 1);
        if (!at || at <= nowMs)
            return "";
        const totalMins = Math.max(1, Math.ceil((at - nowMs) / minuteMs));
        const days = Math.floor(totalMins / 1440);
        const hours = Math.floor((totalMins % 1440) / 60);
        const mins = totalMins % 60;
        if (days > 0)
            return `in ${days}d ${hours}h`;
        if (hours > 0)
            return `in ${hours}h ${mins}m`;
        return `in ${mins}m`;
    }

    function _tickPomodoro(now) {
        if (!running)
            return;
        const remaining = Math.ceil((_pomodoro.endsAt - now) / 1000);
        if (remaining > 0) {
            _runningSeconds = remaining;
            return;
        }
        const finished = phaseLabel;
        // Queue the next phase without starting it; the island returns to wall time.
        const next = phase === "work" ? (round === roundsPerCycle ? "longBreak" : "break") : "work";
        const nextRound = next === "work" ? round % roundsPerCycle + 1 : round;
        _updatePomodoro({ endsAt: 0, phase: next, round: nextRound });
        _ring(finished + " complete", phaseLabel + " is ready to start.", false);
    }

    function validAlarmTime(time) {
        return typeof time === "string" && /^(?:[01][0-9]|2[0-3]):[0-5][0-9]$/.test(time);
    }

    function _normalizeDays(days) {
        return Array.isArray(days) ? [1, 2, 3, 4, 5, 6, 7].filter(day => days.includes(day)) : [];
    }

    function saveAlarm(id, time, label, days, wake) {
        if (!ready || !validAlarmTime(time))
            return;
        _checkAlarms(Date.now());
        const current = id ? alarms.find(alarm => alarm.id === id) : null;
        if (id && !current)
            return;
        const next = {
            id: id || ("a" + Date.now().toString(36) + Math.random().toString(36).slice(2)),
            time: time,
            label: label.trim(),
            days: _normalizeDays(days),
            enabled: current ? current.enabled : true,
            wake: wake,
            activeSince: Date.now()
        };
        alarms = current ? alarms.map(alarm => alarm === current ? next : alarm) : alarms.concat([next]);
        _alarmsChanged();
    }

    function setAlarmEnabled(id, enabled) {
        if (!ready)
            return;
        _checkAlarms(Date.now());
        const activeSince = Date.now();
        alarms = alarms.map(alarm => alarm.id === id && alarm.enabled !== enabled
            ? Object.assign({}, alarm, { enabled: enabled, activeSince: activeSince }) : alarm);
        _alarmsChanged();
    }

    function removeAlarm(id) {
        if (!ready)
            return;
        _checkAlarms(Date.now());
        alarms = alarms.filter(alarm => alarm.id !== id);
        delete _lastFired[id];
        _alarmsChanged();
    }

    // Traverse local calendar days, rather than adding 24-hour intervals across DST.
    function _occurrence(alarm, now, direction) {
        const day = new Date(now);
        const hour = Number(alarm.time.slice(0, 2));
        const minute = Number(alarm.time.slice(3));
        for (let offset = 0; offset <= 7; ++offset) {
            const date = new Date(day.getFullYear(), day.getMonth(), day.getDate() + direction * offset, hour, minute);
            const weekday = date.getDay() || 7;
            if (alarm.days.length && !alarm.days.includes(weekday))
                continue;
            const at = date.getTime();
            if (direction > 0 ? at > now : at <= now)
                return at;
        }
        return 0;
    }

    function _checkAlarms(now) {
        if (!ready)
            return;
        // Catch occurrences crossed while asleep, but no backlog from before shell startup.
        const minuteStart = Math.floor(now / minuteMs) * minuteMs;
        const since = !_lastAlarmCheck || now < _lastAlarmCheck ? minuteStart - 1 : _lastAlarmCheck;
        _lastAlarmCheck = now;
        let due = null;
        for (const alarm of alarms) {
            if (!alarm.enabled)
                continue;
            const at = _occurrence(alarm, now, -1);
            if (at > since && at >= alarm.activeSince && at !== _lastFired[alarm.id]) {

                _lastFired[alarm.id] = at;
                if (!due)
                    due = [];
                due.push(alarm);
            }
        }
        if (!due)
            return;
        if (due.some(alarm => !alarm.days.length)) {
            alarms = alarms.map(alarm => !alarm.days.length && due.includes(alarm)
                ? Object.assign({}, alarm, { enabled: false }) : alarm);
        }
        _alarmsChanged();
        for (const alarm of due)
            _ring(alarm.label || "Alarm", alarm.time, true);
    }

    function _alarmsChanged() {
        _save();
        refreshWake();
    }

    function _ring(summary, body, critical) {
        Quickshell.execDetached(["notify-send", "-a", "UlingDots Clock", "-i", "alarm-symbolic",
                                "-u", critical ? "critical" : "normal", "--", summary, body]);
        Quickshell.execDetached(["sh", "-c", 'if [ -r "$1" ] && command -v paplay >/dev/null 2>&1; then exec paplay "$1"; fi',
                                "_", "/usr/share/sounds/freedesktop/stereo/alarm-clock-elapsed.oga"]);
    }

    function refreshWake() {
        if (!ready)
            return;
        if (wakeProcess.running) {
            _wakePending = true;
            return;
        }
        _wakePending = false;
        const now = Date.now();
        const nowEpoch = Math.floor(now / 1000);
        let earliest = Infinity;
        for (const alarm of alarms) {
            if (alarm.enabled && alarm.wake)
                earliest = Math.min(earliest, _occurrence(alarm, now, 1));
        }
        let wakeEpoch = null;
        if (Number.isFinite(earliest)) {
            const targetEpoch = Math.floor(earliest / 1000);
            if (targetEpoch > nowEpoch)
                wakeEpoch = targetEpoch - 60 > nowEpoch ? targetEpoch - 60 : targetEpoch;
        }
        if (wakeEpoch === null && _lastProgrammed === null) {
            lastWakeOk = true;
            return;
        }
        if (wakeEpoch !== null && wakeEpoch === _lastProgrammed && lastWakeOk)
            return;

        const args = wakeEpoch === null ? ["clear"] : ["set", String(wakeEpoch)];
        _wakeRequest = { epoch: wakeEpoch };
        wakeProcess.command = ["sh", "-c", 'test -x "$1" || exit 42; exec sudo -n "$@"', "_", wakeHelper].concat(args);
        wakeProcess.running = true;
    }

    function _save() {
        state.setText(JSON.stringify({ version: 1, alarms: alarms, pomodoro: _pomodoro, lastFired: _lastFired,
                                       lastProgrammed: _lastProgrammed }));
    }

    // Whether everything in the file would survive _restore. A missing activeSince is a known older format.
    function _intact(saved) {
        const programmed = saved?.lastProgrammed ?? null;
        return saved?.version === 1 && Array.isArray(saved.alarms)
            && saved.alarms.every(alarm => typeof alarm?.id === "string" && validAlarmTime(alarm.time))
            && (programmed === null || Number.isInteger(programmed) && programmed > 0);
    }

    function _load(text) {
        let saved = null;
        try {
            saved = JSON.parse(text);
        } catch (error) {
            console.warn("Timers: cannot parse alarms.json:", error);
        }
        if (_intact(saved))
            _restore(saved);
        else
            _loadFailed();
    }

    function _loadFailed() {
        loadError = "Alarms could not be loaded. The file was left untouched.";
    }

    function retryLoad() {
        if (!ready)
            state.reload();
    }

    function openFolder() {
        Apps.run(["xdg-open", stateDir]);
    }

    // `saved` is an intact document, or null on first run.
    function _restore(saved) {
        loadError = "";
        const now = Date.now();
        let migratedActiveSince = false;
        if (saved) {
            alarms = saved.alarms.map(alarm => {
                const activeSince = Number.isFinite(alarm.activeSince) ? alarm.activeSince : now;
                if (!Number.isFinite(alarm.activeSince))
                    migratedActiveSince = true;
                return { id: alarm.id, time: alarm.time, label: typeof alarm.label === "string" ? alarm.label : "",
                         days: _normalizeDays(alarm.days), enabled: alarm.enabled === true, wake: alarm.wake === true,
                         activeSince: activeSince };
            });
            _lastProgrammed = saved.lastProgrammed ?? null;
            const fired = Object.create(null);
            for (const alarm of alarms) {
                if (Number.isFinite(saved.lastFired?.[alarm.id]))
                    fired[alarm.id] = saved.lastFired[alarm.id];
            }
            _lastFired = fired;
            const p = saved.pomodoro;
            if (p) {
                const ends = Number.isFinite(p.endsAt) && p.endsAt > 0 ? p.endsAt : 0;
                _runningSeconds = Math.max(0, Math.ceil((ends - Date.now()) / 1000));
                _pomodoro = {
                    endsAt: ends,
                    phase: p.phase === "break" || p.phase === "longBreak" ? p.phase : "work",
                    round: Number.isInteger(p.round) && p.round >= 1 && p.round <= roundsPerCycle ? p.round : 1,
                    pausedRemaining: !ends && Number.isFinite(p.pausedRemaining)
                        ? Math.min(maxMinutes * minuteMs, Math.max(0, p.pausedRemaining)) : 0,
                    workMinutes: _validLength(p.workMinutes, workMinutes),
                    breakMinutes: _validLength(p.breakMinutes, breakMinutes),
                    shimmer: p.shimmer !== false
                };
            }
        }
        ready = true;
        if (migratedActiveSince)
            _save();
        _tickPomodoro(now);
        _checkAlarms(now);
        if (!wakeProcess.running)
            refreshWake();
    }

    // Independent of alarms/state load: resolve whether the helper exists at startup.
    Process {
        id: wakeHelperProbe
        command: ["test", "-x", root.wakeHelper]
        onExited: code => root.wakeHelperState = code === 0 ? "present" : "missing"
    }

    Component.onCompleted: wakeHelperProbe.running = true

    FileView {
        id: state
        path: root.stateDir + "/alarms.json"
        atomicWrites: true
        printErrors: false
        onLoaded: {
            if (!root.ready)
                root._load(text());
        }
        onLoadFailed: error => {
            if (root.ready)
                return;
            if (error === FileViewError.FileNotFound)
                makeStateDir.running = true;
            else {
                console.warn("Timers: cannot load alarms.json:", FileViewError.toString(error));
                root._loadFailed();
            }
        }
        onSaveFailed: error => console.warn("Timers: cannot save alarms.json:", FileViewError.toString(error))
    }

    Process {
        id: makeStateDir
        command: ["mkdir", "-p", "-m", "700", "--", root.stateDir]
        onExited: code => {
            if (code !== 0)
                console.warn("Timers: cannot create", root.stateDir);
            root._restore(null);
        }
    }

    Process {
        id: wakeProcess
        onExited: code => {
            const request = root._wakeRequest;
            root._wakeRequest = null;
            root.wakeHelperState = code === 42 ? "missing" : "present";
            root.lastWakeOk = code === 0;
            if (code === 0 && request) {
                root._lastProgrammed = request.epoch;
                root._save();
            }
            if (code !== 0 && code !== 42)
                console.warn("Timers: uling-dots-wake exited with code", code);
            if (root._wakePending)
                Qt.callLater(root.refreshWake);
        }
    }

    Timer {
        interval: 30000
        repeat: true
        running: root.ready
        onTriggered: {
            const now = Date.now();
            root._checkAlarms(now);
            root.refreshWake();
        }
    }

    Timer {
        interval: 1000
        repeat: true
        running: root.ready && root.running
        onTriggered: root._tickPomodoro(Date.now())
    }

    // A normal, unprivileged system-bus signal subscription. The poll covers systems without logind/gdbus.
    Process {
        running: root.ready
        command: ["gdbus", "monitor", "--system", "--dest", "org.freedesktop.login1", "--object-path", "/org/freedesktop/login1"]
        stdout: SplitParser {
            onRead: line => {
                if (!line.includes("org.freedesktop.login1.Manager.PrepareForSleep (false,)"))
                    return;
                const now = Date.now();
                root._tickPomodoro(now);
                root._checkAlarms(now);
                root.refreshWake();
            }
        }
    }
}
