pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import Quickshell.Bluetooth

// Power telemetry (UPower battery + peripherals), PowerProfiles switcher,
// real systemd-inhibit Keep Awake, and shared session power actions.
Singleton {
    id: root

    readonly property var dev: {
        const d = UPower.displayDevice;
        if (d && d.isPresent)
            return d;
        for (const x of (UPower.devices.values ?? [])) {
            if (x && x.isLaptopBattery && x.isPresent)
                return x;
        }
        return d;
    }

    readonly property bool ready: !!(dev && dev.ready && dev.isPresent)

    readonly property int percentage: {
        if (!ready)
            return 0;
        const raw = dev.percentage;
        const pct = (raw > 0 && raw <= 1.0) ? raw * 100 : raw;
        return Math.max(0, Math.min(100, Math.round(pct)));
    }

    readonly property bool onBattery: UPower.onBattery
    readonly property bool charging: ready && dev.state === UPowerDeviceState.Charging
    readonly property bool fullyCharged: ready && (dev.state === UPowerDeviceState.FullyCharged || percentage >= 100)
    readonly property bool low: ready && !charging && onBattery && percentage <= 20
    readonly property bool critical: ready && !charging && onBattery && percentage <= 10

    readonly property int profile: PowerProfiles.profile
    readonly property bool hasPerformance: PowerProfiles.hasPerformanceProfile

    readonly property string lidPolicy: ready ? (onBattery ? Settings.lidBattery : Settings.lidAc) : ""
    readonly property bool inhibitLid: Settings.ready && ready && lidPolicy === "nothing"

    property bool keepAwake: false
    property var _lastOnBattery: null
    property string _acProfileApplied: ""

    readonly property string stateLabel: {
        if (!ready)
            return "NO BATTERY";
        if (charging)
            return "CHARGING";
        if (onBattery)
            return "ON BATTERY";
        if (fullyCharged)
            return "FULL";
        return "AC POWER";
    }

    function _formatSeconds(sec) {
        if (!sec || sec <= 0 || isNaN(sec))
            return "";
        const mins = Math.round(sec / 60);
        const h = Math.floor(mins / 60);
        const m = mins % 60;
        if (h > 0)
            return `${h}H ${m}M`;
        return `${m}M`;
    }

    readonly property string shortTimeLabel: {
        if (!ready)
            return "AC";
        if (charging) {
            const t = _formatSeconds(dev.timeToFull);
            return t ? `${t} TO FULL` : "CHARGING";
        }
        if (onBattery) {
            const t = _formatSeconds(dev.timeToEmpty);
            return t ? t : "ON BATTERY";
        }
        return "AC POWER";
    }

    readonly property string heroMetaLabel: {
        if (!ready)
            return "NO BATTERY";
        const watts = Math.abs(dev.changeRate || 0);
        const wattStr = watts > 0.2 ? ` · ${watts.toFixed(1)} W` : "";
        if (charging) {
            const t = _formatSeconds(dev.timeToFull);
            return (t ? `${t} TO FULL` : "CHARGING") + wattStr;
        }
        if (onBattery) {
            const t = _formatSeconds(dev.timeToEmpty);
            return (t ? `${t} LEFT` : "DISCHARGING") + wattStr;
        }
        return "AC POWER · CHARGED" + wattStr;
    }

    readonly property bool healthSupported: !!(ready && dev.healthSupported && dev.healthPercentage > 0)
    readonly property int healthPercent: healthSupported ? Math.round(dev.healthPercentage) : 0
    readonly property string energyLabel: {
        if (!ready || !(dev.energyCapacity > 0))
            return "";
        return `${dev.energy.toFixed(1)} / ${dev.energyCapacity.toFixed(1)} WH`;
    }

    readonly property var peripheralBatteries: {
        const list = [];
        const seen = Object.create(null);

        for (const d of (UPower.devices.values ?? [])) {
            if (!d || d === root.dev || d.isLaptopBattery || d.type === UPowerDeviceType.LinePower || !d.isPresent)
                continue;
            const raw = d.percentage;
            const pct = Math.round((raw > 0 && raw <= 1.0) ? raw * 100 : raw);
            if (!(pct > 0))
                continue;
            const name = (d.model || d.nativePath || "Device").trim();
            const key = name.toLowerCase();
            if (seen[key])
                continue;
            seen[key] = true;
            let icon = "battery_std";
            if (d.type === UPowerDeviceType.Mouse)
                icon = "mouse";
            else if (d.type === UPowerDeviceType.Keyboard)
                icon = "keyboard";
            else if (d.type === UPowerDeviceType.Headphones || d.type === UPowerDeviceType.Headset)
                icon = "headphones";
            else if (d.type === UPowerDeviceType.Phone)
                icon = "smartphone";
            list.push({ key: d.nativePath || key, name, icon, percent: Math.min(100, pct) });
        }

        for (const b of (Bluetooth.devices.values ?? [])) {
            if (!b || !b.connected || !b.batteryAvailable)
                continue;
            const name = (b.name || b.deviceName || b.address || "Device").trim();
            const key = name.toLowerCase();
            if (seen[key])
                continue;
            seen[key] = true;
            const raw = b.battery;
            const pct = Math.round((raw > 0 && raw <= 1.0) ? raw * 100 : raw);
            list.push({ key: b.address || key, name, icon: BluetoothService.deviceIcon(b), percent: Math.max(0, Math.min(100, pct)) });
        }

        return list;
    }

    function setProfile(p) {
        PowerProfiles.profile = p;
    }

    function _profileEnum(name) {
        if (name === "power-saver")
            return PowerProfile.PowerSaver;
        if (name === "balanced")
            return PowerProfile.Balanced;
        if (name === "performance")
            return hasPerformance ? PowerProfile.Performance : PowerProfile.Balanced;
        return -1;
    }

    function _applySourceProfile(battery) {
        if (!Settings.ready)
            return;
        const choice = battery ? Settings.profileBattery : Settings.profileAc;
        const target = _profileEnum(choice);
        if (target >= 0)
            setProfile(target);
    }

    function _syncSourceProfile() {
        if (!ready)
            return;
        _acProfileApplied = "";
        if (_lastOnBattery === null) {
            _lastOnBattery = onBattery;
            return;
        }
        if (_lastOnBattery === onBattery)
            return;
        _lastOnBattery = onBattery;
        _applySourceProfile(onBattery);
    }

    // Machines without a battery are always plugged in: apply the AC profile once UPower's
    // device has settled (if UPower has one) and again whenever the choice changes.
    function _applyNoBatteryProfile() {
        if (ready || !Settings.ready || (dev && !dev.ready))
            return;
        const choice = Settings.profileAc;
        if (_acProfileApplied === choice)
            return;
        _acProfileApplied = choice;
        _applySourceProfile(false);
    }

    onReadyChanged: {
        _syncSourceProfile();
        _applyNoBatteryProfile();
    }
    onOnBatteryChanged: {
        _syncSourceProfile();
        _applyNoBatteryProfile();
    }
    onDevChanged: _applyNoBatteryProfile()

    Connections {
        target: Settings
        function onReadyChanged() {
            root._applyNoBatteryProfile();
        }
        function onProfileAcChanged() {
            root._applyNoBatteryProfile();
        }
    }

    Connections {
        target: root.dev
        function onReadyChanged() {
            root._applyNoBatteryProfile();
        }
    }

    function setKeepAwake(on) {
        keepAwake = !!on;
        keepAwakeStore.setText(keepAwake ? "1" : "0");
    }

    function toggleKeepAwake() {
        setKeepAwake(!keepAwake);
    }

    function runAction(cmd, args) {
        Quickshell.execDetached([cmd].concat(args || []));
    }

    // Keep Awake survives shell reloads: the choice is saved and read back on start.
    // Idle (dim / lock / screen off) is blocked by a Wayland idle inhibitor on the wallpaper
    // layers (WallpaperLayer.qml), which Hyprland applies before hypridle ever hears of it;
    // this logind lock blocks suspend.
    FileView {
        id: keepAwakeStore
        path: Quickshell.env("HOME") + "/.local/state/uling-dots/keep-awake"
        printErrors: false
        onLoaded: root.keepAwake = text().trim() === "1"
    }

    // Both locks hold `cat` on our stdin pipe, not `sleep infinity`: the pipe closes when the
    // shell stops or crashes, so a lock never outlives it.
    Process {
        id: inhibitProc
        running: root.keepAwake
        stdinEnabled: true
        command: ["systemd-inhibit", "--what=sleep", "--who=UlingDots", "--why=Keep Awake", "cat"]
    }

    Process {
        id: lidInhibitProc
        running: root.inhibitLid
        stdinEnabled: true
        command: ["systemd-inhibit", "--what=handle-lid-switch", "--mode=block", "--who=UlingDots", "--why=Lid policy", "cat"]
    }
}
