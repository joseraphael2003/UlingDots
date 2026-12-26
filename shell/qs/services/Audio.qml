pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Services.Pipewire

// Tracks PipeWire default sink/source, hardware device lists, and active playback streams.
// Preserves the existing Volume OSD API while adding Sound page pickers and per-app controls.
Singleton {
    id: root

    readonly property var sink: Pipewire.defaultAudioSink
    readonly property bool ready: !!(sink && sink.ready && sink.audio)
    readonly property real volume: {
        const v = sink?.audio?.volume;
        return (typeof v === "number" && !isNaN(v)) ? Math.max(0, v) : 0;
    }
    readonly property int volumePercent: Math.round(volume * 100)
    readonly property bool muted: sink?.audio?.muted ?? false

    readonly property var source: Pipewire.defaultAudioSource
    readonly property bool sourceReady: !!(source && source.ready && source.audio)
    readonly property real sourceVolume: {
        const v = source?.audio?.volume;
        return (typeof v === "number" && !isNaN(v)) ? Math.max(0, v) : 0;
    }
    readonly property int sourceVolumePercent: Math.round(sourceVolume * 100)
    readonly property bool sourceMuted: source?.audio?.muted ?? false

    readonly property var allNodes: Pipewire.nodes.values ?? []

    // Track all non-utility PipeWire nodes up front so `ready` and `audio` populate reliably.
    readonly property var _candidateNodes: {
        const list = [];
        const seen = Object.create(null);
        const pushUnique = n => {
            if (!n)
                return;
            const k = String(n.id);
            if (!seen[k]) {
                seen[k] = true;
                list.push(n);
            }
        };
        pushUnique(root.sink);
        pushUnique(root.source);
        for (const n of allNodes) {
            if (!n)
                continue;
            const name = n.name ?? "";
            if (name === "Dummy-Driver" || name === "Freewheel-Driver" || name === "Midi-Bridge")
                continue;
            if (name.startsWith("ee_soe_") || name.startsWith("ee_sie_") || name.endsWith(".monitor"))
                continue;
            if ((n.type & PwNodeType.Audio) !== 0
                || n.isSink
                || n.isStream
                || name.startsWith("alsa_")
                || name.startsWith("bluez_")
                || name.startsWith("easyeffects_"))
                pushUnique(n);
        }
        return list;
    }

    readonly property var sinks: {
        const out = [];
        for (const n of allNodes) {
            if (!n || !n.ready || !n.audio)
                continue;
            if (!n.isSink || n.isStream)
                continue;
            const name = n.name ?? "";
            if (name.startsWith("ee_soe_") || name.startsWith("ee_sie_"))
                continue;
            out.push(n);
        }
        return out;
    }

    readonly property var sources: {
        const out = [];
        for (const n of allNodes) {
            if (!n || !n.ready)
                continue;
            if (n.isSink || n.isStream)
                continue;
            const mc = n.properties?.["media.class"] ?? "";
            const isVirtualSrc = mc.startsWith("Audio/Source");
            if (!n.audio && !isVirtualSrc)
                continue;
            if ((n.type & (PwNodeType.AudioSource | PwNodeType.Source)) === 0 && !isVirtualSrc)
                continue;
            const name = n.name ?? "";
            if (name.endsWith(".monitor") || name.startsWith("ee_soe_") || name.startsWith("ee_sie_"))
                continue;
            out.push(n);
        }
        return out;
    }

    readonly property var streams: {
        const out = [];
        for (const n of allNodes) {
            if (!n || !n.ready || !n.audio)
                continue;
            if (!n.isStream || n.isSink)
                continue;
            const mc = n.properties?.["media.class"] ?? "";
            if ((n.type & PwNodeType.AudioOutStream) === 0 && mc !== "Stream/Output/Audio")
                continue;
            const name = n.name ?? "";
            if (name.startsWith("ee_soe_") || name.startsWith("ee_sie_"))
                continue;
            out.push(n);
        }
        return out;
    }

    property bool osdVisible: false

    property bool _initialized: false
    property bool _suppressOsd: false
    property int _lastPct: -1
    property bool _lastMuted: false

    PwObjectTracker {
        objects: root._candidateNodes
    }

    onReadyChanged: {
        if (ready && !_initialized) {
            _lastPct = volumePercent;
            _lastMuted = muted;
            settleTimer.restart();
        }
    }

    onVolumePercentChanged: handleAudioChange()
    onMutedChanged: handleAudioChange()

    function handleAudioChange() {
        if (!ready)
            return;
        if (!_initialized) {
            _lastPct = volumePercent;
            _lastMuted = muted;
            if (!settleTimer.running)
                settleTimer.restart();
            return;
        }
        if (_suppressOsd) {
            _lastPct = volumePercent;
            _lastMuted = muted;
            return;
        }
        if (volumePercent !== _lastPct || muted !== _lastMuted) {
            _lastPct = volumePercent;
            _lastMuted = muted;
            showOsd();
        }
    }

    function showOsd() {
        osdVisible = true;
        osdTimer.restart();
    }

    function stepVolume(delta) {
        if (!ready)
            return;
        const next = Math.max(0, Math.min(1.5, volume + delta));
        if (delta > 0 && muted)
            sink.audio.muted = false;
        sink.audio.volume = next;
    }

    function setVolume(v, showOsdFlag) {
        if (!ready)
            return;
        if (!showOsdFlag) {
            _suppressOsd = true;
            suppressOsdTimer.restart();
        }
        const next = Math.max(0, Math.min(1.0, v));
        if (next > 0 && muted)
            sink.audio.muted = false;
        sink.audio.volume = next;
    }

    function toggleMute() {
        if (!ready)
            return;
        sink.audio.muted = !sink.audio.muted;
    }

    function setSourceVolume(v) {
        if (!sourceReady)
            return;
        const next = Math.max(0, Math.min(1.0, v));
        if (next > 0 && source.audio.muted)
            source.audio.muted = false;
        source.audio.volume = next;
    }

    function toggleSourceMute() {
        if (!sourceReady)
            return;
        source.audio.muted = !source.audio.muted;
    }

    function setDefaultSink(node) {
        if (!node)
            return;
        _suppressOsd = true;
        suppressOsdTimer.restart();
        Pipewire.preferredDefaultAudioSink = node;
    }

    function setDefaultSource(node) {
        if (!node)
            return;
        Pipewire.preferredDefaultAudioSource = node;
    }

    function setNodeVolume(node, v) {
        if (!node || !node.audio)
            return;
        if (node === root.sink) {
            setVolume(v, false);
            return;
        }
        const next = Math.max(0, Math.min(1.0, v));
        if (next > 0 && node.audio.muted)
            node.audio.muted = false;
        node.audio.volume = next;
    }

    function toggleNodeMute(node) {
        if (!node || !node.audio)
            return;
        if (node === root.sink) {
            _suppressOsd = true;
            suppressOsdTimer.restart();
        }
        node.audio.muted = !node.audio.muted;
    }

    function nodeLabel(node) {
        if (!node)
            return "Audio";
        const nName = node.name ?? "";
        if (nName === "easyeffects_sink")
            return "Easy Effects Sink";
        if (nName === "easyeffects_source")
            return "Easy Effects Source";
        if (nName.includes("analog-stereo"))
            return node.isSink ? "Speakers" : "Internal Mic";
        return (node.nickname || node.description || nName || "Audio").trim();
    }

    function nodeIcon(node) {
        if (!node)
            return "volume_up";
        const hint = `${node.name ?? ""} ${node.description ?? ""} ${node.nickname ?? ""}`.toLowerCase();
        if (!node.isSink)
            return "mic";
        if (/bluez|headphone|headset|ear/i.test(hint))
            return "headphones";
        if (/hdmi|displayport/i.test(hint))
            return "tv";
        return "speaker";
    }

    function streamLabel(node) {
        if (!node)
            return "Application";
        const props = node.properties ?? {};
        return (props["application.name"] || node.description || node.name || "Application").trim();
    }

    function streamIconSource(node) {
        if (!node)
            return "";
        const props = node.properties ?? {};
        const rawIcon = (props["application.icon-name"] || "").trim();
        if (rawIcon.startsWith("/"))
            return "file://" + rawIcon;
        if (rawIcon.length > 0) {
            const p = Quickshell.iconPath(rawIcon, "");
            if (p && p.length > 0)
                return p;
        }
        const appName = (props["application.name"] || "").trim().toLowerCase();
        if (appName.length > 0) {
            const direct = Quickshell.iconPath(appName, "");
            if (direct && direct.length > 0)
                return direct;
            const bin = (props["application.process.binary"] || "").trim().toLowerCase();
            if (bin.length > 0) {
                const bp = Quickshell.iconPath(bin, "");
                if (bp && bp.length > 0)
                    return bp;
            }
        }
        return "";
    }

    Timer {
        id: settleTimer
        interval: 400
        repeat: false
        onTriggered: {
            root._lastPct = root.volumePercent;
            root._lastMuted = root.muted;
            root._initialized = true;
        }
    }

    Timer {
        id: suppressOsdTimer
        interval: 180
        repeat: false
        onTriggered: {
            root._suppressOsd = false;
            root._lastPct = root.volumePercent;
            root._lastMuted = root.muted;
        }
    }

    Timer {
        id: osdTimer
        interval: Theme.component.osdHold ?? 1600
        repeat: false
        onTriggered: root.osdVisible = false
    }
}
