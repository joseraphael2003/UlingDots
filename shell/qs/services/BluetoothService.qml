pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Bluetooth

// Bluetooth adapter & device helper wrapping Quickshell.Bluetooth.
Singleton {
    id: root

    readonly property var adapter: Bluetooth.defaultAdapter
    readonly property bool available: adapter !== null
    readonly property bool enabled: available && adapter.enabled
    readonly property bool discovering: available && adapter.discovering

    readonly property var allDevices: Bluetooth.devices.values ?? []

    readonly property var connectedDevices: {
        const out = [];
        for (const d of allDevices) {
            if (d && d.connected)
                out.push(d);
        }
        out.sort((a, b) => displayName(a).localeCompare(displayName(b)));
        return out;
    }

    readonly property var pairedDevices: {
        const out = [];
        for (const d of allDevices) {
            if (d && d.paired && !d.connected)
                out.push(d);
        }
        out.sort((a, b) => displayName(a).localeCompare(displayName(b)));
        return out;
    }

    readonly property var availableDevices: {
        const out = [];
        const macRe = /^([0-9A-Fa-f]{2}[:-]){5}[0-9A-Fa-f]{2}$/;
        for (const d of allDevices) {
            if (!d || d.paired || d.connected)
                continue;
            const n = displayName(d);
            if (!n || macRe.test(n))
                continue;
            out.push(d);
        }
        out.sort((a, b) => displayName(a).localeCompare(displayName(b)));
        return out;
    }

    readonly property string primarySubtitle: {
        if (!available)
            return "Unavailable";
        if (!enabled)
            return "Off";
        if (connectedDevices.length === 1)
            return displayName(connectedDevices[0]);
        if (connectedDevices.length > 1)
            return `${connectedDevices.length} connected`;
        return "On";
    }

    function displayName(d) {
        if (!d)
            return "Device";
        return (d.name || d.deviceName || d.address || "Device").trim();
    }

    function deviceIcon(d) {
        if (!d)
            return "bluetooth";
        const hint = `${d.icon ?? ""} ${displayName(d)}`.toLowerCase();
        if (/headphone|headset|ear|buds|airpods/.test(hint))
            return "headphones";
        if (/mouse/.test(hint))
            return "mouse";
        if (/keyboard/.test(hint))
            return "keyboard";
        if (/speaker|audio-card/.test(hint))
            return "speaker";
        if (/phone/.test(hint))
            return "smartphone";
        if (/input-gaming|gamepad|controller/.test(hint))
            return "stadia_controller";
        return "bluetooth";
    }

    function deviceKind(d) {
        if (!d)
            return "DEVICE";
        const hint = `${d.icon ?? ""} ${displayName(d)}`.toLowerCase();
        if (/headphone|headset|ear|buds/.test(hint))
            return "AUDIO";
        if (/mouse/.test(hint))
            return "MOUSE";
        if (/keyboard/.test(hint))
            return "KEYBOARD";
        if (/phone/.test(hint))
            return "PHONE";
        if (/speaker/.test(hint))
            return "SPEAKER";
        return "BLUETOOTH";
    }

    function batteryPercent(d) {
        if (!d || !d.batteryAvailable)
            return -1;
        const raw = d.battery;
        const pct = (raw > 0 && raw <= 1.0) ? raw * 100 : raw;
        return Math.max(0, Math.min(100, Math.round(pct)));
    }

    function setEnabled(on) {
        if (adapter)
            adapter.enabled = !!on;
    }

    function toggleEnabled() {
        if (adapter)
            adapter.enabled = !adapter.enabled;
    }

    function setDiscovering(on) {
        if (adapter && adapter.enabled)
            adapter.discovering = !!on;
    }

    function toggleDiscovering() {
        if (adapter && adapter.enabled)
            adapter.discovering = !adapter.discovering;
    }

    function connectDevice(d) {
        if (d)
            d.connect();
    }

    function disconnectDevice(d) {
        if (d)
            d.disconnect();
    }

    function pairDevice(d) {
        if (d)
            d.pair();
    }

    function cancelPair(d) {
        if (d)
            d.cancelPair();
    }

    function forgetDevice(d) {
        if (d)
            d.forget();
    }
}
