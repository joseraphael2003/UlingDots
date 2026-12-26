pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io

// Display brightness (internal panel backlight via brightnessctl/sysfs, external screen via
// debounced/serialized ddcutil) and manual Night Light (hyprctl hyprsunset temperature / identity).
Singleton {
    id: root

    property bool hasLaptop: false
    property string laptopName: ""
    property string laptopMeta: ""
    property int laptopBrightness: 100
    property bool laptopReady: false
    property bool _backlightsProbed: false
    property bool _laptopUnreadable: false

    readonly property string laptopNote: (hasLaptop && !laptopReady && _backlightsProbed
            && (_backlightDevice.length === 0 || _laptopUnreadable))
        ? "Brightness can't be changed for this screen" : ""

    property bool hasExternal: false
    property string externalName: ""
    property string externalMeta: ""
    property int externalBrightness: 40
    property bool externalReady: false
    property bool externalBusy: false
    property string externalConnector: ""
    property int externalDdcBus: -1
    property bool _externalUnreadable: false

    readonly property string externalNote: (hasExternal && !externalReady && _externalUnreadable)
        ? "Brightness can't be changed for this screen" : ""

    readonly property int activeCount: (hasLaptop ? 1 : 0) + (hasExternal ? 1 : 0)
    readonly property bool _primaryUsesExternal: hasExternal && externalReady
    readonly property bool _primaryUsesLaptop: hasLaptop && laptopReady
        && (!hasExternal || _externalUnreadable)
    readonly property bool primaryReady: _primaryUsesExternal || _primaryUsesLaptop
    readonly property int primaryBrightness: _primaryUsesExternal
        ? externalBrightness : (_primaryUsesLaptop ? laptopBrightness : 0)

    readonly property int minKelvin: Theme.component.controlCenter?.nightLightMinK ?? 2700
    readonly property int maxKelvin: Theme.component.controlCenter?.nightLightMaxK ?? 6500
    property bool nightLightEnabled: false
    property int nightLightTemp: Theme.component.controlCenter?.nightLightDefaultK ?? 4200
    property bool nightLightAvailable: false

    property int _laptopPending: -1
    property int _laptopInFlight: -1
    property int _laptopSent: -1
    property int _laptopEditEpoch: 0
    property int _ddcPending: -1
    property int _ddcInFlight: -1
    property int _ddcSent: -1
    property int _ddcEpoch: 0
    property int _ddcEditEpoch: 0
    property int _nlEditEpoch: 0
    property string _wantDetectConnector: ""
    property var _nlPendingArgs: null
    property var _backlights: []
    property string _backlightDevice: ""
    property string _internalPanel: ""
    property int _laptopDeviceGen: 0

    readonly property int _screenCount: Quickshell.screens.length
    on_ScreenCountChanged: root._refreshMonitors()

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (!event)
                return;
            const name = event.name;
            if (name === "monitoradded" || name === "monitorremoved"
                    || name === "monitoraddedv2" || name === "monitorremovedv2")
                root._refreshMonitors();
        }
    }

    Connections {
        target: Config
        function onResolvedPrimaryScreenChanged() {
            root._refreshMonitors();
        }
    }

    Component.onCompleted: {
        monitorsProc.running = true;
        backlightProc.running = true;
        root.refresh();
    }

    function refresh() {
        root._refreshMonitors();
        root.refreshLaptop();
        root.refreshExternal();
        root._refreshNightLight();
    }

    function refreshLaptop() {
        if (!hasLaptop || !_backlightDevice)
            return;
        if (!laptopGetProc.running && !laptopSetProc.running)
            root._startLaptopGet();
    }

    function setPrimaryBrightness(pct) {
        if (_primaryUsesExternal)
            setExternalBrightness(pct);
        else if (_primaryUsesLaptop)
            setLaptopBrightness(pct);
    }

    function setLaptopBrightness(pct) {
        if (!hasLaptop || !_backlightDevice)
            return;
        const clamped = Math.max(1, Math.min(100, Math.round(pct)));
        laptopBrightness = clamped;
        _laptopEditEpoch++;
        _laptopPending = clamped;
        laptopDebounce.restart();
    }

    // Idle dim for the external monitor: its real backlight over DDC (hypridle → `qs ipc call
    // idle dim` / `undim`). The laptop panel dims its own backlight with brightnessctl.
    readonly property int idleDimPercent: 10
    property int _idleSaved: -1

    function idleDim() {
        if (!hasExternal || _idleSaved >= 0)
            return;
        _idleSaved = externalBrightness;
        if (externalBrightness > idleDimPercent)
            setExternalBrightness(idleDimPercent);
    }

    function idleRestore() {
        if (_idleSaved < 0)
            return;
        const pct = _idleSaved;
        _idleSaved = -1;
        setExternalBrightness(pct);
    }

    function setExternalBrightness(pct) {
        if (!hasExternal)
            return;
        const clamped = Math.max(0, Math.min(100, Math.round(pct)));
        externalBrightness = clamped;
        _ddcEditEpoch++;
        _ddcPending = clamped;
        ddcDebounce.restart();
    }

    function refreshExternal() {
        if (!hasExternal)
            return;
        if (externalDdcBus < 0) {
            if (!ddcDetectProc.running)
                root._resolveDdcBus(externalConnector);
            return;
        }
        if (!ddcGetProc.running && !ddcSetProc.running && !ddcDebounce.running) {
            if (_ddcPending >= 0)
                root._flushDdc();
            else
                root._startDdcGet();
        }
    }

    function setNightLightEnabled(on) {
        const next = !!on;
        nightLightEnabled = next;
        _nlEditEpoch++;
        nlDebounce.stop();
        _nlPendingArgs = next
            ? ["temperature", String(nightLightTemp)]
            : ["identity"];
        _flushNightLight();
    }

    function toggleNightLight() {
        setNightLightEnabled(!nightLightEnabled);
    }

    function setNightLightTemp(kelvin) {
        const snapped = Math.round(kelvin / 100) * 100;
        const clamped = Math.max(minKelvin, Math.min(maxKelvin, snapped));
        nightLightTemp = clamped;
        nightLightEnabled = true;
        _nlEditEpoch++;
        nlDebounce.restart();
    }

    function _refreshMonitors() {
        if (!monitorsProc.running)
            monitorsProc.running = true;
    }

    function _deviceMatchesPanel(device, panel) {
        if (!device || !panel)
            return false;
        const wanted = panel.toLowerCase();
        for (const part of device.split("/")) {
            const seg = part.toLowerCase();
            if (seg === wanted || seg.endsWith("-" + wanted))
                return true;
        }
        return false;
    }

    function _selectBacklight() {
        const panel = root._internalPanel;
        let pick = "";
        if (root.hasLaptop && panel.length > 0 && root._backlights.length > 0) {
            const preferred = root._backlights.find(entry => root._deviceMatchesPanel(entry.device, panel));
            pick = (preferred || root._backlights[0]).name;
        }
        if (pick === root._backlightDevice) {
            if (pick.length > 0 && root.hasLaptop && !root.laptopReady && !laptopGetProc.running)
                root.refreshLaptop();
            return;
        }
        root._laptopDeviceGen++;
        root._backlightDevice = pick;
        root._laptopPending = -1;
        root._laptopInFlight = -1;
        root._laptopEditEpoch++;
        laptopDebounce.stop();
        root.laptopReady = false;
        root._laptopUnreadable = false;
        if (pick.length > 0) {
            maxBrightnessFile.path = `/sys/class/backlight/${pick}/max_brightness`;
            actualBrightnessFile._readEpoch = root._laptopEditEpoch;
            actualBrightnessFile.path = `/sys/class/backlight/${pick}/brightness`;
            maxBrightnessFile.reload();
            actualBrightnessFile.reload();
            if (root.hasLaptop)
                root.refreshLaptop();
        } else {
            maxBrightnessFile.path = "";
            actualBrightnessFile.path = "";
        }
    }

    function _parseBacklights(raw) {
        const list = [];
        for (const line of String(raw || "").split("\n")) {
            if (!line.startsWith("B="))
                continue;
            const rest = line.slice(2);
            const sep = rest.indexOf("|");
            if (sep <= 0)
                continue;
            list.push({ name: rest.slice(0, sep), device: rest.slice(sep + 1) });
        }
        list.sort((a, b) => a.name < b.name ? -1 : (a.name > b.name ? 1 : 0));
        root._backlights = list;
        root._backlightsProbed = true;
        root._selectBacklight();
    }

    function _laptopHasNewerEdit() {
        return _laptopPending >= 0 || _laptopInFlight >= 0
            || laptopSetProc.running || laptopDebounce.running;
    }

    function _startLaptopGet() {
        if (!root._backlightDevice)
            return;
        laptopGetProc.command = ["brightnessctl", "-d", root._backlightDevice, "-m"];
        laptopGetProc._readEpoch = _laptopEditEpoch;
        laptopGetProc._gen = root._laptopDeviceGen;
        laptopGetProc.running = true;
    }

    function _applyLaptopRead(pct, readEpoch) {
        if (readEpoch !== _laptopEditEpoch || _laptopHasNewerEdit())
            return;
        const clamped = Math.max(1, Math.min(100, Math.round(pct)));
        laptopBrightness = clamped;
        _laptopSent = clamped;
        _laptopUnreadable = false;
        laptopReady = true;
    }

    function _applyLaptopSysfs(readEpoch) {
        const raw = parseInt(actualBrightnessFile.text(), 10);
        const max = parseInt(maxBrightnessFile.text(), 10);
        if (isNaN(raw) || isNaN(max) || max <= 0)
            return;
        root._applyLaptopRead((raw / max) * 100, readEpoch);
    }

    function _flushLaptop() {
        if (!root._backlightDevice || laptopSetProc.running || laptopGetProc.running || _laptopPending < 0)
            return;
        const val = _laptopPending;
        _laptopPending = -1;
        _laptopInFlight = val;
        laptopSetProc._val = val;
        laptopSetProc._gen = root._laptopDeviceGen;
        laptopSetProc.command = ["brightnessctl", "-d", root._backlightDevice, "set", `${val}%`];
        laptopSetProc.running = true;
    }

    function _flushDdc() {
        if (ddcSetProc.running || ddcGetProc.running || _ddcPending < 0) {
            externalBusy = ddcSetProc.running || ddcGetProc.running;
            return;
        }
        if (!hasExternal || externalDdcBus < 0)
            return;
        const val = _ddcPending;
        _ddcPending = -1;
        _ddcInFlight = val;
        externalBusy = true;
        ddcSetProc._opEpoch = _ddcEpoch;
        ddcSetProc._val = val;
        ddcSetProc.command = ["ddcutil", "--bus", String(externalDdcBus), "setvcp", "10", String(val)];
        ddcSetProc.running = true;
    }

    function _startDdcGet() {
        if (!hasExternal || externalDdcBus < 0 || ddcGetProc.running
                || ddcSetProc.running || ddcDetectProc.running)
            return;
        ddcGetProc._opEpoch = _ddcEpoch;
        ddcGetProc._editEpoch = _ddcEditEpoch;
        ddcGetProc.command = ["ddcutil", "--bus", String(externalDdcBus), "getvcp", "10"];
        ddcGetProc.running = true;
    }

    function _resetDdcState() {
        _ddcEpoch++;
        _ddcPending = -1;
        _ddcInFlight = -1;
        _ddcSent = -1;
        externalReady = false;
        externalBusy = false;
        externalDdcBus = -1;
        _externalUnreadable = false;
        _wantDetectConnector = "";
        ddcDebounce.stop();
    }

    function _resolveDdcBus(connector) {
        if (!connector)
            return;
        _wantDetectConnector = connector;
        if (ddcDetectProc.running)
            return;
        ddcDetectProc._forConnector = connector;
        ddcDetectProc.running = true;
    }

    function _setDdcBus(bus) {
        if (bus < 0) {
            externalDdcBus = -1;
            externalReady = false;
            _externalUnreadable = true;
            return;
        }
        if (externalDdcBus !== bus) {
            if (externalDdcBus >= 0)
                root._resetDdcState();
            externalDdcBus = bus;
            console.log("Display: DDC", externalConnector, "-> bus", bus);
        }
        if (!ddcGetProc.running && !ddcSetProc.running) {
            if (_ddcPending >= 0)
                root._flushDdc();
            else
                root._startDdcGet();
        }
    }

    function _parseDdcDetect(raw, connector) {
        const lines = raw.split(/\r?\n/);
        let blockValid = false;
        let blockBus = -1;
        let blockConnector = "";
        let foundBus = -1;
        const finishBlock = () => {
            if (blockValid && blockBus >= 0 && blockConnector === connector)
                foundBus = blockBus;
            blockValid = false;
            blockBus = -1;
            blockConnector = "";
        };
        for (const line of lines) {
            const header = line.match(/^\s*(Display\s+\d+|Invalid display)/i);
            if (header) {
                finishBlock();
                blockValid = /^Display/i.test(header[1]);
                continue;
            }
            if (!blockValid)
                continue;
            const busM = line.match(/I2C bus:\s*\/dev\/i2c-(\d+)/i);
            if (busM) {
                blockBus = parseInt(busM[1], 10);
                continue;
            }
            const connM = line.match(/DRM connector:\s*(\S+)/i);
            if (connM) {
                const full = connM[1];
                const dash = full.indexOf("-");
                blockConnector = dash >= 0 ? full.slice(dash + 1) : full;
            }
        }
        finishBlock();
        return foundBus;
    }

    function _flushNightLight() {
        if (nlSetProc.running || !_nlPendingArgs)
            return;
        const args = _nlPendingArgs;
        _nlPendingArgs = null;
        nlSetProc.command = ["hyprctl", "hyprsunset"].concat(args);
        nlSetProc.running = true;
    }

    function _nlCanApplyRead() {
        return _nlPendingArgs === null && !nlSetProc.running && !nlDebounce.running;
    }

    function _refreshNightLight() {
        if (nlSetProc.running || nlDebounce.running || _nlPendingArgs !== null)
            return;
        if (!nlIdentityProc.running) {
            nlIdentityProc._readEpoch = _nlEditEpoch;
            nlIdentityProc.running = true;
        }
        if (!nlTempProc.running) {
            nlTempProc._readEpoch = _nlEditEpoch;
            nlTempProc.running = true;
        }
    }

    Timer {
        id: laptopDebounce
        interval: Theme.component.controlCenter?.backlightDebounceMs ?? 40
        repeat: false
        onTriggered: root._flushLaptop()
    }

    Timer {
        id: ddcDebounce
        interval: Theme.component.controlCenter?.ddcDebounceMs ?? 350
        repeat: false
        onTriggered: root._flushDdc()
    }

    Timer {
        id: nlDebounce
        interval: Theme.component.controlCenter?.nightLightDebounceMs ?? 80
        repeat: false
        onTriggered: {
            root._nlPendingArgs = root.nightLightEnabled
                ? ["temperature", String(root.nightLightTemp)]
                : ["identity"];
            root._flushNightLight();
        }
    }

    Process {
        id: monitorsProc
        command: ["hyprctl", "monitors", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const list = JSON.parse(text);
                    if (!Array.isArray(list))
                        return;
                    let internal = null;
                    for (const m of list) {
                        if (!m || !m.name || m.disabled === true)
                            continue;
                        if (!internal && /^(eDP|LVDS|DSI)/i.test(m.name))
                            internal = m;
                    }
                    const foundLaptop = internal !== null;
                    if (internal) {
                        const hz = Math.round(internal.refreshRate || 60);
                        root.laptopName = `Laptop · ${internal.name}`;
                        root.laptopMeta = `${internal.width}×${internal.height} · ${hz} HZ`;
                    } else {
                        root.laptopName = "";
                        root.laptopMeta = "";
                    }
                    root.hasLaptop = foundLaptop;
                    root._internalPanel = internal ? internal.name : "";
                    if (!foundLaptop)
                        root.laptopReady = false;
                    root._selectBacklight();

                    const primary = Config.resolvedPrimaryScreen;
                    let ext = null;
                    for (const m of list) {
                        if (!m || !m.name || m.disabled === true)
                            continue;
                        if (m.name === root._internalPanel)
                            continue;
                        if (!ext)
                            ext = m;
                        if (m.name === primary) {
                            ext = m;
                            break;
                        }
                    }
                    if (!ext) {
                        root.hasExternal = false;
                        root.externalName = "";
                        root.externalMeta = "";
                        const changed = root.externalConnector.length > 0 || root.externalDdcBus >= 0;
                        root.externalConnector = "";
                        if (changed)
                            root._resetDdcState();
                        return;
                    }
                    const hz = Math.round(ext.refreshRate || 60);
                    const make = (ext.make || "").trim().split(/\s+/)[0] || "External";
                    root.externalName = `${make} · ${ext.name}`;
                    root.externalMeta = `${ext.width}×${ext.height} · ${hz} HZ`;
                    const extName = ext.name;
                    const changed = !root.hasExternal || root.externalConnector !== extName;
                    root.hasExternal = true;
                    root.externalConnector = extName;
                    if (changed) {
                        root._resetDdcState();
                        root._resolveDdcBus(extName);
                    } else if (root.externalDdcBus < 0) {
                        root._resolveDdcBus(extName);
                    }
                } catch (e) {}
            }
        }
    }

    // Discover the backlight devices once; selection is re-evaluated from this list when
    // the internal panel changes.
    Process {
        id: backlightProc
        running: false
        command: [
            "sh", "-c",
            "for d in /sys/class/backlight/*; do [ -d \"$d\" ] || continue; n=${d##*/}; dev=$(readlink -f \"$d/device\" 2>/dev/null); printf 'B=%s|%s\\n' \"$n\" \"$dev\"; done"
        ]
        stdout: StdioCollector {
            onStreamFinished: root._parseBacklights(text)
        }
    }

    FileView {
        id: maxBrightnessFile
        path: ""
        printErrors: false
        onLoaded: root._applyLaptopSysfs(actualBrightnessFile._readEpoch)
        onLoadFailed: error => {}
    }

    FileView {
        id: actualBrightnessFile
        property int _readEpoch: 0
        path: ""
        watchChanges: true
        printErrors: false
        onFileChanged: {
            _readEpoch = root._laptopEditEpoch;
            reload();
        }
        onLoaded: root._applyLaptopSysfs(_readEpoch)
        onLoadFailed: error => {}
    }

    Process {
        id: laptopGetProc
        property int _readEpoch: 0
        property int _gen: -1
        command: ["brightnessctl", "-m"]
        stdout: StdioCollector {
            onStreamFinished: {
                const parts = text.trim().split(",");
                if (parts.length >= 4) {
                    const pct = parseInt(parts[3].replace("%", ""), 10);
                    if (!isNaN(pct))
                        root._applyLaptopRead(pct, laptopGetProc._readEpoch);
                }
            }
        }
        onExited: (code) => {
            if (_gen !== root._laptopDeviceGen) {
                root.laptopReady = false;
                if (!laptopDebounce.running)
                    root.refreshLaptop();
                return;
            }
            if (code !== 0) {
                root.laptopReady = false;
                root._laptopUnreadable = true;
            }
            if (!laptopDebounce.running)
                root._flushLaptop();
        }
    }

    Process {
        id: laptopSetProc
        property int _val: -1
        property int _gen: -1
        command: ["brightnessctl", "set", "100%"]
        onExited: (code) => {
            const val = _val;
            const gen = _gen;
            _val = -1;
            _gen = -1;
            root._laptopInFlight = -1;
            if (gen !== root._laptopDeviceGen) {
                if (!laptopDebounce.running)
                    root._flushLaptop();
                return;
            }
            if (code === 0) {
                root._laptopSent = val;
                if (root._laptopPending < 0)
                    root.laptopBrightness = val;
                root.laptopReady = true;
                if (!laptopDebounce.running)
                    root._flushLaptop();
            } else {
                root.laptopReady = false;
                if (!laptopDebounce.running)
                    root._flushLaptop();
                if (root._laptopPending < 0 && !laptopSetProc.running
                        && !laptopGetProc.running)
                    root._startLaptopGet();
            }
        }
    }

    Process {
        id: ddcDetectProc
        property string _forConnector: ""
        command: ["sh", "-c", "command -v ddcutil >/dev/null 2>&1 || exit 127; exec ddcutil detect --brief"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (ddcDetectProc._forConnector !== root.externalConnector)
                    return;
                const bus = root._parseDdcDetect(text, root.externalConnector);
                root._setDdcBus(bus);
            }
        }
        onExited: (code) => {
            if (ddcDetectProc._forConnector === root.externalConnector && root.hasExternal
                    && code !== 0 && root.externalDdcBus < 0 && !root._externalUnreadable)
                root._setDdcBus(-1);
            if (root.hasExternal && root._wantDetectConnector
                    && root._wantDetectConnector !== ddcDetectProc._forConnector)
                root._resolveDdcBus(root._wantDetectConnector);
        }
    }

    Process {
        id: ddcGetProc
        property int _opEpoch: -1
        property int _editEpoch: 0
        command: ["ddcutil", "--bus", "0", "getvcp", "10"]
        onStarted: root.externalBusy = true
        stdout: StdioCollector {
            onStreamFinished: {
                const m = text.match(/current value\s*=\s*(\d+)\s*,\s*max value\s*=\s*(\d+)/i);
                if (!m || ddcGetProc._opEpoch !== root._ddcEpoch
                        || ddcGetProc._editEpoch !== root._ddcEditEpoch)
                    return;
                const cur = parseInt(m[1], 10);
                const max = Math.max(1, parseInt(m[2], 10));
                const pct = Math.max(0, Math.min(100, Math.round((cur / max) * 100)));
                if (root._ddcPending < 0 && root._ddcInFlight < 0 && !ddcSetProc.running) {
                    root.externalBrightness = pct;
                    root._ddcSent = pct;
                    root.externalReady = true;
                    root._externalUnreadable = false;
                }
            }
        }
        onExited: (code) => {
            const stale = _opEpoch !== root._ddcEpoch;
            _opEpoch = -1;
            if (stale) {
                root.externalBusy = ddcSetProc.running || ddcGetProc.running;
                if (!ddcDebounce.running)
                    root._flushDdc();
                return;
            }
            root.externalBusy = false;
            if (code !== 0 || !root.externalReady) {
                root.externalReady = false;
                root._externalUnreadable = true;
            }
            if (!ddcDebounce.running)
                root._flushDdc();
        }
    }

    Process {
        id: ddcSetProc
        property int _opEpoch: -1
        property int _val: -1
        command: ["ddcutil", "--bus", "0", "setvcp", "10", "0"]
        onExited: (code) => {
            const epoch = _opEpoch;
            const val = _val;
            _opEpoch = -1;
            _val = -1;
            if (epoch !== root._ddcEpoch) {
                root.externalBusy = ddcSetProc.running || ddcGetProc.running;
                if (!ddcDebounce.running)
                    root._flushDdc();
                return;
            }
            root._ddcInFlight = -1;
            root.externalBusy = false;
            if (code === 0) {
                root._ddcSent = val;
                if (root._ddcPending < 0)
                    root.externalBrightness = val;
                root.externalReady = true;
                root._externalUnreadable = false;
                if (!ddcDebounce.running)
                    root._flushDdc();
            } else {
                root.externalReady = false;
                root._externalUnreadable = true;
                if (!ddcDebounce.running)
                    root._flushDdc();
                if (root._ddcPending < 0 && !ddcSetProc.running
                        && !ddcGetProc.running)
                    root._startDdcGet();
            }
        }
    }

    Process {
        id: nlIdentityProc
        property int _readEpoch: 0
        command: ["hyprctl", "hyprsunset", "identity", "get"]
        stdout: StdioCollector {
            onStreamFinished: {
                const v = text.trim().toLowerCase();
                root.nightLightAvailable = v === "true" || v === "false";
                if (!root._nlCanApplyRead() || nlIdentityProc._readEpoch !== root._nlEditEpoch)
                    return;
                if (v === "true")
                    root.nightLightEnabled = false;
                else if (v === "false")
                    root.nightLightEnabled = true;
            }
        }
        onExited: (code) => {
            if (code !== 0)
                root.nightLightAvailable = false;
        }
    }

    Process {
        id: nlTempProc
        property int _readEpoch: 0
        command: ["hyprctl", "hyprsunset", "temperature"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (!root._nlCanApplyRead() || nlTempProc._readEpoch !== root._nlEditEpoch)
                    return;
                const val = parseInt(text.trim(), 10);
                if (!isNaN(val) && val >= 1000 && val <= 20000)
                    root.nightLightTemp = Math.max(root.minKelvin, Math.min(root.maxKelvin, val));
            }
        }
        onExited: (code) => {
            if (code !== 0)
                root.nightLightAvailable = false;
        }
    }

    Process {
        id: nlSetProc
        command: ["hyprctl", "hyprsunset", "identity"]
        onExited: (code) => {
            if (code !== 0) {
                root.nightLightAvailable = false;
                if (!root._nlPendingArgs)
                    root._refreshNightLight();
            }
            root._flushNightLight();
        }
    }
}
