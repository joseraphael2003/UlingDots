pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Networking

// Network state wrapping Quickshell.Networking (Wi-Fi on/off, scan, connect/PSK, wired)
// plus lightweight nmcli link telemetry, /proc/net/dev sparklines, and NordVPN toggle.
Singleton {
    id: root

    readonly property var devices: Networking.devices.values ?? []
    readonly property bool wifiEnabled: Networking.wifiEnabled
    readonly property bool wifiHardwareEnabled: Networking.wifiHardwareEnabled

    readonly property var wifiDevice: {
        for (const d of devices) {
            if (d && d.type === DeviceType.Wifi)
                return d;
        }
        return null;
    }

    readonly property var wiredDevice: {
        for (const d of devices) {
            if (d && d.type === DeviceType.Wired)
                return d;
        }
        return null;
    }

    readonly property bool scanning: !!(wifiDevice && wifiDevice.scannerEnabled)
    readonly property bool wiredConnected: !!(wiredDevice && wiredDevice.connected)

    readonly property var activeWifi: {
        if (!wifiDevice)
            return null;
        for (const n of (wifiDevice.networks.values ?? [])) {
            if (n && n.connected)
                return n;
        }
        return null;
    }
    readonly property bool wifiConnected: activeWifi !== null
    readonly property bool connected: wifiConnected || wiredConnected

    readonly property var wifiNetworks: {
        if (!wifiDevice)
            return [];
        const bySsid = Object.create(null);
        for (const n of (wifiDevice.networks.values ?? [])) {
            if (!n)
                continue;
            const ssid = (n.name ?? "").trim();
            if (ssid.length === 0)
                continue;
            const prev = bySsid[ssid];
            if (!prev || n.connected || (!prev.connected && n.signalStrength > prev.signalStrength))
                bySsid[ssid] = n;
        }
        const list = Object.values(bySsid);
        list.sort((a, b) => {
            if (a.connected !== b.connected)
                return a.connected ? -1 : 1;
            if (a.known !== b.known)
                return a.known ? -1 : 1;
            const diff = (b.signalStrength ?? 0) - (a.signalStrength ?? 0);
            if (Math.abs(diff) > 0.001)
                return diff;
            return (a.name ?? "").localeCompare(b.name ?? "");
        });
        return list;
    }

    readonly property string primaryTitle: {
        if (wifiConnected)
            return activeWifi.name;
        if (wiredConnected)
            return wiredDevice.network?.name || "Wired";
        return wifiEnabled ? "Disconnected" : "Off";
    }

    readonly property string primaryIcon: {
        if (wifiConnected)
            return "wifi";
        if (wiredConnected)
            return "lan";
        return wifiEnabled ? "wifi" : "wifi_off";
    }

    property string wifiIp: ""
    property string wifiRate: ""
    property string wifiBand: ""
    property string wiredIp: ""
    property string wiredName: ""

    property bool vpnAvailable: false
    property bool vpnConnected: false
    property bool vpnBusy: false
    property string vpnSubtitle: "DISCONNECTED"

    property bool throughputActive: false
    property real downBps: 0
    property real upBps: 0
    property string downLabel: "0 KB/s"
    property string upLabel: "0 KB/s"
    property var downHistory: _zeroHistory()
    property var upHistory: _zeroHistory()
    property int historyRevision: 0

    property double _lastSampleMs: 0
    property real _lastRxBytes: -1
    property real _lastTxBytes: -1
    property string _lastIface: ""
    property string lastError: ""
    property var _hookedNetworks: []

    signal connectFailed(string ssid, string reason)

    function _zeroHistory() {
        const arr = [];
        for (let i = 0; i < 40; i++)
            arr.push(0);
        return arr;
    }

    Component.onCompleted: {
        vpnWhichProc.running = true;
        refreshDetails();
        root._hookNetworks();
    }

    onWifiConnectedChanged: {
        refreshDetails();
        if (wifiConnected)
            lastError = "";
        root._hookNetworks();
    }
    onWifiDeviceChanged: root._hookNetworks()
    onWifiNetworksChanged: root._hookNetworks()
    onWiredConnectedChanged: refreshDetails()
    onThroughputActiveChanged: {
        if (throughputActive) {
            _lastRxBytes = -1;
            _lastTxBytes = -1;
            _lastSampleMs = 0;
            procNetDev.reload();
        }
    }

    function setWifiEnabled(on) {
        Networking.wifiEnabled = !!on;
    }

    function toggleWifi() {
        Networking.wifiEnabled = !Networking.wifiEnabled;
    }

    function setScanning(on) {
        if (wifiDevice)
            wifiDevice.scannerEnabled = !!on;
    }

    function pskSupported(network) {
        if (!network)
            return false;
        const sec = network.security;
        return sec === WifiSecurityType.WpaPsk
            || sec === WifiSecurityType.Wpa2Psk
            || sec === WifiSecurityType.Sae;
    }

    function isSecured(net) {
        if (!net)
            return false;
        return net.security !== WifiSecurityType.Open && net.security !== WifiSecurityType.Owe;
    }

    function securityLabel(net) {
        if (!net)
            return "";
        switch (net.security) {
        case WifiSecurityType.Wpa3SuiteB192:
        case WifiSecurityType.Sae:
            return "WPA3";
        case WifiSecurityType.Wpa2Eap:
        case WifiSecurityType.Wpa2Psk:
            return "WPA2";
        case WifiSecurityType.WpaEap:
        case WifiSecurityType.WpaPsk:
            return "WPA";
        case WifiSecurityType.StaticWep:
        case WifiSecurityType.DynamicWep:
            return "WEP";
        case WifiSecurityType.Open:
        case WifiSecurityType.Owe:
            return "OPEN";
        default:
            return "";
        }
    }

    function signalBars(strength) {
        const s = strength > 1 ? strength / 100 : (strength || 0);
        if (s >= 0.72)
            return 4;
        if (s >= 0.48)
            return 3;
        if (s >= 0.25)
            return 2;
        return 1;
    }

    function isConnecting(net) {
        return !!(net && net.state === ConnectionState.Connecting);
    }

    function connectNetwork(net) {
        if (!net)
            return;
        root._hookNetworks();
        lastError = "";
        net.connect();
    }

    function connectWithPassword(net, psk) {
        if (!net)
            return;
        lastError = "";
        const ssid = (net.name ?? "").trim();
        if (!pskSupported(net)) {
            lastError = "Unsupported Wi-Fi security";
            connectFailed(ssid, lastError);
            return;
        }
        const secret = psk === undefined || psk === null ? "" : String(psk);
        if (secret.length === 0) {
            lastError = "NoSecrets";
            connectFailed(ssid, lastError);
            return;
        }
        root._hookNetworks();
        net.connectWithPsk(secret);
    }

    function _hookNetworks() {
        const dev = wifiDevice;
        if (!dev || !dev.networks)
            return;
        const nets = dev.networks.values ?? [];
        for (const n of nets) {
            if (!n || _hookedNetworks.indexOf(n) !== -1)
                continue;
            _hookedNetworks = _hookedNetworks.concat([n]);
            n.connectionFailed.connect(reason => root._onConnectionFailed(n, reason));
        }
    }

    function _failureMessage(reason) {
        switch (reason) {
        case ConnectionFailReason.NoSecrets:
            return "NoSecrets";
        case ConnectionFailReason.WifiAuthTimeout:
            return "Authentication timed out";
        case ConnectionFailReason.WifiClientDisconnected:
            return "Wi-Fi disconnected";
        case ConnectionFailReason.WifiClientFailed:
            return "Unable to connect";
        case ConnectionFailReason.WifiNetworkLost:
            return "Network is no longer available";
        default:
            return "Connection failed";
        }
    }

    function _onConnectionFailed(net, reason) {
        const ssid = (net?.name ?? "").trim();
        const msg = _failureMessage(reason);
        lastError = msg;
        connectFailed(ssid, msg);
    }

    function disconnectNetwork(net) {
        if (net)
            net.disconnect();
    }

    function refreshDetails() {
        if (!detailsProc.running)
            detailsProc.running = true;
    }

    function refreshVpn() {
        if (vpnAvailable && !vpnStatusProc.running)
            vpnStatusProc.running = true;
    }

    function toggleVpn() {
        if (!vpnAvailable || vpnBusy)
            return;
        vpnBusy = true;
        vpnActionProc.command = ["nordvpn", vpnConnected ? "disconnect" : "connect"];
        vpnActionProc.running = true;
    }

    function formatRate(bps) {
        if (bps >= 1048576)
            return (bps / 1048576).toFixed(1) + " MB/s";
        return (bps / 1024).toFixed(bps >= 102400 ? 0 : 1) + " KB/s";
    }

    function _parseProcNetDev(raw) {
        const iface = (wifiConnected && wifiDevice?.name)
            ? wifiDevice.name
            : (wiredConnected && wiredDevice?.name)
                ? wiredDevice.name
                : (wifiDevice?.name || wiredDevice?.name || "");
        if (!iface)
            return;
        if (iface !== _lastIface) {
            _lastIface = iface;
            _lastRxBytes = -1;
            _lastTxBytes = -1;
            _lastSampleMs = 0;
        }
        const now = Date.now();
        for (const line of raw.split("\n")) {
            const trimmed = line.trim();
            if (!trimmed.startsWith(iface + ":"))
                continue;
            const cols = trimmed.slice(iface.length + 1).trim().split(/\s+/);
            if (cols.length < 9)
                continue;
            const rx = parseFloat(cols[0]);
            const tx = parseFloat(cols[8]);
            if (isNaN(rx) || isNaN(tx))
                continue;
            if (_lastRxBytes >= 0 && _lastSampleMs > 0) {
                const dt = Math.max(0.2, (now - _lastSampleMs) / 1000.0);
                const dDown = Math.max(0, (rx - _lastRxBytes) / dt);
                const dUp = Math.max(0, (tx - _lastTxBytes) / dt);
                downBps = dDown;
                upBps = dUp;
                downLabel = formatRate(dDown);
                upLabel = formatRate(dUp);
                const nhDown = downHistory.slice(1);
                nhDown.push(dDown);
                downHistory = nhDown;
                const nhUp = upHistory.slice(1);
                nhUp.push(dUp);
                upHistory = nhUp;
                historyRevision++;
            }
            _lastRxBytes = rx;
            _lastTxBytes = tx;
            _lastSampleMs = now;
            break;
        }
    }

    Timer {
        id: netPollTimer
        interval: 1000
        repeat: true
        running: root.throughputActive
        onTriggered: procNetDev.reload()
    }

    FileView {
        id: procNetDev
        path: "/proc/net/dev"
        printErrors: false
        onLoaded: root._parseProcNetDev(text())
    }

    Process {
        id: detailsProc
        command: [
            "sh", "-c",
            "nmcli -t -f ACTIVE,RATE,FREQ dev wifi list --rescan no 2>/dev/null | grep '^yes:' | head -n 1; echo '===IP==='; ip -4 -o addr show 2>/dev/null"
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                const parts = text.split("===IP===");
                const wifiLine = (parts[0] ?? "").trim();
                const ipLines = (parts[1] ?? "").trim().split("\n");

                if (wifiLine.startsWith("yes:")) {
                    const f = wifiLine.split(":");
                    root.wifiRate = (f[1] ?? "").replace(/\s*Mbit\/s/i, " MBPS").trim().toUpperCase();
                    const freqMhz = parseInt((f[2] ?? "").replace(/[^\d]/g, ""), 10);
                    if (!isNaN(freqMhz))
                        root.wifiBand = freqMhz >= 5925 ? "6 GHZ" : freqMhz >= 4900 ? "5 GHZ" : "2.4 GHZ";
                    else
                        root.wifiBand = "";
                } else {
                    root.wifiRate = "";
                    root.wifiBand = "";
                }

                const wifiIf = root.wifiDevice?.name ?? "";
                const wiredIf = root.wiredDevice?.name ?? "";
                let foundWifiIp = "";
                let foundWiredIp = "";
                for (const line of ipLines) {
                    const m = line.match(/^\d+:\s+(\S+)\s+inet\s+([\d.]+)/);
                    if (!m)
                        continue;
                    if (m[1] === wifiIf)
                        foundWifiIp = m[2];
                    else if (m[1] === wiredIf)
                        foundWiredIp = m[2];
                }
                root.wifiIp = foundWifiIp || (root.wifiDevice?.address ?? "");
                root.wiredIp = foundWiredIp || (root.wiredDevice?.address ?? "");
            }
        }
    }

    Process {
        id: vpnWhichProc
        command: ["sh", "-c", "command -v nordvpn >/dev/null 2>&1"]
        onExited: (code) => {
            root.vpnAvailable = (code === 0);
            if (root.vpnAvailable)
                root.refreshVpn();
        }
    }

    Process {
        id: vpnStatusProc
        command: ["nordvpn", "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                const clean = text.replace(/\r[^\n]*\r/g, "\n");
                const connected = /Status:\s*Connected/i.test(clean);
                root.vpnConnected = connected;
                if (connected) {
                    const serverM = clean.match(/(?:Hostname|Current server):\s*([^\s\n]+)/i);
                    const countryM = clean.match(/Country:\s*([^\n]+)/i);
                    const techM = clean.match(/Current technology:\s*([^\n]+)/i);
                    const loc = serverM ? serverM[1].toUpperCase() : (countryM ? countryM[1].trim().toUpperCase() : "CONNECTED");
                    const tech = techM ? techM[1].trim().toUpperCase() : "";
                    root.vpnSubtitle = tech ? `${loc} · ${tech}` : loc;
                } else {
                    root.vpnSubtitle = "DISCONNECTED";
                }
            }
        }
    }

    Process {
        id: vpnActionProc
        onExited: {
            root.vpnBusy = false;
            root.refreshVpn();
            root.refreshDetails();
        }
    }
}
