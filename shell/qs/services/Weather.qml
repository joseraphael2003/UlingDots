pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Live weather telemetry from Open-Meteo for Config.weatherCity / weatherLat / weatherLon.
// With no location set there is no request; search() queries Open-Meteo's geocoding API
// and locate() performs an opt-in one-shot IP lookup via ipwho.is. Caches the last response
// at ~/.local/state/uling-dots/weather.json for instant reload, polls at most every 15 minutes
// (and on open if stale), retains stale data on error, and keeps the last good forecast when
// a refresh fails.
Singleton {
    id: root

    property bool hasData: false
    property bool loading: false
    property bool stale: false
    property string fetchError: ""
    property var searchResults: []
    property string searchState: "idle" // "idle" | "searching" | "empty" | "error"
    property string searchError: ""
    property bool locateBusy: false
    property string locateError: ""
    property bool locationApproximate: false
    property double fetchedAtMs: 0
    property double _lastRequestMs: 0
    property bool _cacheRead: false
    property string _requestedLocation: ""
    property string _payloadLocation: ""
    property var _responseText: null
    property var _exitCode: null
    property int _searchReqId: 0
    property int _runningSearchId: 0
    property string _pendingSearchQuery: ""
    property int _pendingSearchId: 0
    property var _searchText: null
    property var _searchExit: null
    property string _locateFrom: "" // the place when it was asked
    property var _locateText: null
    property var _locateExit: null

    readonly property bool hasLocation: Config.hasLocation
    readonly property string city: Config.weatherCity
    readonly property string regionLabel: Config.weatherRegionLabel
    readonly property string _location: JSON.stringify([city, Config.weatherLat, Config.weatherLon])

    on_LocationChanged: if (_cacheRead) Qt.callLater(_applyLocationChange)
    readonly property int refreshIntervalMs: Math.max(15, Theme.component.weather?.refreshMinutes ?? 15) * 60 * 1000
    readonly property string statePath: Quickshell.env("HOME") + "/.local/state/uling-dots/weather.json"

    property int tempC: 0
    property int feelsLikeC: 0
    property int humidity: 0
    property int windKmh: 0
    property int rainProb: 0
    property int highC: 0
    property int lowC: 0
    property string condition: "Loading"
    property string iconName: "partly_cloudy_day"
    property string glyphKey: "partlyCloudy"
    property var hourly6: []
    property var sparkValues: []
    property var daily: []

    SystemClock {
        id: minuteClock
        precision: SystemClock.Minutes
    }

    function _formatRelativeTime(date, tickDate) {
        if (!date)
            return "NOW";
        const nowMs = Math.max(Date.now(), tickDate ? tickDate.getTime() : 0);
        const mins = Math.floor((nowMs - date.getTime()) / 60000);
        if (mins < 1)
            return "NOW";
        if (mins < 60)
            return `${mins}M`;
        const hrs = Math.floor(mins / 60);
        if (hrs < 24)
            return `${hrs}H`;
        return `${Math.floor(hrs / 24)}D`;
    }

    readonly property string updatedLabel: {
        if (!hasData)
            return loading ? "UPDATING..." : "NO DATA";
        if (stale)
            return `OFFLINE · ${_formatRelativeTime(new Date(fetchedAtMs), minuteClock.date)}`;
        return "UPD " + TimeFormat.time(new Date(fetchedAtMs));
    }

    readonly property var glyphPatterns: ({
        partlyCloudy: [
            ".............",
            "...@.........",
            ".@.@.@.......",
            "..@@@........",
            ".@@@@@.......",
            "..@@@.####...",
            "...@.######..",
            "....########.",
            "...#########.",
            "...#########.",
            "....#######..",
            ".............",
            "............."
        ],
        clearDay: [
            ".............",
            "......@......",
            "..@...@...@..",
            "...@@...@@...",
            "....@@@@@....",
            "..@@@@@@@@@..",
            ".@@@@@@@@@@@.",
            "..@@@@@@@@@..",
            "....@@@@@....",
            "...@@...@@...",
            "..@...@...@..",
            "......@......",
            "............."
        ],
        clearNight: [
            ".............",
            ".....####....",
            "...###.......",
            "..###........",
            ".###....@....",
            ".###...@@@...",
            ".###....@....",
            ".###.........",
            "..###........",
            "...###.......",
            ".....####....",
            ".............",
            "............."
        ],
        cloudy: [
            ".............",
            ".............",
            "....++++.....",
            "...++++++....",
            "..########...",
            ".##########..",
            ".###########.",
            ".###########.",
            "..#########+.",
            ".............",
            ".............",
            ".............",
            "............."
        ],
        rain: [
            ".............",
            "....####.....",
            "..########...",
            ".##########..",
            ".###########.",
            "..#########..",
            ".............",
            "..@...@...@..",
            ".@...@...@...",
            "..@...@...@..",
            ".@...@...@...",
            ".............",
            "............."
        ],
        storm: [
            ".............",
            "....####.....",
            "..########...",
            ".##########..",
            ".###########.",
            ".............",
            ".....@@......",
            "....@@.......",
            "....@@@......",
            ".....@@......",
            "....@........",
            ".............",
            "............."
        ]
    })

    readonly property var activeGlyphPattern: glyphPatterns[glyphKey] ?? glyphPatterns.partlyCloudy

    function wmoInfo(code, isDay) {
        const c = Number(code);
        const day = isDay !== 0;
        if (c === 0)
            return { label: "Clear", icon: day ? "wb_sunny" : "nights_stay", glyphKey: day ? "clearDay" : "clearNight" };
        if (c === 1 || c === 2)
            return { label: c === 1 ? "Mostly Clear" : "Partly Cloudy", icon: day ? "partly_cloudy_day" : "partly_cloudy_night", glyphKey: "partlyCloudy" };
        if (c === 3)
            return { label: "Overcast", icon: "cloud", glyphKey: "cloudy" };
        if (c === 45 || c === 48)
            return { label: "Fog", icon: "foggy", glyphKey: "cloudy" };
        if (c >= 51 && c <= 57)
            return { label: "Drizzle", icon: "rainy", glyphKey: "rain" };
        if ((c >= 61 && c <= 67) || (c >= 80 && c <= 82))
            return { label: c >= 80 ? "Showers" : "Rain", icon: "rainy", glyphKey: "rain" };
        if (c >= 71 && c <= 77)
            return { label: "Snow", icon: "weather_snowy", glyphKey: "rain" };
        if (c >= 95)
            return { label: "Thunderstorm", icon: "thunderstorm", glyphKey: "storm" };
        return { label: "Cloudy", icon: "cloud", glyphKey: "cloudy" };
    }

    function _dayName(isoDate, isToday) {
        if (isToday)
            return "TODAY";
        const parts = String(isoDate ?? "").split("-");
        if (parts.length !== 3)
            return "--";
        const d = new Date(Number(parts[0]), Number(parts[1]) - 1, Number(parts[2]));
        return Qt.formatDate(d, "ddd").toUpperCase();
    }

    function _isFiniteNumber(v) {
        if (typeof v === "number")
            return Number.isFinite(v);
        if (typeof v === "string" && v.trim() !== "")
            return Number.isFinite(Number(v));
        return false;
    }

    function _isValidPayload(payload) {
        if (!payload || typeof payload !== "object")
            return false;
        const cur = payload.current;
        if (!cur || typeof cur !== "object")
            return false;
        if (!_isFiniteNumber(cur.temperature_2m))
            return false;
        if (!_isFiniteNumber(cur.weather_code))
            return false;
        if (typeof cur.time !== "string" || !cur.time || !Number.isFinite(Date.parse(cur.time)))
            return false;
        return true;
    }

    function _isoLocalParts(nowMs, offsetSec) {
        const d = new Date(nowMs + offsetSec * 1000);
        const yyyy = d.getUTCFullYear();
        const mm = String(d.getUTCMonth() + 1).padStart(2, "0");
        const dd = String(d.getUTCDate()).padStart(2, "0");
        const hh = String(d.getUTCHours()).padStart(2, "0");
        const date = `${yyyy}-${mm}-${dd}`;
        return { date: date, hourKey: `${date}T${hh}:00` };
    }

    function _applyPayload(payload, fetchedMs, isStale) {
        if (!_isValidPayload(payload))
            return false;
        if (!_isFiniteNumber(fetchedMs) || Number(fetchedMs) <= 0)
            return false;
        const cur = payload.current;
        const h = payload.hourly ?? {};
        const d = payload.daily ?? {};
        const offsetSec = _isFiniteNumber(payload.utc_offset_seconds) ? Number(payload.utc_offset_seconds) : 0;
        const loc = _isoLocalParts(Date.now(), offsetSec);
        const todayStr = loc.date;
        const nowHourKey = loc.hourKey;

        const tempVal = Math.round(Number(cur.temperature_2m));
        const feelsVal = Math.round(_isFiniteNumber(cur.apparent_temperature)
            ? Number(cur.apparent_temperature) : Number(cur.temperature_2m));
        const humidVal = _isFiniteNumber(cur.relative_humidity_2m) ? Math.round(Number(cur.relative_humidity_2m)) : 0;
        const windVal = _isFiniteNumber(cur.wind_speed_10m) ? Math.round(Number(cur.wind_speed_10m)) : 0;
        const rainVal = _isFiniteNumber(cur.precipitation_probability) ? Math.round(Number(cur.precipitation_probability)) : 0;
        const info = wmoInfo(cur.weather_code, cur.is_day ?? 1);

        // Today high / low, selected by location date (cache may span midnight)
        const dMin = Array.isArray(d.temperature_2m_min) ? d.temperature_2m_min : [];
        const dMax = Array.isArray(d.temperature_2m_max) ? d.temperature_2m_max : [];
        const dCodes = Array.isArray(d.weather_code) ? d.weather_code : [];
        const dTimes = Array.isArray(d.time) ? d.time : [];
        let dStart = dTimes.length;
        for (let i = 0; i < dTimes.length; i++) {
            if (String(dTimes[i]) >= todayStr) {
                dStart = i;
                break;
            }
        }
        let highVal = tempVal;
        let lowVal = tempVal;
        if (dStart < dMax.length && _isFiniteNumber(dMax[dStart]))
            highVal = Math.round(Number(dMax[dStart]));
        if (dStart < dMin.length && _isFiniteNumber(dMin[dStart]))
            lowVal = Math.round(Number(dMin[dStart]));

        // Next 6 hours starting at the current location hour; expired entries dropped
        const hTimes = Array.isArray(h.time) ? h.time : [];
        const hTemps = Array.isArray(h.temperature_2m) ? h.temperature_2m : [];
        const hProbs = Array.isArray(h.precipitation_probability) ? h.precipitation_probability : [];
        let startIdx = 0;
        while (startIdx < hTimes.length && String(hTimes[startIdx]) < nowHourKey)
            startIdx++;
        const hrs = [];
        const rawTemps = [];
        for (let k = 0; k < 6 && (startIdx + k) < hTimes.length; k++) {
            const idx = startIdx + k;
            const tRaw = _isFiniteNumber(hTemps[idx]) ? Number(hTemps[idx]) : tempVal;
            const tVal = Math.round(tRaw);
            const pVal = _isFiniteNumber(hProbs[idx]) ? Math.round(Number(hProbs[idx])) : 0;
            const tPart = String(hTimes[idx]).split("T")[1] ?? "00:00";
            const hh = tPart.slice(0, 2);
            hrs.push({
                temp: tVal,
                hourLabel: `${hh}H`,
                rain: pVal,
                rainPct: pVal
            });
            rawTemps.push(tRaw);
        }

        // Interpolate next 6 hours across sparkline columns
        const cols = Theme.component.weather?.sparkCols ?? 83;
        const spark = [];
        if (rawTemps.length >= 2) {
            const minT = Math.min(...rawTemps) - 1;
            const maxT = Math.max(...rawTemps) + 1;
            const span = Math.max(2, maxT - minT);
            for (let c = 0; c < cols; c++) {
                const pos = (c / (cols - 1)) * (rawTemps.length - 1);
                const i0 = Math.floor(pos);
                const i1 = Math.min(rawTemps.length - 1, i0 + 1);
                const frac = pos - i0;
                const interp = rawTemps[i0] * (1 - frac) + rawTemps[i1] * frac;
                spark.push(Math.max(1, Math.min(6, Math.round(((interp - minT) / span) * 5) + 1)));
            }
        }

        // 7-day forecast normalized across the multi-day temperature span
        const days = [];
        const count = Math.max(0, Math.min(7, dTimes.length - dStart, dMin.length - dStart, dMax.length - dStart));
        if (count > 0) {
            const sliceMin = dMin.slice(dStart, dStart + count).map(v => Number(v));
            const sliceMax = dMax.slice(dStart, dStart + count).map(v => Number(v));
            const minAll = Math.min(...sliceMin);
            const maxAll = Math.max(...sliceMax);
            const rangeAll = Math.max(1, maxAll - minAll);
            for (let i = 0; i < count; i++) {
                const idx = dStart + i;
                const loNum = _isFiniteNumber(dMin[idx]) ? Number(dMin[idx]) : tempVal;
                const hiNum = _isFiniteNumber(dMax[idx]) ? Number(dMax[idx]) : tempVal;
                const lo = Math.round(loNum);
                const hi = Math.round(hiNum);
                const w = wmoInfo(dCodes[idx] ?? 0, 1);
                days.push({
                    day: _dayName(dTimes[idx], String(dTimes[idx]) === todayStr),
                    icon: w.icon,
                    low: lo,
                    high: hi,
                    startPct: ((loNum - minAll) / rangeAll) * 100,
                    endPct: ((hiNum - minAll) / rangeAll) * 100
                });
            }
        }

        tempC = tempVal;
        feelsLikeC = feelsVal;
        humidity = humidVal;
        windKmh = windVal;
        rainProb = rainVal;
        condition = info.label;
        iconName = info.icon;
        glyphKey = info.glyphKey;
        highC = highVal;
        lowC = lowVal;
        hourly6 = hrs;
        sparkValues = spark;
        daily = days;
        fetchedAtMs = Number(fetchedMs);
        stale = isStale;
        hasData = true;
        return true;
    }

    function refreshIfStale() {
        if (!hasLocation)
            return;
        if (!hasData || (Date.now() - fetchedAtMs) >= refreshIntervalMs)
            fetch();
    }

    function _cleanText(value, maxLen) {
        if (typeof value !== "string")
            return "";
        return value.replace(/[\u0000-\u001F\u007F]/g, " ").replace(/\s+/g, " ").trim().slice(0, maxLen);
    }

    function _validCoord(value, limit) {
        if (!_isFiniteNumber(value))
            return false;
        const n = Number(value);
        return n >= -limit && n <= limit;
    }

    function _formatRegionLabel(region, countryCode, lat, lon) {
        const joined = [region, countryCode]
            .filter(part => typeof part === "string" && part.length > 0)
            .join(" · ").toUpperCase();
        return joined || `${lat.toFixed(2)}, ${lon.toFixed(2)}`;
    }

    // Debounced city search (300 ms, >= 2 characters, up to 6 results).
    function search(text) {
        const query = _cleanText(String(text ?? ""), 120);
        searchDebounce.stop();
        _searchReqId += 1;
        const reqId = _searchReqId;
        _pendingSearchQuery = "";
        _pendingSearchId = 0;

        if (!Settings.ready) {
            searchResults = [];
            searchState = "idle";
            searchError = "";
            return reqId;
        }
        if (query.length < 2) {
            _abortSearchProc();
            searchResults = [];
            searchState = "idle";
            searchError = "";
            return reqId;
        }

        _pendingSearchQuery = query;
        _pendingSearchId = reqId;
        searchState = "searching";
        searchError = "";
        searchDebounce.start();
        return reqId;
    }

    function cancelSearch() {
        searchDebounce.stop();
        _searchReqId += 1;
        _pendingSearchQuery = "";
        _pendingSearchId = 0;
        _abortSearchProc();
        searchResults = [];
        searchState = "idle";
        searchError = "";
    }

    function _abortSearchProc() {
        _searchText = null;
        _searchExit = null;
        if (searchProc.running)
            searchProc.running = false;
    }

    function _launchPendingSearch() {
        if (!_pendingSearchQuery || _pendingSearchId !== _searchReqId)
            return;
        if (searchProc.running) {
            searchProc.running = false;
            return;
        }
        const query = _pendingSearchQuery;
        const reqId = _pendingSearchId;
        _pendingSearchQuery = "";
        _pendingSearchId = 0;
        _runningSearchId = reqId;
        _searchText = null;
        _searchExit = null;
        searchState = "searching";
        searchError = "";
        searchProc.command = ["curl", "-fsS", "--max-time", "12",
            "https://geocoding-api.open-meteo.com/v1/search?name=" + encodeURIComponent(query)
                + "&count=6&language=en&format=json"];
        searchProc.running = true;
    }

    function _collectSearchOutput() {
        if (_searchExit === null || _searchText === null)
            return;
        const reqId = _runningSearchId;
        const exitCode = _searchExit;
        const text = _searchText;
        _searchExit = null;
        _searchText = null;
        handleSearchReply(reqId, exitCode, text);
    }

    // Parse a geocoding reply for reqId; stale ids are ignored.
    function handleSearchReply(reqId, exitCode, text) {
        if (reqId !== _searchReqId)
            return false;
        if (exitCode !== 0) {
            searchResults = [];
            searchState = "error";
            searchError = "Couldn't search cities. Check your connection.";
            return false;
        }
        let data = null;
        try {
            data = JSON.parse(String(text ?? ""));
        } catch (e) {
            searchResults = [];
            searchState = "error";
            searchError = "Received an invalid reply. Try again.";
            return false;
        }
        if (!data || typeof data !== "object" || (data.results !== undefined && !Array.isArray(data.results))) {
            searchResults = [];
            searchState = "error";
            searchError = "Received an invalid reply. Try again.";
            return false;
        }

        const raw = Array.isArray(data.results) ? data.results : [];
        const items = [];
        const counts = ({});
        for (let i = 0; i < raw.length && items.length < 6; ++i) {
            const entry = raw[i];
            if (!entry || typeof entry !== "object")
                continue;
            const name = _cleanText(entry.name, 80);
            if (!name || !_validCoord(entry.latitude, 90) || !_validCoord(entry.longitude, 180))
                continue;
            const lat = Number(entry.latitude);
            const lon = Number(entry.longitude);
            const admin1 = _cleanText(entry.admin1, 80);
            const country = _cleanText(entry.country, 80);
            const countryCode = _cleanText(entry.country_code, 8).toUpperCase();
            const subtitleParts = [];
            if (admin1)
                subtitleParts.push(admin1);
            if (country)
                subtitleParts.push(country);
            else if (countryCode)
                subtitleParts.push(countryCode);
            const subtitle = subtitleParts.join(", ");
            const coords = `${lat.toFixed(2)}, ${lon.toFixed(2)}`;
            const regionLabel = _formatRegionLabel(admin1, countryCode, lat, lon);
            const key = name.toLowerCase() + "\0" + subtitle.toLowerCase();
            counts[key] = (counts[key] ?? 0) + 1;
            items.push({
                name: name,
                admin1: admin1,
                country: country,
                countryCode: countryCode,
                lat: lat,
                lon: lon,
                subtitle: subtitle,
                coords: coords,
                regionLabel: regionLabel,
                showCoords: false,
                _key: key
            });
        }
        for (let i = 0; i < items.length; ++i) {
            items[i].showCoords = (counts[items[i]._key] ?? 0) > 1;
            delete items[i]._key;
        }

        searchResults = items;
        if (items.length === 0) {
            searchState = "empty";
            searchError = "No matching cities found.";
            return true;
        }
        searchState = "idle";
        searchError = "";
        return true;
    }

    function choose(result) {
        if (!Settings.ready || !result || typeof result !== "object")
            return false;
        const name = _cleanText(result.name, 80);
        if (!name || !_validCoord(result.lat, 90) || !_validCoord(result.lon, 180)) {
            searchState = "error";
            searchError = "That city could not be saved.";
            return false;
        }
        const lat = Number(result.lat);
        const lon = Number(result.lon);
        const region = _cleanText(result.regionLabel, 120)
            || _formatRegionLabel(_cleanText(result.admin1, 80), _cleanText(result.countryCode, 8).toUpperCase(), lat, lon);
        cancelSearch();
        const previous = _location;
        if (!Settings.setWeather(name, lat, lon, region)) {
            searchState = "error";
            searchError = "That city could not be saved.";
            return false;
        }
        locateError = "";
        locationApproximate = false;
        if (previous === _location)
            refreshNow();
        return true;
    }

    // Opt-in one-shot IP lookup via ipwho.is; never called automatically.
    function locate() {
        locateError = "";
        if (!Settings.ready || locateBusy)
            return false;
        locateBusy = true;
        _locateFrom = _location;
        _locateText = null;
        _locateExit = null;
        locateProc.command = ["curl", "-fsS", "--max-time", "12", "https://ipwho.is/"];
        locateProc.running = true;
        return true;
    }

    function _collectLocateOutput() {
        if (_locateExit === null || _locateText === null)
            return;
        const exitCode = _locateExit;
        const text = _locateText;
        _locateExit = null;
        _locateText = null;
        handleLocateReply(exitCode, text);
    }

    // Parse an ipwho.is reply reading only city, region, country_code, latitude and longitude.
    function handleLocateReply(exitCode, text) {
        locateBusy = false;
        if (_locateFrom !== _location)
            return false; // another place was chosen meanwhile
        if (exitCode !== 0) {
            locateError = "Couldn't get approximate location. Check your connection.";
            return false;
        }
        let data = null;
        try {
            data = JSON.parse(String(text ?? ""));
        } catch (e) {
            locateError = "Couldn't use approximate location. Search for a city instead.";
            return false;
        }
        if (!data || typeof data !== "object" || data.success === false) {
            locateError = "Couldn't use approximate location. Search for a city instead.";
            return false;
        }
        const city = _cleanText(data.city, 80);
        if (!city || !_validCoord(data.latitude, 90) || !_validCoord(data.longitude, 180)) {
            locateError = "Couldn't use approximate location. Search for a city instead.";
            return false;
        }
        const lat = Number(data.latitude);
        const lon = Number(data.longitude);
        const region = _cleanText(data.region, 80);
        const countryCode = _cleanText(data.country_code, 8).toUpperCase();
        const regionLabel = _formatRegionLabel(region, countryCode, lat, lon);
        const previous = _location;
        if (!Settings.setWeather(city, lat, lon, regionLabel)) {
            locateError = "That location could not be saved.";
            return false;
        }
        cancelSearch();
        locateError = "";
        locationApproximate = true;
        if (previous === _location)
            refreshNow();
        return true;
    }

    function _scheduleTimer() {
        if (!hasLocation) {
            refreshTimer.stop();
            return;
        }
        const now = Date.now();
        const base = root._lastRequestMs > 0 ? root._lastRequestMs : now;
        const remaining = Math.max(1000, Math.round(base + root.refreshIntervalMs - now));
        refreshTimer.stop();
        refreshTimer.interval = remaining;
        refreshTimer.start();
    }

    function _applyLocationChange() {
        fetchError = "";
        _discardOtherLocation();
        if (!hasLocation) {
            refreshTimer.stop();
            return;
        }
        if (_requestedLocation !== _location)
            refreshNow();
    }

    function _discardOtherLocation() {
        if (!_payloadLocation || _payloadLocation === _location)
            return;
        _payloadLocation = "";
        hasData = false;
        stale = false;
        fetchedAtMs = 0;
        condition = hasLocation ? "Loading" : "No data";
        iconName = "partly_cloudy_day";
        glyphKey = "partlyCloudy";
        hourly6 = [];
        sparkValues = [];
        daily = [];
    }

    function refreshNow() {
        _fetch(true);
    }

    function fetch() {
        _fetch(false);
    }

    function _fetch(force) {
        if (!_cacheRead || loading)
            return;
        if (!hasLocation) {
            _discardOtherLocation();
            refreshTimer.stop();
            loading = false;
            if (!hasData)
                condition = "No data";
            return;
        }
        _discardOtherLocation();
        if (_requestedLocation !== _location)
            _lastRequestMs = 0;
        const now = Date.now();
        if (!force && root._lastRequestMs > 0 && (now - root._lastRequestMs) < root.refreshIntervalMs) {
            root._scheduleTimer();
            return;
        }
        root._lastRequestMs = now;
        root._scheduleTimer();
        _requestedLocation = _location;
        _responseText = null;
        _exitCode = null;
        loading = true;
        const url = `https://api.open-meteo.com/v1/forecast?latitude=${Config.weatherLat}&longitude=${Config.weatherLon}`
            + "&current=temperature_2m,relative_humidity_2m,apparent_temperature,precipitation_probability,weather_code,wind_speed_10m,is_day"
            + "&hourly=temperature_2m,precipitation_probability,weather_code"
            + "&daily=weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max"
            + "&timezone=auto&forecast_days=7";
        fetchProc.command = ["curl", "-fsS", "--max-time", "12", url];
        fetchProc.running = true;
    }

    function _saveCache(payload, ms) {
        const dir = statePath.slice(0, statePath.lastIndexOf("/"));
        const serialized = JSON.stringify({ location: _requestedLocation, fetchedAtMs: ms, payload: payload });
        saveProc.command = ["sh", "-c", 'mkdir -p "$1" && printf "%s" "$2" > "$3"', "_", dir, serialized, statePath];
        saveProc.running = true;
    }

    Timer {
        id: refreshTimer
        repeat: false
        onTriggered: root.fetch()
    }

    FileView {
        id: cacheView
        path: Settings.ready ? root.statePath : ""
        printErrors: false
        onLoaded: {
            root._cacheRead = true;
            try {
                const parsed = JSON.parse(text());
                const ms = Number(parsed?.fetchedAtMs || 0);
                const location = typeof parsed?.location === "string" ? parsed.location : "";
                if (root.hasLocation && location === root._location && root._applyPayload(parsed?.payload, ms, false)) {
                    root._payloadLocation = location;
                    root._requestedLocation = location;
                    root._lastRequestMs = ms;
                }
            } catch (e) {}
            root.fetch();
        }
        onLoadFailed: {
            root._cacheRead = true;
            root.fetch();
        }
    }

    function _finishFetch() {
        if (_exitCode === null || _responseText === null)
            return;
        loading = false;
        if (_requestedLocation !== _location) {
            Qt.callLater(_applyLocationChange);
            return;
        }
        let applied = false;
        if (_exitCode === 0) {
            try {
                const data = JSON.parse(_responseText);
                const now = Date.now();
                applied = _applyPayload(data, now, false);
                if (applied) {
                    _payloadLocation = _requestedLocation;
                    _saveCache(data, now);
                }
            } catch (e) {}
        }
        if (applied) {
            fetchError = "";
        } else {
            fetchError = "Couldn't fetch the forecast. Check your connection or location.";
            if (hasData)
                stale = true;
            else
                condition = "No data";
        }
    }

    Timer {
        id: searchDebounce
        interval: 300
        repeat: false
        onTriggered: root._launchPendingSearch()
    }

    Process {
        id: searchProc
        stdout: StdioCollector {
            onStreamFinished: {
                if (root._runningSearchId !== root._searchReqId)
                    return;
                root._searchText = text;
                root._collectSearchOutput();
            }
        }
        onExited: code => {
            if (root._runningSearchId === root._searchReqId) {
                root._searchExit = code;
                root._collectSearchOutput();
            }
            if (root._pendingSearchQuery && root._pendingSearchId === root._searchReqId && !searchDebounce.running)
                Qt.callLater(root._launchPendingSearch);
        }
    }

    Process {
        id: locateProc
        stdout: StdioCollector {
            onStreamFinished: {
                root._locateText = text;
                root._collectLocateOutput();
            }
        }
        onExited: code => {
            root._locateExit = code;
            root._collectLocateOutput();
        }
    }

    Process {
        id: fetchProc
        stdout: StdioCollector {
            onStreamFinished: {
                root._responseText = text;
                root._finishFetch();
            }
        }
        onExited: code => {
            root._exitCode = code;
            root._finishFetch();
        }
    }

    Process {
        id: saveProc
    }
}
