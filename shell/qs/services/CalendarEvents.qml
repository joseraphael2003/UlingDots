pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Google (or any iCal) calendar events, read-only. scripts/calendar-events.py fetches the
// feeds in ~/.config/uling-dots/calendars.json and writes ~/.cache/uling-dots/calendar.json;
// this service runs it every 15 min (and on refresh()) and exposes the result.
//
// API for the UI:
//   ready (bool), updated (string ISO), sources ([{ id, name }]), errors ([{ name, error }])
//   eventsOn(year, month0, day) -> [{ calendar, category, tag, title, location, start, end, allDay,
//       isRange, rangeDay, rangeDays, rangeStart, rangeEnd, untilLabel }]
//     category: "class" | "school" | "holiday" | "personal" | "due" (colour: Theme.color.calendar[category])
//     isRange: covers more than one day; rangeDay is 1-based ("DAY 3/14"); rangeStart/rangeEnd say
//     whether this day is the first/last of the range; untilLabel e.g. "UNTIL JAN 4".
//     Order per day: ranges, then all-day, then timed by start.
//   hasEvents(year, month0, day) -> bool
//   categoriesOn(year, month0, day) -> unique categories of the day's single-day events (for dots)
//   rangesOn(year, month0, day) -> [{ category, rangeStart, rangeEnd }] (for the range line)
//   upcoming(limit) -> next `limit` events from now across future days (multi-day ranges once)
//   error: plain one-line message from the last failed refresh, "" after a good one; last good data stays
//   refresh()
Singleton {
    id: root

    readonly property string script: Quickshell.shellDir + "/../../scripts/calendar-events.py"
    readonly property string cachePath: Quickshell.env("HOME") + "/.cache/uling-dots/calendar.json"
    readonly property int refreshMs: Settings.calendarRefreshMinutes * 60 * 1000
    readonly property bool refreshing: fetcher.running
    readonly property var categoryColors: Theme.color.calendar

    property bool ready: false
    property string updated: ""
    property string error: ""
    property var sources: []
    property var _errors: []
    property var _fetchExit: null
    property var _fetchError: null
    readonly property var errors: _errors.filter(error => _sourceShown(error.sourceId ?? error.name))
    readonly property var _legacySourceIds: new Map(sources.filter(source => source.legacyId)
        .map(source => [source.id, source.legacyId]))
    property var _byDay: ({}) // "YYYY-MM-DD" -> [event]

    function _key(y, m0, d) {
        return y + "-" + String(m0 + 1).padStart(2, "0") + "-" + String(d).padStart(2, "0");
    }

    function _sourceShown(id) {
        return Settings.calendarSourceShown(id, _legacySourceIds.get(id) ?? "");
    }

    function eventsOn(y, m0, d) {
        return (_byDay[_key(y, m0, d)] ?? []).filter(ev => _sourceShown(ev.sourceId ?? ev.calendar));
    }

    function hasEvents(y, m0, d) {
        return (_byDay[_key(y, m0, d)] ?? []).some(ev => _sourceShown(ev.sourceId ?? ev.calendar));
    }

    function categoriesOn(y, m0, d) {
        const out = [];
        for (const ev of eventsOn(y, m0, d))
            if (!ev.isRange && !out.includes(ev.category))
                out.push(ev.category);
        return out;
    }

    function rangesOn(y, m0, d) {
        return eventsOn(y, m0, d).filter(ev => ev.isRange).map(ev => ({
            category: ev.category, rangeStart: ev.rangeStart, rangeEnd: ev.rangeEnd
        }));
    }

    function upcoming(limit) {
        const cap = Math.max(0, Math.floor(Number(limit) || 0));
        if (cap === 0)
            return [];
        const now = new Date();
        const nowMs = now.getTime();
        const todayStart = new Date(now.getFullYear(), now.getMonth(), now.getDate());
        const todayKey = _key(todayStart.getFullYear(), todayStart.getMonth(), todayStart.getDate());
        const keys = Object.keys(_byDay).filter(k => k >= todayKey).sort();
        const seen = {};
        const out = [];
        for (const k of keys) {
            const parts = k.split("-");
            const d = new Date(Number(parts[0]), Number(parts[1]) - 1, Number(parts[2]));
            const dayDiff = Math.round((d - todayStart) / 86400000);
            const dayLabel = dayDiff === 0 ? "TODAY" : (dayDiff === 1 ? "TMRW" : Qt.formatDate(d, "MMM d").toUpperCase());
            for (const ev of (_byDay[k] ?? [])) {
                if (!_sourceShown(ev.sourceId ?? ev.calendar))
                    continue;
                if (!ev.allDay && dayDiff === 0) {
                    const endMs = Date.parse(ev.end);
                    if (!isNaN(endMs) && endMs <= nowMs)
                        continue;
                }
                if (ev.isRange) {
                    const rk = `${ev.sourceId ?? ev.calendar ?? ""}|${ev.title ?? ""}|${ev.start ?? ""}`;
                    if (seen[rk])
                        continue;
                    seen[rk] = true;
                }
                out.push(Object.assign({}, ev, { dayKey: k, dayDiff: dayDiff, dayLabel: dayLabel }));
                if (out.length >= cap)
                    return out;
            }
        }
        return out;
    }

    function refresh() {
        if (fetcher.running)
            return;
        _fetchExit = null;
        _fetchError = null;
        fetcher.running = true;
    }

    function _finishFetch() {
        if (_fetchExit === null || _fetchError === null)
            return;
        const code = _fetchExit;
        const message = _fetchError.trim();
        _fetchExit = null;
        _fetchError = null;
        if (code === 0) {
            error = "";
            cacheView.reload();
        } else {
            error = message.replace(/^calendar:\s*/, "") || "Couldn't refresh the calendar.";
            ready = true;
        }
    }

    function _ingest(text) {
        let data;
        try {
            data = JSON.parse(text);
        } catch (e) {
            ready = true;
            if (!error)
                error = "The calendar data could not be read.";
            return;
        }
        const byDay = {};
        for (const ev of data.events ?? []) {
            // All-day events span [start, end) in dates; timed events are listed on their start day
            // and on every further day they cover.
            const s = ev.allDay ? new Date(ev.start + "T00:00:00") : new Date(ev.start);
            let e = ev.allDay ? new Date(ev.end + "T00:00:00") : new Date(ev.end);
            if (!(e > s))
                e = new Date(s.getTime() + 1);
            const first = new Date(s.getFullYear(), s.getMonth(), s.getDate());
            const lastMs = e.getTime() - 1; // end is exclusive
            const last = new Date(lastMs);
            const lastDay = new Date(last.getFullYear(), last.getMonth(), last.getDate());
            const days = Math.max(1, Math.round((lastDay - first) / 86400000) + 1);
            const base = Object.assign({}, ev, {
                category: ev.category ?? "personal",
                tag: ev.tag ?? String(ev.calendar ?? "").toUpperCase(),
                isRange: days > 1,
                rangeDays: days,
                untilLabel: days > 1 ? "UNTIL " + Qt.formatDate(lastDay, "MMM d").toUpperCase() : ""
            });
            const day = new Date(first);
            for (let i = 0; i < days && i < 62; i++) {
                const k = _key(day.getFullYear(), day.getMonth(), day.getDate());
                (byDay[k] = byDay[k] ?? []).push(Object.assign({}, base, {
                    rangeDay: i + 1,
                    rangeStart: i === 0,
                    rangeEnd: i === days - 1
                }));
                day.setDate(day.getDate() + 1);
            }
        }
        const rank = ev => ev.isRange ? 0 : ev.allDay ? 1 : 2;
        for (const k in byDay)
            byDay[k].sort((a, b) => rank(a) - rank(b) || String(a.start).localeCompare(String(b.start)));
        _byDay = byDay;
        updated = data.updated ?? "";
        sources = (data.sources ?? (data.calendars ?? []).map(name => ({ id: name, name: name })))
            .filter(source => typeof source?.id === "string" && typeof source?.name === "string")
            .map(source => ({ id: source.id, name: source.name,
                legacyId: typeof source.legacyId === "string" ? source.legacyId : "" }));
        Settings.migrateCalendarSources(sources);
        _errors = data.errors ?? [];
        ready = true;
    }

    Connections {
        target: Settings
        function onReadyChanged() { Settings.migrateCalendarSources(root.sources); }
    }

    FileView {
        id: cacheView
        path: root.cachePath
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root._ingest(text())
    }

    Process {
        id: fetcher
        command: ["python3", root.script]
        stderr: StdioCollector {
            onStreamFinished: {
                root._fetchError = text;
                root._finishFetch();
            }
        }
        onExited: code => {
            root._fetchExit = code;
            root._finishFetch();
        }
    }

    Timer {
        interval: root.refreshMs
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: root.refresh()
    }
}
