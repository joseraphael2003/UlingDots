pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Wraps Notifications.dnd with timed auto-off modes (30 min, 1 hour, until 07:00, custom
// deadline, indefinite), a fixed range and the weekly schedule from Settings.quietSchedule
// (days[0] is Monday and means the day it starts).
// Precedence: manual mode > range > weekly schedule. A manual mode is never shortened and
// does not remove a range still to come; when it ends inside an active range or schedule,
// that takes over. Turning Quiet off ends a running range for good and dismisses the
// current scheduled window.
// Mode, absolute deadline, range and the last scheduled window the user ended early persist
// in ~/.local/state/uling-dots/quiet.json.
Singleton {
    id: root

    readonly property bool active: Notifications.dnd
    // "30m" | "1h" | "tomorrow" | "custom" | "indefinite" | "range" | "schedule"
    property string mode: "indefinite"
    property double endsAtMs: 0
    // Fixed range in epoch ms; both 0 when there is none.
    property double rangeStartMs: 0
    property double rangeEndMs: 0
    readonly property bool hasRange: rangeEndMs > rangeStartMs
    property string loadError: "" // quiet.json is unreadable; it is left untouched

    property bool _writable: false
    property double _dismissedStart: 0 // start of the scheduled window that should stay off
    property double _parsedDismissed: 0
    property bool _stateLoaded: false
    property bool _restored: false
    property bool _hasSavedState: false
    property string _parsedMode: "indefinite"
    property double _parsedEnds: 0
    property double _parsedRangeStart: 0
    property double _parsedRangeEnd: 0

    readonly property string subtitle: {
        if (!active) {
            if (hasRange && rangeStartMs > Date.now())
                return "STARTS " + TimeFormat.time(new Date(rangeStartMs));
            return "Off";
        }
        if (mode === "30m")
            return "For 30m";
        if (mode === "1h")
            return "For 1h";
        if (mode === "tomorrow")
            return "Until " + TimeFormat.time(new Date(endsAtMs));
        if (mode === "custom")
            return "Until " + TimeFormat.time(new Date(endsAtMs));
        if (mode === "range" && hasRange)
            return TimeFormat.time(new Date(rangeStartMs)) + "-" + TimeFormat.time(new Date(rangeEndMs));
        if (mode === "schedule")
            return endsAtMs > 0 ? "Scheduled · " + TimeFormat.time(new Date(endsAtMs)) : "Scheduled";
        return "On";
    }

    readonly property string endsLabel: {
        if (!active) {
            if (hasRange && rangeStartMs > Date.now())
                return "STARTS " + TimeFormat.time(new Date(rangeStartMs));
            return "OFF";
        }
        if (mode === "range" && hasRange)
            return "ENDS " + TimeFormat.time(new Date(rangeEndMs));
        if (endsAtMs <= 0)
            return "UNTIL OFF";
        return "ENDS " + TimeFormat.time(new Date(endsAtMs));
    }

    onActiveChanged: {
        if (root._restored)
            root._reschedule();
    }

    onEndsAtMsChanged: {
        if (root._restored)
            root._reschedule();
    }

    function _isManualMode(m) {
        return m === "30m" || m === "1h" || m === "tomorrow" || m === "custom" || m === "indefinite";
    }

    function _isSettableMode(m) {
        return m === "30m" || m === "1h" || m === "tomorrow" || m === "indefinite";
    }

    function _rangeCovers(dateMs) {
        return hasRange && dateMs >= rangeStartMs && dateMs < rangeEndMs;
    }

    function _clearRangeFields() {
        rangeEndMs = 0;
        rangeStartMs = 0;
    }

    function setEnabled(on) {
        const next = !!on;
        if (next === Notifications.dnd)
            return true;
        if (next) {
            if (mode === "custom" || mode === "range" || mode === "schedule")
                mode = "indefinite";
            _applyModeEnds(mode);
            Notifications.setDnd(true);
        } else {
            const now = Date.now();
            _dismissedStart = scheduledWindow(new Date(now))?.start ?? 0;
            if (_rangeCovers(now))
                _clearRangeFields();
            if (mode === "range")
                mode = "indefinite";
            endsAtMs = 0;
            Notifications.setDnd(false);
        }
        _saveState();
        _reschedule();
        return true;
    }

    function toggle() {
        return setEnabled(!active);
    }

    function setMode(nextMode) {
        if (!_isSettableMode(nextMode))
            return false;
        mode = nextMode;
        _applyModeEnds(nextMode);
        if (!Notifications.dnd)
            Notifications.setDnd(true);
        _saveState();
        _reschedule();
        return true;
    }

    // Custom deadline: only future instants are accepted.
    function setUntil(ms) {
        if (typeof ms !== "number" || !Number.isFinite(ms) || ms <= Date.now())
            return false;
        mode = "custom";
        endsAtMs = ms;
        if (!Notifications.dnd)
            Notifications.setDnd(true);
        _saveState();
        _reschedule();
        return true;
    }

    // Fixed range: return false and change nothing for invalid input. A past start with a
    // future end begins at once; a range already running is replaced as a whole.
    function setRange(start, end) {
        const now = Date.now();
        if (typeof start !== "number" || typeof end !== "number"
                || !Number.isFinite(start) || !Number.isFinite(end)
                || end <= start || end <= now)
            return false;
        rangeEndMs = end;
        rangeStartMs = start;
        if (active) {
            if (_isManualMode(mode)) {
                // Manual mode wins until it ends; the range stays stored.
            } else if (mode === "range") {
                if (start <= now) {
                    endsAtMs = end;
                } else {
                    const window = scheduledWindow(new Date(now));
                    if (window && window.start !== _dismissedStart) {
                        mode = "schedule";
                        endsAtMs = window.end;
                    } else {
                        mode = "range";
                        endsAtMs = 0;
                        if (Notifications.dnd)
                            Notifications.setDnd(false);
                    }
                }
            } else if (mode === "schedule" && start <= now) {
                mode = "range";
                endsAtMs = end;
            }
        } else if (start <= now) {
            mode = "range";
            endsAtMs = end;
            Notifications.setDnd(true);
        } else {
            mode = "range";
            endsAtMs = 0;
        }
        _saveState();
        _reschedule();
        return true;
    }

    function clearRange() {
        if (!hasRange)
            return false;
        const now = Date.now();
        _clearRangeFields();
        if (mode === "range") {
            if (active) {
                const window = scheduledWindow(new Date(now));
                if (window && window.start !== _dismissedStart) {
                    mode = "schedule";
                    endsAtMs = window.end;
                } else {
                    mode = "indefinite";
                    endsAtMs = 0;
                    if (Notifications.dnd)
                        Notifications.setDnd(false);
                }
            } else {
                mode = "indefinite";
                endsAtMs = 0;
            }
        }
        _saveState();
        _reschedule();
        return true;
    }

    // The scheduled window containing `date`, as { start, end } in ms, or null.
    function scheduledWindow(date) {
        const plan = Settings.quietSchedule;
        if (!plan.enabled)
            return null;
        const [startH, startM] = plan.start.split(":").map(Number);
        const [endH, endM] = plan.end.split(":").map(Number);
        const overnight = plan.end < plan.start ? 1 : 0;
        for (const back of [0, 1]) { // today's window, or yesterday's running past midnight
            const at = (days, h, m) => new Date(date.getFullYear(), date.getMonth(), date.getDate() - back + days, h, m);
            const start = at(0, startH, startM);
            const end = at(overnight, endH, endM);
            if (plan.days[(start.getDay() + 6) % 7] && date >= start && date < end)
                return { start: start.getTime(), end: end.getTime() };
        }
        return null;
    }

    // Reconciles Quiet with the precedence manual > range > weekly schedule at the current
    // instant. Called on every change, on the exact deadline timer and by the 15 s poll.
    function _followSchedule() {
        if (!_restored)
            return;
        const now = Date.now();
        let changed = false;

        // An expired range is dropped.
        if (hasRange && now >= rangeEndMs) {
            _clearRangeFields();
            changed = true;
        }

        if (active) {
            if (_isManualMode(mode)) {
                // A manual mode is never shortened.
                if (endsAtMs > 0 && now >= endsAtMs) {
                    endsAtMs = 0;
                    changed = true;
                    if (_rangeCovers(now)) {
                        mode = "range";
                        endsAtMs = rangeEndMs;
                    } else {
                        const window = scheduledWindow(new Date(now));
                        if (window && window.start !== _dismissedStart) {
                            mode = "schedule";
                            endsAtMs = window.end;
                        } else {
                            Notifications.setDnd(false);
                        }
                    }
                }
            } else if (mode === "range") {
                if (_rangeCovers(now)) {
                    if (endsAtMs !== rangeEndMs) {
                        endsAtMs = rangeEndMs;
                        changed = true;
                    }
                } else {
                    const window = scheduledWindow(new Date(now));
                    if (window && window.start !== _dismissedStart) {
                        mode = "schedule";
                        endsAtMs = window.end;
                    } else {
                        mode = hasRange ? "range" : "indefinite";
                        endsAtMs = 0;
                        Notifications.setDnd(false);
                    }
                    changed = true;
                }
            } else if (mode === "schedule") {
                if (_rangeCovers(now)) {
                    mode = "range";
                    endsAtMs = rangeEndMs;
                    changed = true;
                } else {
                    const window = scheduledWindow(new Date(now));
                    if (window && window.start !== _dismissedStart) {
                        if (endsAtMs !== window.end) {
                            endsAtMs = window.end;
                            changed = true;
                        }
                    } else {
                        endsAtMs = 0;
                        Notifications.setDnd(false);
                        changed = true;
                    }
                }
            }
        } else if (_rangeCovers(now)) {
            mode = "range";
            endsAtMs = rangeEndMs;
            Notifications.setDnd(true);
            changed = true;
        } else {
            const window = scheduledWindow(new Date(now));
            if (window && window.start !== _dismissedStart) {
                mode = "schedule";
                endsAtMs = window.end;
                Notifications.setDnd(true);
                changed = true;
            } else if (!hasRange && mode === "range") {
                mode = "indefinite";
                changed = true;
            }
        }

        if (changed)
            _saveState();
        _reschedule();
    }

    function _applyModeEnds(m) {
        const now = new Date();
        if (m === "30m") {
            endsAtMs = now.getTime() + 30 * 60 * 1000;
        } else if (m === "1h") {
            endsAtMs = now.getTime() + 3600 * 1000;
        } else if (m === "tomorrow") {
            const target = new Date(now.getTime());
            target.setDate(target.getDate() + 1);
            target.setHours(7, 0, 0, 0);
            endsAtMs = target.getTime();
        } else {
            endsAtMs = 0;
        }
    }

    function _saveState() {
        if (!_writable || !_restored)
            return;
        const payload = { mode: root.mode, endsAtMs: root.endsAtMs, dismissedStart: root._dismissedStart };
        if (hasRange)
            payload.range = { start: root.rangeStartMs, end: root.rangeEndMs };
        state.setText(JSON.stringify(payload));
    }

    function _unreadable(reason) {
        _writable = false;
        loadError = "Quiet settings could not be loaded. The file was left untouched.";
        console.warn("Quiet: quiet.json left untouched:", reason);
    }

    function _reschedule() {
        expiryTimer.stop();
        if (!_restored)
            return;
        const now = Date.now();
        let next = 0;
        const consider = ms => {
            if (ms > now && (next === 0 || ms < next))
                next = ms;
        };
        if (root.active && root.endsAtMs > 0)
            consider(root.endsAtMs);
        if (hasRange) {
            consider(rangeStartMs);
            consider(rangeEndMs);
        }
        if (next === 0)
            return;
        expiryTimer.interval = Math.max(1, Math.min(next - now, 2147483647));
        expiryTimer.start();
    }

    function _tryRestore() {
        if (_restored || !_stateLoaded || !Notifications.stateLoaded)
            return;
        _restored = true;
        const now = Date.now();
        const savedMode = _hasSavedState ? _parsedMode : "indefinite";
        _dismissedStart = _parsedDismissed;
        rangeEndMs = _hasSavedState ? _parsedRangeEnd : 0;
        rangeStartMs = _hasSavedState ? _parsedRangeStart : 0;
        if (hasRange && rangeEndMs <= now)
            _clearRangeFields();
        mode = savedMode;
        endsAtMs = 0;

        let ends = _hasSavedState ? _parsedEnds : 0;
        if (ends > 0 && ends <= now) {
            // Expired deadline: clear it immediately and enforce Quiet off.
            ends = 0;
            if (Notifications.dnd)
                Notifications.setDnd(false);
        }

        if (Notifications.dnd) {
            if (savedMode === "range")
                endsAtMs = _rangeCovers(now) ? rangeEndMs : 0;
            else if (savedMode !== "indefinite" && ends > now)
                endsAtMs = ends;
            else
                endsAtMs = 0;
        } else {
            endsAtMs = 0;
        }

        _reschedule();
        _saveState();
        _followSchedule();
    }

    Connections {
        target: Settings
        function onQuietScheduleChanged() { root._followSchedule(); }
    }

    // Wall-clock polling also covers waking from sleep.
    Timer {
        interval: 15000
        repeat: true
        running: root._restored && (Settings.quietSchedule.enabled || root.hasRange || root.endsAtMs > 0)
        onTriggered: root._followSchedule()
    }

    Connections {
        target: Notifications
        function onDndChanged() {
            if (!root._restored) {
                root._reschedule();
                return;
            }
            if (!Notifications.dnd) {
                if (root.endsAtMs !== 0) {
                    root.endsAtMs = 0;
                    root._saveState();
                }
            }
            root._reschedule();
        }
        function onStateLoadedChanged() {
            root._tryRestore();
        }
    }

    Timer {
        id: expiryTimer
        repeat: false
        onTriggered: root._followSchedule()
    }

    FileView {
        id: state
        path: Quickshell.env("HOME") + "/.local/state/uling-dots/quiet.json"
        printErrors: false
        onLoaded: {
            try {
                const obj = JSON.parse(text());
                const modes = ["30m", "1h", "tomorrow", "custom", "indefinite", "schedule", "range"];
                if (!obj || typeof obj !== "object" || Array.isArray(obj)
                        || !modes.includes(obj.mode)
                        || !Number.isFinite(obj.endsAtMs) || obj.endsAtMs < 0
                        || (obj.dismissedStart !== undefined
                            && (!Number.isFinite(obj.dismissedStart) || obj.dismissedStart < 0)))
                    throw new Error("unexpected content");
                let rangeStart = 0;
                let rangeEnd = 0;
                if (obj.range !== undefined) {
                    if (!obj.range || typeof obj.range !== "object" || Array.isArray(obj.range)
                            || typeof obj.range.start !== "number" || typeof obj.range.end !== "number"
                            || !Number.isFinite(obj.range.start) || !Number.isFinite(obj.range.end)
                            || obj.range.end <= obj.range.start)
                        throw new Error("unexpected range");
                    rangeStart = obj.range.start;
                    rangeEnd = obj.range.end;
                } else if (obj.mode === "range") {
                    throw new Error("missing range");
                }
                root._parsedMode = obj.mode;
                root._parsedEnds = obj.endsAtMs;
                root._parsedDismissed = obj.dismissedStart === undefined ? 0 : obj.dismissedStart;
                root._parsedRangeStart = rangeStart;
                root._parsedRangeEnd = rangeEnd;
                root._hasSavedState = true;
                root._writable = true;
            } catch (e) {
                root._unreadable(e);
            }
            root._stateLoaded = true;
            root._tryRestore();
        }
        onLoadFailed: error => {
            root._writable = error === FileViewError.FileNotFound; // first run
            if (!root._writable)
                root._unreadable(FileViewError.toString(error));
            root._stateLoaded = true;
            root._tryRestore();
        }
    }
}
