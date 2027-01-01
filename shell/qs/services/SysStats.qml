pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules

// Shared telemetry service for both the top-island stats pill and the desktop SysMonitor widget.
// - Reads /proc and /sys in-process via FileView (zero subprocesses per tick).
// - Samples the dGPU (bounded one-shot nvidia-smi queries) ONLY while a visible consumer
//   actually displays GPU numbers AND a fresh read of the runtime PM status says "active"
//   (never wakes a suspended GPU).
// - Stops all polling completely when neither consumer is visible (e.g. fullscreen).
Singleton {
    id: root

    readonly property bool pillVisible: ShellRegistry.islandInstances.some(bar => ["cpu", "gpu", "ram", "network"].some(bar.shows))
    property bool popupVisible: false
    property bool widgetVisible: false // set by DesktopWidgets
    readonly property bool detailVisible: popupVisible || widgetVisible
    readonly property bool active: pillVisible || detailVisible
    readonly property bool pillNetVisible: ShellRegistry.islandInstances.some(bar => bar.shows("network"))
    readonly property bool gpuWanted: detailVisible || ShellRegistry.islandInstances.some(bar => bar.shows("gpu"))
    readonly property bool netWanted: detailVisible || pillNetVisible
    readonly property int cadenceMs: detailVisible ? 1000 : 2000

    property string procSortMode: "ram" // "ram" | "cpu"

    // Hardware labels discovered once
    property string cpuModel: ""
    property string gpuName: ""
    readonly property string hardwareLabel: cpuModel
        + (gpuName.length > 0 ? (cpuModel.length > 0 ? ` · ${gpuName}` : gpuName) : "")

    // CPU metrics
    property int cpuPct: 0
    property int cpuTempC: 0
    property bool cpuTempReady: false
    property string cpuFreqGhz: "-- GHZ"
    property int threadCount: 12
    property var threadUsages: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    property int peakThreadPct: 0


    // GPU metrics: the NVIDIA dGPU when present (preferred on hybrid machines), otherwise an
    // amdgpu card read through sysfs. While NVIDIA sleeps (runtime PM) nothing queries it, so it
    // can't be woken by monitoring: the UI shows a sleep state instead of numbers.
    property bool dgpuRuntimeTracked: false
    readonly property bool hasDgpuDevice: dgpuRuntimeTracked
    property bool dgpuRuntimeActive: false
    property bool dgpuHasSample: false
    property int dgpuPct: 0
    property int dgpuTempC: 0
    property bool dgpuTempReady: false
    property real dgpuVramUsedGb: 0
    property real dgpuVramTotalGb: 0
    property int dgpuVramPct: 0
    property bool dgpuVramReady: false

    property string _gpuKind: ""
    property string _nvidiaAddr: ""
    property bool _amdgpuHasSample: false
    property int _amdgpuPct: 0
    property int _amdgpuTempC: 0
    property bool _amdgpuTempReady: false
    property real _amdgpuVramUsedBytes: -1
    property real _amdgpuVramTotalBytes: -1
    property real _amdgpuVramUsedGb: 0
    property real _amdgpuVramTotalGb: 0
    property int _amdgpuVramPct: 0
    property bool _amdgpuVramReady: false

    // False on machines without a readable CPU sensor (virtual machines, some boards).
    readonly property bool hasCpuTemp: cpuTempView.path.length > 0
    readonly property bool gpuReady: _gpuKind === "nvidia"
        ? (dgpuRuntimeActive && dgpuHasSample)
        : (_gpuKind === "amdgpu" && _amdgpuHasSample)
    readonly property bool gpuAsleep: _gpuKind === "nvidia" && hasDgpuDevice && !dgpuRuntimeActive
    readonly property int gpuPct: gpuReady ? (_gpuKind === "nvidia" ? dgpuPct : _amdgpuPct) : 0
    readonly property bool gpuTempReady: _gpuKind === "nvidia"
        ? dgpuTempReady : (_gpuKind === "amdgpu" && _amdgpuTempReady)
    readonly property bool gpuVramReady: _gpuKind === "nvidia"
        ? dgpuVramReady : (_gpuKind === "amdgpu" && _amdgpuVramReady)
    // An awake GPU that does not report the value. Asleep or not sampled yet keeps its place on screen.
    readonly property bool gpuTempMissing: gpuReady && !gpuTempReady
    readonly property bool gpuVramMissing: gpuReady && !gpuVramReady
    readonly property int gpuTempC: gpuTempReady ? (_gpuKind === "nvidia" ? dgpuTempC : _amdgpuTempC) : 0

    // RAM & Swap (binary GiB labelled GB)
    property real ramUsedGb: 0
    property real ramTotalGb: 14.0
    property int ramPct: 0
    property real swapUsedGb: 0
    property real swapTotalGb: 0
    property int swapPct: 0

    // VRAM = GPU memory; readiness is per value because a GPU may lack a readable VRAM or temp source.
    readonly property real vramUsedGb: gpuVramReady ? (_gpuKind === "nvidia" ? dgpuVramUsedGb : _amdgpuVramUsedGb) : 0
    readonly property real vramTotalGb: _gpuKind === "nvidia" ? dgpuVramTotalGb : _amdgpuVramTotalGb
    readonly property int vramPct: gpuVramReady ? (_gpuKind === "nvidia" ? dgpuVramPct : _amdgpuVramPct) : 0

    // Network throughput
    property real netDownBps: 0
    property real netUpBps: 0
    property string netDownLabel: "0 B/s"
    property string netUpLabel: "0 B/s"
    readonly property string pillNetDownLabel: pillNetVisible ? _fmtPillRate(netDownBps) : ""
    readonly property string pillNetUpLabel: pillNetVisible ? _fmtPillRate(netUpBps) : ""

    // Fixed-length histories for dot sparklines
    readonly property int historyLen: Theme.component.sysMonitor?.sparkCols ?? 62
    property var cpuHistory: _zeroArray(historyLen)
    property var _dgpuHistory: _zeroArray(historyLen)
    // Detailed graph follows the same device as its heading/primary % (dGPU when present).
    readonly property var gpuHistory: _dgpuHistory
    property var downHistory: _zeroArray(historyLen)
    property var upHistory: _zeroArray(historyLen)
    property int sampleRev: 0

    // Storage & processes (SysMonitor widget only)
    property var disks: []
    property var processes: []

    // Internal discovery paths and sampling state
    property bool _discovered: false
    property bool _initialFastDeltaDone: false
    property var _prevCpuStat: ({})
    property double _prevNetMs: 0
    property var _prevNetByIface: ({})
    property var _prevProcTicks: ({})
    property int _clkTck: 100
    property int _pageSize: 4096
    property var _lastProcRows: []

    function _zeroArray(n) {
        const arr = [];
        for (let i = 0; i < n; i++)
            arr.push(0);
        return arr;
    }

    function _pushHistory(arr, val) {
        const target = Math.max(12, root.historyLen);
        const next = Array.isArray(arr) ? arr.slice() : _zeroArray(target);
        next.push(val);
        while (next.length > target)
            next.shift();
        while (next.length < target)
            next.unshift(0);
        return next;
    }

    function _fmtRate(bps) {
        if (!isFinite(bps) || bps < 0)
            return "0 B/s";
        if (bps >= 1048576)
            return (bps / 1048576).toFixed(1) + " MB/s";
        if (bps >= 1024)
            return Math.round(bps / 1024) + " KB/s";
        return Math.round(bps) + " B/s";
    }

    function _fmtPillRate(bps) {
        if (!isFinite(bps) || bps < 0)
            return "0B";
        let rate = bps;
        let unit = 0;
        // Promote once rounding would overflow the shown unit (1023B, 999K, 999M).
        while (unit < 3) {
            const limit = unit === 0 ? 1023.5 : 999.5;
            if (rate < limit)
                break;
            rate /= 1024;
            unit++;
        }
        const decimals = unit >= 2 && rate < 99.95 ? 1 : 0;
        return rate.toFixed(decimals) + "BKMG"[unit];
    }

    function _fmtMemKiB(kib) {
        if (!isFinite(kib))
            return "0 MB";
        const mib = kib / 1024;
        if (mib >= 1023.5)
            return (kib / 1048576).toFixed(1) + " GB";
        if (mib >= 1)
            return Math.round(mib) + " MB";
        return "<1 MB";
    }

    function _fmtCpuPct(pct, hideZero) {
        if (!isFinite(pct))
            return "";
        const r = Math.round(pct);
        if (r >= 10)
            return r + "%";
        if (pct >= 0.5)
            return pct.toFixed(1) + "%";
        return hideZero ? "" : "<0.5%";
    }

    function setProcSort(mode) {
        const next = (mode === "cpu") ? "cpu" : "ram";
        if (procSortMode === next)
            return;
        procSortMode = next;
        _rebuildProcesses();
    }

    function setProcSortMode(mode) {
        setProcSort(mode);
    }

    // At start, not once a stat is visible: the GPU item stays hidden until a GPU has been found.
    Component.onCompleted: _ensureDiscovery()

    function _ensureDiscovery() {
        if (_discovered || discoveryProc.running)
            return;
        discoveryProc.running = true;
    }

    function _resetCpuBaselines() {
        _prevCpuStat = ({});
    }

    function _resetNetBaselines() {
        _prevNetMs = 0;
        _prevNetByIface = ({});
        netDownBps = 0;
        netUpBps = 0;
    }

    function _resetProcBaselines() {
        _prevProcTicks = ({});
    }

    function _resetGpuState() {
        dgpuRuntimeActive = false;
        dgpuHasSample = false;
        dgpuPct = 0;
        dgpuTempC = 0;
        dgpuTempReady = false;
        dgpuVramUsedGb = 0;
        dgpuVramPct = 0;
        dgpuVramReady = false;
        _amdgpuHasSample = false;
        _amdgpuPct = 0;
        _amdgpuTempC = 0;
        _amdgpuTempReady = false;
        _amdgpuVramUsedBytes = -1;
        _amdgpuVramTotalBytes = -1;
        _amdgpuVramUsedGb = 0;
        _amdgpuVramTotalGb = 0;
        _amdgpuVramPct = 0;
        _amdgpuVramReady = false;
    }

    function _reloadAmdgpuViews() {
        if (root._gpuKind !== "amdgpu")
            return;
        if (amdgpuBusyView.path.length > 0)
            amdgpuBusyView.reload();
        if (amdgpuTempView.path.length > 0)
            amdgpuTempView.reload();
        if (amdgpuVramTotalView.path.length > 0)
            amdgpuVramTotalView.reload();
        if (amdgpuVramUsedView.path.length > 0)
            amdgpuVramUsedView.reload();
    }

    function _updateAmdgpuVram() {
        const total = root._amdgpuVramTotalBytes;
        const used = root._amdgpuVramUsedBytes;
        if (root._gpuKind !== "amdgpu" || !(total > 0) || !(used >= 0)) {
            root._amdgpuVramReady = false;
            root._amdgpuVramUsedGb = 0;
            root._amdgpuVramTotalGb = 0;
            root._amdgpuVramPct = 0;
            return;
        }
        root._amdgpuVramReady = true;
        root._amdgpuVramTotalGb = total / 1073741824;
        root._amdgpuVramUsedGb = used / 1073741824;
        root._amdgpuVramPct = Math.max(0, Math.min(100,
            Math.round((used / total) * 100)));
    }

    function sampleNow() {
        if (!active)
            return;
        statView.reload();
        memView.reload();
        if (cpuTempView.path.length > 0)
            cpuTempView.reload();
        // Re-check runtime PM status before every sampling cycle that wants GPU numbers.
        if (gpuWanted && root._gpuKind === "nvidia" && dgpuPowerView.path.length > 0)
            dgpuPowerView.reload();
        if (gpuWanted && root._gpuKind === "amdgpu")
            root._reloadAmdgpuViews();

        if (detailVisible)
            freqView.reload();
        if (netWanted)
            netDevView.reload();

        _dgpuHistory = _pushHistory(_dgpuHistory, root.gpuReady ? root.gpuPct : 0);
        sampleRev++;
    }

    function _refreshDisks() {
        if (!detailVisible || lsblkProc.running)
            return;
        lsblkProc.running = true;
    }

    function _refreshProcesses() {
        if (!detailVisible || psProc.running)
            return;
        psProc.running = true;
    }

    onActiveChanged: {
        if (active) {
            _initialFastDeltaDone = false;
            sampleNow();
            sampleTimer.restart();
            fastDeltaTimer.restart();
        } else {
            sampleTimer.stop();
            fastDeltaTimer.stop();
            diskTimer.stop();
            procTimer.stop();
            _resetCpuBaselines();
            _resetProcBaselines();
            _resetGpuState();
            nvidiaProc.running = false;
        }
    }

    onDetailVisibleChanged: {
        if (detailVisible) {
            if (_discovered)
                sampleNow();
            _refreshDisks();
            _refreshProcesses();
            diskTimer.restart();
            procTimer.restart();
        } else {
            diskTimer.stop();
            procTimer.stop();
            netDownLabel = "0 B/s";
            netUpLabel = "0 B/s";
            _resetProcBaselines();
        }
    }

    onNetWantedChanged: {
        if (!netWanted)
            _resetNetBaselines();
    }

    onGpuWantedChanged: {
        // Drop any cached GPU state; a fresh runtime-status read must re-approve sampling.
        _resetGpuState();
        nvidiaProc.running = false;
        if (gpuWanted && active) {
            if (root._gpuKind === "nvidia" && dgpuPowerView.path.length > 0)
                dgpuPowerView.reload();
            else if (root._gpuKind === "amdgpu")
                root._reloadAmdgpuViews();
        }
    }

    onDgpuRuntimeActiveChanged: {
        if (!dgpuRuntimeActive) {
            dgpuHasSample = false;
            dgpuPct = 0;
            dgpuTempC = 0;
            dgpuTempReady = false;
            dgpuVramUsedGb = 0;
            dgpuVramPct = 0;
            dgpuVramReady = false;
            nvidiaProc.running = false;
        }
    }

    Timer {
        id: sampleTimer
        interval: root.cadenceMs
        repeat: true
        running: root.active
        onTriggered: root.sampleNow()
    }

    // Grab a second CPU delta (and a network delta for detail views) ~250ms after activation.
    Timer {
        id: fastDeltaTimer
        interval: 250
        repeat: false
        onTriggered: {
            if (root.active && !root._initialFastDeltaDone) {
                root._initialFastDeltaDone = true;
                statView.reload();
                if (root.detailVisible)
                    netDevView.reload();
            }
        }
    }

    Timer {
        id: diskTimer
        interval: 15000
        repeat: true
        running: root.detailVisible
        onTriggered: root._refreshDisks()
    }

    Timer {
        id: procTimer
        interval: 2000
        repeat: true
        running: root.detailVisible
        onTriggered: root._refreshProcesses()
    }

    // One-shot discovery for CPU sensor, CPU model, GPU device & paths
    Process {
        id: discoveryProc
        command: [
            "sh", "-c",
            [
                "cpu=$(awk -F: '/^model name/{gsub(/^ +| +$/,\"\",$2); print $2; exit}' /proc/cpuinfo)",
                "find_temp() {",
                "  name=\"$1\"; shift",
                "  for h in /sys/class/hwmon/hwmon*; do",
                "    [ -r \"$h/name\" ] || continue",
                "    [ \"$(cat \"$h/name\" 2>/dev/null)\" = \"$name\" ] || continue",
                "    for lbl in \"$@\"; do",
                "      for f in \"$h\"/temp*_input; do",
                "        [ -r \"$f\" ] || continue",
                "        [ \"$(cat \"${f%_input}_label\" 2>/dev/null)\" = \"$lbl\" ] && { printf '%s' \"$f\"; return 0; }",
                "      done",
                "    done",
                "    for f in \"$h\"/temp1_input; do",
                "      [ -r \"$f\" ] && { printf '%s' \"$f\"; return 0; }",
                "    done",
                "  done",
                "  return 1",
                "}",
                "cpu_temp=$(find_temp k10temp Tctl Tccd1 || find_temp zenpower Tctl Tdie || find_temp coretemp 'Package id 0' 'Core 0' || true)",
                "nvaddr=''; nvrt=''; nvname=''",
                "if command -v nvidia-smi >/dev/null 2>&1; then",
                "  for d in /sys/bus/pci/devices/*; do",
                "    [ -r \"$d/vendor\" ] && [ -r \"$d/class\" ] || continue",
                "    [ \"$(cat \"$d/vendor\" 2>/dev/null)\" = '0x10de' ] || continue",
                "    case \"$(cat \"$d/class\" 2>/dev/null)\" in 0x03*) ;; *) continue ;; esac",
                "    a=${d##*/}",
                "    i=\"/proc/driver/nvidia/gpus/$a/information\"",
                "    r=\"$d/power/runtime_status\"",
                "    [ -r \"$i\" ] && [ -r \"$r\" ] || continue",
                "    n=$(awk -F: '/^Model:/{sub(/^[[:space:]]+/, \"\", $2); sub(/[[:space:]]+$/, \"\", $2); print $2; exit}' \"$i\")",
                "    [ -n \"$n\" ] || continue",
                "    nvaddr=\"$a\"; nvrt=\"$r\"; nvname=\"$n\"; break",
                "  done",
                "fi",
                "amdbusy=''; amdtemp=''; amdvramt=''; amdvramu=''; amdname=''",
                "if [ -z \"$nvaddr\" ]; then",
                "  for d in /sys/bus/pci/devices/*; do",
                "    [ -r \"$d/class\" ] || continue",
                "    case \"$(cat \"$d/class\" 2>/dev/null)\" in 0x03*) ;; *) continue ;; esac",
                "    [ -e \"$d/driver\" ] || continue",
                "    [ \"$(basename \"$(readlink -f \"$d/driver\" 2>/dev/null)\")\" = 'amdgpu' ] || continue",
                "    b=\"$d/gpu_busy_percent\"",
                "    [ -r \"$b\" ] || continue",
                "    a=${d##*/}",
                "    t=''",
                "    for tf in \"$d\"/hwmon/hwmon*/temp1_input; do [ -r \"$tf\" ] && { t=\"$tf\"; break; }; done",
                "    vt=''; vu=''",
                "    [ -r \"$d/mem_info_vram_total\" ] && vt=\"$d/mem_info_vram_total\"",
                "    [ -r \"$d/mem_info_vram_used\" ] && vu=\"$d/mem_info_vram_used\"",
                "    ids=$(awk -F= '/^PCI_ID=/{print $2; exit}' \"$d/uevent\" 2>/dev/null)",
                "    vid=${ids%%:*}; did=${ids##*:}",
                "    nm=''",
                "    if [ -n \"$vid\" ] && [ -n \"$did\" ] && [ -r /usr/share/hwdata/pci.ids ]; then",
                "      nm=$(awk -v v=\"$vid\" -v d=\"$did\" '/^[0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][[:space:]]/ { cur=$1; next } cur==v && $1==d { sub(/^[[:space:]]*[0-9a-fA-F]+[[:space:]]+/, \"\"); print; exit }' /usr/share/hwdata/pci.ids 2>/dev/null)",
                "    fi",
                "    if [ -z \"$nm\" ] && command -v lspci >/dev/null 2>&1; then",
                "      nm=$(lspci -s \"$a\" -mm 2>/dev/null | awk -F'\"' '{ print $6 }')",
                "    fi",
                "    [ -n \"$nm\" ] || nm='AMD GPU'",
                "    amdbusy=\"$b\"; amdtemp=\"$t\"; amdvramt=\"$vt\"; amdvramu=\"$vu\"; amdname=\"$nm\"; break",
                "  done",
                "fi",
                "clk=$(getconf CLK_TCK 2>/dev/null)",
                "page=$(getconf PAGESIZE 2>/dev/null)",
                "printf 'CPU=%s\\nCPUTEMP=%s\\nNVADDR=%s\\nNVRUNTIME=%s\\nNVNAME=%s\\nAMDNAME=%s\\nAMDBUSY=%s\\nAMDTEMP=%s\\nAMDVRAMTOTAL=%s\\nAMDVRAMUSED=%s\\nCLK=%s\\nPAGE=%s\\n' \"$cpu\" \"$cpu_temp\" \"$nvaddr\" \"$nvrt\" \"$nvname\" \"$amdname\" \"$amdbusy\" \"$amdtemp\" \"$amdvramt\" \"$amdvramu\" \"$clk\" \"$page\""
            ].join("\n")
        ]
        stdout: StdioCollector {
            onStreamFinished: root._parseDiscovery(this.text)
        }
    }

    function _shortGpuName(raw, kind) {
        const name = String(raw || "").trim();
        if (!name)
            return "";
        if (kind === "nvidia") {
            let out = name.replace(/\s+laptop\s+gpu$/i, "");
            out = out.replace(/^(?:nvidia|geforce)\s+/i, "");
            out = out.replace(/^(?:nvidia|geforce)\s+/i, "").trim();
            return out.length > 0 ? out : name;
        }
        let out = name;
        const bracket = name.match(/\[([^\]]+)\]/);
        if (bracket && bracket[1].trim())
            out = bracket[1].trim();
        out = out.split(/\s*\/\s*/)[0].trim();
        out = out.replace(/^AMD\s+(?=Radeon\b)/i, "");
        out = out.replace(/^(?:Radeon\s+)+/i, "").trim();
        return out.length > 0 ? out : name;
    }

    function _parseDiscovery(raw) {
        root._discovered = true;
        const vals = Object.create(null);
        for (const line of String(raw || "").split("\n")) {
            const idx = line.indexOf("=");
            if (idx < 0)
                continue;
            vals[line.slice(0, idx).trim()] = line.slice(idx + 1).trim();
        }
        if (vals.CPU) {
            const v = vals.CPU;
            const m = v.match(/Ryzen\s+\d+\s+\S+/i);
            cpuModel = m ? m[0].toUpperCase() : v.replace(/^AMD\s+/i, "").replace(/\s+with.*$/i, "").toUpperCase();
        }
        if (vals.CPUTEMP)
            cpuTempView.path = vals.CPUTEMP;
        if (vals.NVADDR) {
            root._gpuKind = "nvidia";
            root._nvidiaAddr = vals.NVADDR;
            root.gpuName = root._shortGpuName(vals.NVNAME, "nvidia");
            root.dgpuRuntimeTracked = true;
            if (vals.NVRUNTIME)
                dgpuPowerView.path = vals.NVRUNTIME;
        } else if (vals.AMDBUSY) {
            root._gpuKind = "amdgpu";
            root._nvidiaAddr = "";
            root.gpuName = root._shortGpuName(vals.AMDNAME, "amdgpu");
            root.dgpuRuntimeTracked = false;
            amdgpuBusyView.path = vals.AMDBUSY;
            if (vals.AMDTEMP)
                amdgpuTempView.path = vals.AMDTEMP;
            if (vals.AMDVRAMTOTAL)
                amdgpuVramTotalView.path = vals.AMDVRAMTOTAL;
            if (vals.AMDVRAMUSED)
                amdgpuVramUsedView.path = vals.AMDVRAMUSED;
        } else {
            root._gpuKind = "";
            root._nvidiaAddr = "";
            root.gpuName = "";
            root.dgpuRuntimeTracked = false;
        }
        if (vals.CLK)
            _clkTck = Number(vals.CLK) || 100;
        if (vals.PAGE)
            _pageSize = Number(vals.PAGE) || 4096;
        if (active)
            sampleNow();
    }

    // ---- In-process FileView readers ----

    FileView {
        id: statView
        path: root.active ? "/proc/stat" : ""
        watchChanges: false
        printErrors: false
        onLoaded: root._parseProcStat(text())
    }

    function _parseProcStat(txt) {
        if (!root.active)
            return;
        const lines = String(txt || "").split("\n");
        const nextPrev = {};
        const usages = [];
        let aggPct = root.cpuPct;
        let hasAggDelta = false;
        let peak = 0;

        for (const line of lines) {
            if (!line.startsWith("cpu"))
                break;
            const parts = line.trim().split(/\s+/);
            const tag = parts[0];
            if (parts.length < 5)
                continue;
            // Sum only user..steal (8 fields): guest/guest_nice are already in user/nice.
            let total = 0;
            const last = Math.min(8, parts.length - 1);
            for (let i = 1; i <= last; i++)
                total += Number(parts[i]) || 0;
            const idle = (Number(parts[4]) || 0) + (Number(parts[5]) || 0);
            nextPrev[tag] = { total, idle };

            const prev = _prevCpuStat[tag];
            let pct = 0;
            if (prev) {
                const dt = total - prev.total;
                const di = idle - prev.idle;
                if (dt > 0)
                    pct = Math.max(0, Math.min(100, Math.round(((dt - di) / dt) * 100)));
            }

            if (tag === "cpu") {
                if (prev) {
                    aggPct = pct;
                    hasAggDelta = true;
                }
            } else {
                usages.push(pct);
                if (pct > peak)
                    peak = pct;
            }
        }

        _prevCpuStat = nextPrev;
        if (usages.length > 0)
            threadCount = usages.length;
        if (hasAggDelta) {
            cpuPct = aggPct;
            threadUsages = usages;
            peakThreadPct = peak;
            cpuHistory = _pushHistory(cpuHistory, aggPct);
            sampleRev++;
        }
    }

    FileView {
        id: memView
        path: root.active ? "/proc/meminfo" : ""
        watchChanges: false
        printErrors: false
        onLoaded: {
            const vals = {};
            for (const line of String(text() || "").split("\n")) {
                const m = line.match(/^(\w+):\s+(\d+)/);
                if (m)
                    vals[m[1]] = Number(m[2]);
            }
            const memTot = vals["MemTotal"] || 0;
            const memAvail = vals["MemAvailable"] !== undefined ? vals["MemAvailable"] : (vals["MemFree"] || 0);
            if (memTot > 0) {
                const usedKb = Math.max(0, memTot - memAvail);
                root.ramTotalGb = memTot / 1048576;
                root.ramUsedGb = usedKb / 1048576;
                root.ramPct = Math.max(0, Math.min(100, Math.round((usedKb / memTot) * 100)));
            }
            const swTot = vals["SwapTotal"] || 0;
            const swFree = vals["SwapFree"] || 0;
            if (swTot > 0) {
                const swUsed = Math.max(0, swTot - swFree);
                root.swapTotalGb = swTot / 1048576;
                root.swapUsedGb = swUsed / 1048576;
                root.swapPct = Math.max(0, Math.min(100, Math.round((swUsed / swTot) * 100)));
            } else {
                root.swapTotalGb = 0;
                root.swapUsedGb = 0;
                root.swapPct = 0;
            }
        }
    }

    FileView {
        id: cpuTempView
        watchChanges: false
        printErrors: false
        onLoaded: {
            const mc = Number(String(text() || "").trim());
            if (isFinite(mc) && mc > 0) {
                root.cpuTempC = Math.round(mc / 1000);
                root.cpuTempReady = true;
            }
        }
    }

    FileView {
        id: dgpuPowerView
        watchChanges: false
        printErrors: false
        onLoaded: {
            // Only a fresh, successful read of "active" may approve NVIDIA sampling.
            const freshActive = (String(text() || "").trim() === "active")
                && root.active && root.gpuWanted && root._gpuKind === "nvidia";
            root.dgpuRuntimeActive = freshActive;
            if (freshActive && !nvidiaProc.running)
                nvidiaProc.running = true;
        }
        onLoadFailed: error => {
            root.dgpuRuntimeActive = false;
            nvidiaProc.running = false;
        }
    }

    FileView {
        id: amdgpuBusyView
        watchChanges: false
        printErrors: false
        onLoaded: {
            if (!root.active || !root.gpuWanted || root._gpuKind !== "amdgpu")
                return;
            const busy = Number(String(text() || "").trim());
            if (!isFinite(busy))
                return;
            root._amdgpuPct = Math.max(0, Math.min(100, Math.round(busy)));
            root._amdgpuHasSample = true;
        }
        onLoadFailed: error => {
            if (root._gpuKind === "amdgpu")
                root._amdgpuHasSample = false;
        }
    }

    FileView {
        id: amdgpuTempView
        watchChanges: false
        printErrors: false
        onLoaded: {
            if (!root.active || !root.gpuWanted || root._gpuKind !== "amdgpu")
                return;
            const mc = Number(String(text() || "").trim());
            if (isFinite(mc) && mc > 0) {
                root._amdgpuTempC = Math.round(mc / 1000);
                root._amdgpuTempReady = true;
            } else {
                root._amdgpuTempC = 0;
                root._amdgpuTempReady = false;
            }
        }
        onLoadFailed: error => {
            if (root._gpuKind === "amdgpu") {
                root._amdgpuTempC = 0;
                root._amdgpuTempReady = false;
            }
        }
    }

    FileView {
        id: amdgpuVramTotalView
        watchChanges: false
        printErrors: false
        onLoaded: {
            if (!root.active || !root.gpuWanted || root._gpuKind !== "amdgpu")
                return;
            const bytes = Number(String(text() || "").trim());
            root._amdgpuVramTotalBytes = isFinite(bytes) && bytes > 0 ? bytes : -1;
            root._updateAmdgpuVram();
        }
        onLoadFailed: error => {
            if (root._gpuKind === "amdgpu") {
                root._amdgpuVramTotalBytes = -1;
                root._updateAmdgpuVram();
            }
        }
    }

    FileView {
        id: amdgpuVramUsedView
        watchChanges: false
        printErrors: false
        onLoaded: {
            if (!root.active || !root.gpuWanted || root._gpuKind !== "amdgpu")
                return;
            const bytes = Number(String(text() || "").trim());
            root._amdgpuVramUsedBytes = isFinite(bytes) && bytes >= 0 ? bytes : -1;
            root._updateAmdgpuVram();
        }
        onLoadFailed: error => {
            if (root._gpuKind === "amdgpu") {
                root._amdgpuVramUsedBytes = -1;
                root._updateAmdgpuVram();
            }
        }
    }

    FileView {
        id: freqView
        path: root.detailVisible ? "/sys/devices/system/cpu/cpu0/cpufreq/scaling_cur_freq" : ""
        watchChanges: false
        printErrors: false
        onLoaded: {
            const khz = Number(String(text() || "").trim());
            if (isFinite(khz) && khz > 0)
                root.cpuFreqGhz = (khz / 1000000).toFixed(1) + " GHZ";
        }
    }

    FileView {
        id: netDevView
        path: root.netWanted ? "/proc/net/dev" : ""
        watchChanges: false
        printErrors: false
        onLoaded: root._parseNetDev(text())
    }

    function _parseNetDev(txt) {
        if (!root.netWanted)
            return;
        const next = Object.create(null);
        const lines = String(txt || "").split("\n");
        for (let i = 2; i < lines.length; i++) {
            const line = lines[i].trim();
            if (!line)
                continue;
            const colon = line.indexOf(":");
            if (colon < 0)
                continue;
            const iface = line.slice(0, colon).trim();
            if (iface === "lo"
                || iface.startsWith("docker")
                || iface.startsWith("br-")
                || iface.startsWith("veth")
                || iface.startsWith("virbr")
                || iface === "nordlynx"
                || iface.startsWith("tun")
                || iface.startsWith("wg"))
                continue;
            const cols = line.slice(colon + 1).trim().split(/\s+/);
            if (cols.length < 10)
                continue;
            next[iface] = {
                rx: Number(cols[0]) || 0,
                tx: Number(cols[8]) || 0
            };
        }
        const now = Date.now();
        if (_prevNetMs > 0 && now > _prevNetMs) {
            const sec = (now - _prevNetMs) / 1000;
            let rxSum = 0;
            let txSum = 0;
            // Per-interface deltas: new interfaces contribute 0, negative/wrapped deltas are discarded.
            for (const iface in next) {
                const prev = _prevNetByIface[iface];
                if (!prev)
                    continue;
                const drx = next[iface].rx - prev.rx;
                const dtx = next[iface].tx - prev.tx;
                if (drx > 0)
                    rxSum += drx;
                if (dtx > 0)
                    txSum += dtx;
            }
            const down = rxSum / sec;
            const up = txSum / sec;
            netDownBps = down;
            netUpBps = up;
            if (detailVisible) {
                netDownLabel = _fmtRate(down);
                netUpLabel = _fmtRate(up);
                downHistory = _pushHistory(downHistory, Math.max(0, Math.round(down)));
                upHistory = _pushHistory(upHistory, Math.max(0, Math.round(up)));
                sampleRev++;
            }
        }
        _prevNetMs = now;
        _prevNetByIface = next;
    }

    // ---- Bounded one-shot NVIDIA queries (started only after a fresh status read says active) ----

    Process {
        id: nvidiaProc
        running: false
        command: [
            "nvidia-smi",
            "-i", root._nvidiaAddr,
            "--query-gpu=utilization.gpu,temperature.gpu,memory.used,memory.total",
            "--format=csv,noheader,nounits"
        ]
        stdout: SplitParser {
            onRead: line => root._parseNvidiaLine(line)
        }
        onExited: (code) => {
            if (code !== 0) {
                root.dgpuHasSample = false;
                root.dgpuPct = 0;
                root.dgpuTempC = 0;
                root.dgpuTempReady = false;
                root.dgpuVramUsedGb = 0;
                root.dgpuVramTotalGb = 0;
                root.dgpuVramPct = 0;
                root.dgpuVramReady = false;
            }
        }
    }

    function _nvidiaValue(raw) {
        const s = String(raw || "").trim();
        if (s.length === 0 || /^\[?n\/a\]?$/i.test(s))
            return NaN;
        const n = Number(s);
        return isFinite(n) ? n : NaN;
    }

    function _parseNvidiaLine(line) {
        const fields = String(line || "").split(",");
        if (fields.length < 4)
            return;
        const util = _nvidiaValue(fields[0]);
        const temp = _nvidiaValue(fields[1]);
        const used = _nvidiaValue(fields[2]);
        const total = _nvidiaValue(fields[3]);
        dgpuHasSample = isFinite(util);
        if (isFinite(util))
            dgpuPct = Math.max(0, Math.min(100, Math.round(util)));
        if (isFinite(temp)) {
            dgpuTempC = Math.round(temp);
            dgpuTempReady = true;
        } else {
            dgpuTempC = 0;
            dgpuTempReady = false;
        }
        if (isFinite(used) && isFinite(total) && total > 0) {
            dgpuVramUsedGb = used / 1024;
            dgpuVramTotalGb = total / 1024;
            dgpuVramPct = Math.max(0, Math.min(100, Math.round((used / total) * 100)));
            dgpuVramReady = true;
        } else {
            dgpuVramUsedGb = 0;
            dgpuVramTotalGb = 0;
            dgpuVramPct = 0;
            dgpuVramReady = false;
        }
    }

    // ---- Disks & Processes (ONLY while SysMonitor widget is visible) ----

    Process {
        id: lsblkProc
        command: ["lsblk", "-J", "-b", "-o", "NAME,LABEL,UUID,MOUNTPOINT,FSUSED,FSSIZE,FSTYPE"]
        stdout: StdioCollector {
            onStreamFinished: root._parseLsblk(this.text)
        }
    }

    function _parseLsblk(raw) {
        try {
            const parsed = JSON.parse(String(raw || "{}"));
            const devs = Array.isArray(parsed.blockdevices) ? parsed.blockdevices : [];
            const seen = new Set();
            const found = [];

            function walk(node) {
                if (!node)
                    return;
                const mp = String(node.mountpoint || "");
                const ft = String(node.fstype || "");
                const fsSize = Number(node.fssize);
                const fsUsed = Number(node.fsused);
                const uuid = String(node.uuid || node.name || "");
                if (isFinite(fsSize) && fsSize > 0
                    && isFinite(fsUsed) && fsUsed >= 0
                    && ft !== "swap"
                    && mp !== "[SWAP]"
                    && mp !== "/boot"
                    && mp !== "/boot/efi"
                    && !seen.has(uuid)) {
                    seen.add(uuid);
                    const lblRaw = node.label ? String(node.label) : (mp === "/" ? "OS" : String(node.name || uuid));
                    const totalGb = Math.round(fsSize / 1073741824);
                    const usedGb = Math.round(fsUsed / 1073741824);
                    const pct = Math.max(0, Math.min(100, Math.round((fsUsed / fsSize) * 100)));
                    found.push({
                        id: uuid,
                        label: lblRaw.toUpperCase(),
                        mountpoint: mp,
                        usedGb,
                        totalGb,
                        pct
                    });
                }
                if (Array.isArray(node.children)) {
                    for (const ch of node.children)
                        walk(ch);
                }
            }

            for (const d of devs)
                walk(d);

            found.sort((a, b) => {
                const aOs = a.label === "OS" || a.mountpoint === "/";
                const bOs = b.label === "OS" || b.mountpoint === "/";
                if (aOs !== bOs)
                    return aOs ? -1 : 1;
                return a.label.localeCompare(b.label);
            });

            disks = found;
        } catch (e) {
            // Keep prior disk list on transient parse failure
        }
    }

    Process {
        id: psProc
        command: [
            "sh", "-c",
            "for f in /proc/[0-9]*/stat; do IFS= read -r l < \"$f\" 2>/dev/null || continue; printf '%s\\n' \"$l\"; done"
        ]
        stdout: StdioCollector {
            onStreamFinished: root._parseProcList(this.text)
        }
    }

    function _friendlyProcName(comm) {
        const c = String(comm || "").trim();
        if (!c)
            return "";
        if (c === "zen-bin" || c === "Isolated Web Co" || c === "Web Content" || c === "WebExtensions" || c === "Socket Process" || c === "RDD Process" || c === "Utility Process")
            return "Zen Browser";
        if (c === "steamwebhelper" || c === "steam")
            return "Steam";
        if (c === "ghostty")
            return "Ghostty";
        if (c === "easyeffects")
            return "Easy Effects";
        if (c === "obsidian")
            return "Obsidian";
        if (c === "spotify")
            return "Spotify";
        if (c === "vesktop" || c === "Discord")
            return "Vesktop";
        if (c === "Telegram")
            return "Telegram";
        if (c === "herdr-app")
            return "Herdr";
        return c;
    }

    function _parseProcList(raw) {
        if (!root.detailVisible)
            return;
        const now = Date.now();
        const prev = _prevProcTicks;
        const next = Object.create(null);
        const clk = _clkTck > 0 ? _clkTck : 100;
        const pageKb = (_pageSize > 0 ? _pageSize : 4096) / 1024;
        const normDiv = Math.max(1, root.threadCount);
        const rows = [];
        for (const line of String(raw || "").split("\n")) {
            const s = line.trim();
            if (!s)
                continue;
            const sp = s.indexOf(" ");
            const op = s.indexOf("(");
            const lp = s.lastIndexOf(")");
            if (sp <= 0 || op < sp || lp <= op || lp + 2 >= s.length)
                continue;
            const pid = s.slice(0, sp);
            const comm = s.slice(op + 1, lp);
            const rest = s.slice(lp + 2).trim().split(/\s+/);
            // rest[0] is field 3 (state): utime=14->rest[11], stime=15->rest[12],
            // starttime=22->rest[19], rss=24->rest[21].
            if (rest.length < 22)
                continue;
            const ticks = (Number(rest[11]) || 0) + (Number(rest[12]) || 0);
            const starttime = rest[19];
            const rssKb = (Number(rest[21]) || 0) * pageKb;
            const name = _friendlyProcName(comm);
            if (!name)
                continue;
            const key = pid + ":" + starttime;
            next[key] = { ticks: ticks, ms: now };
            const p = prev[key];
            let cpu = 0;
            if (p && now > p.ms) {
                const dtick = ticks - p.ticks;
                if (dtick > 0)
                    cpu = ((dtick / clk) / ((now - p.ms) / 1000) * 100) / normDiv;
            }
            rows.push({ name, cpu, memKb: rssKb });
        }
        _prevProcTicks = next;
        _lastProcRows = rows;
        _rebuildProcesses();
    }

    function _rebuildProcesses() {
        const byName = new Map();
        const merged = [];
        for (const row of _lastProcRows) {
            let g = byName.get(row.name);
            if (!g) {
                g = { name: row.name, cpu: 0, memKb: 0, count: 0 };
                byName.set(row.name, g);
                merged.push(g);
            }
            g.cpu += row.cpu;
            g.memKb += row.memKb;
            g.count += 1;
        }

        const sortCpu = (procSortMode === "cpu");
        merged.sort((a, b) => {
            const av = sortCpu ? a.cpu : a.memKb;
            const bv = sortCpu ? b.cpu : b.memKb;
            if (av !== bv)
                return bv - av;
            if (a.memKb !== b.memKb)
                return b.memKb - a.memKb;
            return a.name.localeCompare(b.name);
        });

        const top = merged.slice(0, Theme.component.sysMonitor?.procLimitLaptop ?? 11);
        const maxVal = top.length > 0 ? Math.max(0.001, sortCpu ? top[0].cpu : top[0].memKb) : 1;
        const out = [];
        for (const p of top) {
            const val = sortCpu ? p.cpu : p.memKb;
            out.push({
                name: p.name,
                count: p.count,
                cpu: p.cpu,
                memKb: p.memKb,
                cpuLabel: _fmtCpuPct(p.cpu, false),
                memLabel: _fmtMemKiB(p.memKb),
                frac: Math.max(0.02, Math.min(1.0, val / maxVal)),
                warn: p.cpu >= 15
            });
        }
        processes = out;
    }
}
