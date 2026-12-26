pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.services
import qs.modules

// World clock rows for the configured zones (Settings.worldZones).
//
// Quickshell's V4 runtime has no Intl object and toLocaleString ignores the timeZone
// option (verified), so each zone's current UTC offset is resolved by one Python
// zoneinfo process when the zone list or the UTC half-hour bucket changes and cached
// here. Times are then computed in JS from the cached offsets on ShellRegistry's
// minute tick.
//
// API:
//   rows          [{ label, tz, time: formatted zone time, offsetHours, dayShift: -2..2, utcOffsetLabel }]
//   utcOffsetLabel  local zone's label, e.g. "UTC+8"
//   localTime     formatted local time
//   cities        curated picker entries [{ label, tz }]
//   validateZone(tz, callback)  calls callback(true|false) once Python zoneinfo resolves tz
Singleton {
    id: root

    readonly property date _now: ShellRegistry.now
    readonly property string zoneKey: Settings.worldZones.map(zone => zone.tz).join("|")
    // Absolute UTC half-hour bucket so DST changes elsewhere and repeated local hours refresh.
    readonly property string hourKey: Math.floor(_now.getTime() / 1800000).toString()
    property var _offsets: ({})
    property bool _resolving: false
    property bool _queued: false
    property var _validationQueue: []
    property var _validationCallback: null
    property bool _validating: false

    readonly property var cities: [
        { label: "UTC", tz: "UTC" },
        { label: "Honolulu", tz: "Pacific/Honolulu" },
        { label: "Anchorage", tz: "America/Anchorage" },
        { label: "Vancouver", tz: "America/Vancouver" },
        { label: "Los Angeles", tz: "America/Los_Angeles" },
        { label: "Denver", tz: "America/Denver" },
        { label: "Phoenix", tz: "America/Phoenix" },
        { label: "Chicago", tz: "America/Chicago" },
        { label: "Mexico City", tz: "America/Mexico_City" },
        { label: "New York", tz: "America/New_York" },
        { label: "Toronto", tz: "America/Toronto" },
        { label: "Bogotá", tz: "America/Bogota" },
        { label: "Lima", tz: "America/Lima" },
        { label: "Santiago", tz: "America/Santiago" },
        { label: "Buenos Aires", tz: "America/Argentina/Buenos_Aires" },
        { label: "São Paulo", tz: "America/Sao_Paulo" },
        { label: "London", tz: "Europe/London" },
        { label: "Dublin", tz: "Europe/Dublin" },
        { label: "Lisbon", tz: "Europe/Lisbon" },
        { label: "Paris", tz: "Europe/Paris" },
        { label: "Madrid", tz: "Europe/Madrid" },
        { label: "Amsterdam", tz: "Europe/Amsterdam" },
        { label: "Berlin", tz: "Europe/Berlin" },
        { label: "Rome", tz: "Europe/Rome" },
        { label: "Stockholm", tz: "Europe/Stockholm" },
        { label: "Helsinki", tz: "Europe/Helsinki" },
        { label: "Athens", tz: "Europe/Athens" },
        { label: "Istanbul", tz: "Europe/Istanbul" },
        { label: "Kyiv", tz: "Europe/Kyiv" },
        { label: "Moscow", tz: "Europe/Moscow" },
        { label: "Casablanca", tz: "Africa/Casablanca" },
        { label: "Lagos", tz: "Africa/Lagos" },
        { label: "Cairo", tz: "Africa/Cairo" },
        { label: "Johannesburg", tz: "Africa/Johannesburg" },
        { label: "Nairobi", tz: "Africa/Nairobi" },
        { label: "Addis Ababa", tz: "Africa/Addis_Ababa" },
        { label: "Baghdad", tz: "Asia/Baghdad" },
        { label: "Jerusalem", tz: "Asia/Jerusalem" },
        { label: "Riyadh", tz: "Asia/Riyadh" },
        { label: "Doha", tz: "Asia/Qatar" },
        { label: "Dubai", tz: "Asia/Dubai" },
        { label: "Tehran", tz: "Asia/Tehran" },
        { label: "Karachi", tz: "Asia/Karachi" },
        { label: "Mumbai", tz: "Asia/Kolkata" },
        { label: "Kathmandu", tz: "Asia/Kathmandu" },
        { label: "Dhaka", tz: "Asia/Dhaka" },
        { label: "Bangkok", tz: "Asia/Bangkok" },
        { label: "Jakarta", tz: "Asia/Jakarta" },
        { label: "Singapore", tz: "Asia/Singapore" },
        { label: "Kuala Lumpur", tz: "Asia/Kuala_Lumpur" },
        { label: "Manila", tz: "Asia/Manila" },
        { label: "Hong Kong", tz: "Asia/Hong_Kong" },
        { label: "Taipei", tz: "Asia/Taipei" },
        { label: "Shanghai", tz: "Asia/Shanghai" },
        { label: "Seoul", tz: "Asia/Seoul" },
        { label: "Tokyo", tz: "Asia/Tokyo" },
        { label: "Almaty", tz: "Asia/Almaty" },
        { label: "Yangon", tz: "Asia/Yangon" },
        { label: "Ho Chi Minh City", tz: "Asia/Ho_Chi_Minh" },
        { label: "Perth", tz: "Australia/Perth" },
        { label: "Adelaide", tz: "Australia/Adelaide" },
        { label: "Brisbane", tz: "Australia/Brisbane" },
        { label: "Sydney", tz: "Australia/Sydney" },
        { label: "Melbourne", tz: "Australia/Melbourne" },
        { label: "Auckland", tz: "Pacific/Auckland" }
    ]

    readonly property var rows: {
        const offsets = root._offsets;
        const zones = Settings.worldZones;
        const nowMs = root._now.getTime();
        const localOffsetSeconds = -new Date(nowMs).getTimezoneOffset() * 60;
        const localDay = _localDayNumber(nowMs);
        const result = [];
        for (const zone of zones) {
            const offsetSeconds = offsets[zone.tz];
            if (typeof offsetSeconds !== "number") {
                result.push({ label: zone.label, tz: zone.tz, time: "--:--", offsetHours: null, dayShift: 0, utcOffsetLabel: "", _offsetSeconds: null });
                continue;
            }
            const shiftedMs = nowMs + offsetSeconds * 1000;
            const zoneDay = _localDayNumber(shiftedMs, true);
            const dayShift = zoneDay - localDay;
            result.push({
                label: zone.label,
                tz: zone.tz,
                time: TimeFormat.time(new Date(shiftedMs), false, true),
                offsetHours: Math.round((offsetSeconds - localOffsetSeconds) / 36) / 100,
                dayShift: dayShift,
                utcOffsetLabel: _offsetLabel(offsetSeconds),
                _offsetSeconds: offsetSeconds
            });
        }
        result.sort((a, b) => {
            const aKnown = typeof a._offsetSeconds === "number";
            const bKnown = typeof b._offsetSeconds === "number";
            if (aKnown !== bKnown)
                return aKnown ? -1 : 1;
            if (aKnown && a._offsetSeconds !== b._offsetSeconds)
                return a._offsetSeconds - b._offsetSeconds;
            const aLabel = a.label.toLowerCase();
            const bLabel = b.label.toLowerCase();
            if (aLabel < bLabel)
                return -1;
            if (aLabel > bLabel)
                return 1;
            if (a.tz < b.tz)
                return -1;
            if (a.tz > b.tz)
                return 1;
            return 0;
        });
        return result;
    }

    readonly property string localTime: TimeFormat.time(new Date(_now.getTime()))
    readonly property string utcOffsetLabel: _offsetLabel(-new Date(_now.getTime()).getTimezoneOffset() * 60)

    function _localDayNumber(ms, utc) {
        const d = new Date(ms);
        const y = utc ? d.getUTCFullYear() : d.getFullYear();
        const m = utc ? d.getUTCMonth() : d.getMonth();
        const day = utc ? d.getUTCDate() : d.getDate();
        return Date.UTC(y, m, day) / 86400000;
    }

    function _pad2(value) {
        return (value < 10 ? "0" : "") + value;
    }

    function _offsetLabel(seconds) {
        const sign = seconds < 0 ? "-" : "+";
        const abs = Math.abs(seconds);
        const hours = Math.floor(abs / 3600);
        const minutes = Math.floor((abs % 3600) / 60);
        return "UTC" + sign + hours + (minutes ? ":" + _pad2(minutes) : "");
    }

    readonly property string _zoneScript: [
        "import sys, json",
        "from datetime import datetime",
        "from zoneinfo import ZoneInfo",
        "out = {}",
        "for tz in json.loads(sys.argv[1]):",
        "    try:",
        "        out[tz] = int(datetime.now(ZoneInfo(tz)).utcoffset().total_seconds())",
        "    except Exception:",
        "        out[tz] = None",
        "print(json.dumps(out))"
    ].join("\n")

    function _resolve() {
        const zones = Settings.worldZones;
        if (!zones.length)
            return;
        if (_resolving) {
            _queued = true;
            return;
        }
        resolver.command = ["python3", "-c", _zoneScript, JSON.stringify(zones.map(zone => zone.tz))];
        _resolving = true;
        resolver.running = true;
    }

    function _acceptOffsets(text) {
        if (!text)
            return;
        try {
            const parsed = JSON.parse(text);
            if (!parsed || typeof parsed !== "object" || Array.isArray(parsed))
                return;
            const next = Object.assign({}, root._offsets);
            let changed = false;
            for (const tz of Object.keys(parsed)) {
                if (Number.isFinite(parsed[tz])) {
                    if (next[tz] !== parsed[tz]) {
                        next[tz] = parsed[tz];
                        changed = true;
                    }
                } else if (Object.prototype.hasOwnProperty.call(next, tz)) {
                    delete next[tz];
                    changed = true;
                }
            }
            if (changed)
                root._offsets = next;
        } catch (e) {}
    }

    readonly property string _validateScript: [
        "import sys, json",
        "from zoneinfo import ZoneInfo",
        "try:",
        "    ZoneInfo(json.loads(sys.argv[1]))",
        "except Exception:",
        "    sys.exit(1)"
    ].join("\n")

    function validateZone(tz, callback) {
        _validationQueue.push({ tz: tz, callback: callback });
        _startValidation();
    }

    function _startValidation() {
        if (_validating || !_validationQueue.length)
            return;
        const request = _validationQueue.shift();
        _validating = true;
        _validationCallback = request.callback;
        validator.command = ["python3", "-c", _validateScript, JSON.stringify(request.tz)];
        validator.running = true;
    }

    onZoneKeyChanged: _resolve()
    onHourKeyChanged: _resolve()
    Component.onCompleted: _resolve()

    Process {
        id: resolver
        stdout: StdioCollector {
            onStreamFinished: root._acceptOffsets(text)
        }
        onExited: code => {
            root._resolving = false;
            if (root._queued) {
                root._queued = false;
                root._resolve();
            }
        }
    }

    Process {
        id: validator
        onExited: code => {
            const callback = root._validationCallback;
            root._validating = false;
            root._validationCallback = null;
            root._startValidation();
            if (typeof callback === "function")
                callback(code === 0);
        }
    }
}
