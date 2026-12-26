pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire

// PulseAudio-compatible controls and page-scoped PipeWire monitoring for Sound settings.
Singleton {
    id: root

    property bool active: false
    property var cards: []
    property var sinks: []
    property var sources: []
    property var sinkInputs: []
    property string error: ""
    property real microphonePeak: 0
    property var _soundQueue: []
    property bool _soundBusy: false
    property bool _refreshQueued: false
    property bool _subscribeRestartDelay: false

    readonly property var streams: {
        const nodes = Audio.streams;
        const inputs = root.sinkInputs;
        return nodes.map(node => {
            const serial = node.properties?.["object.serial"];
            const match = serial === undefined || serial === null ? null : inputs.find(input => String(input.properties?.["object.serial"] ?? "") === String(serial));
            return { node: node, sinkInput: match, movable: !!match, label: Audio.streamLabel(node) };
        });
    }

    readonly property var visibleCards: cards.filter(c => c.name !== "easyeffects_sink")

    function profilesFor(card) {
        return Object.entries(card?.profiles ?? {})
            .filter(([name, profile]) => name !== "easyeffects_sink" && profile?.available !== false)
            .map(([name, profile]) => ({ name: name, description: profile.description ?? name, profile: profile }));
    }

    function portsFor(device) {
        return (device?.ports ?? []) // an array here, unlike a card's profiles
            .filter(port => port.availability !== "not available" || port.name === device.active_port)
            .map(port => ({ name: port.name, description: port.description ?? port.name, port: port }));
    }

    function refresh() {
        if (!active)
            return;
        if (listQuery.running) {
            _refreshQueued = true;
            return;
        }
        listQuery.stdoutText = "";
        listQuery.stderrText = "";
        listQuery.command = ["pactl", "-f", "json", "list"];
        listQuery.running = true;
    }

    function _finishRefresh(exitCode) {
        if (exitCode !== 0) {
            root.error = `Read audio devices failed${listQuery.stderrText.trim() ? `: ${listQuery.stderrText.trim()}` : ` (exit ${exitCode})`}`;
        } else {
            try {
                const data = JSON.parse(listQuery.stdoutText);
                if (!data || !Array.isArray(data.cards) || !Array.isArray(data.sinks)
                    || !Array.isArray(data.sources) || !Array.isArray(data.sink_inputs))
                    throw new Error("Audio device response has missing or invalid lists");
                cards = data.cards;
                sinks = data.sinks;
                sources = data.sources;
                sinkInputs = data.sink_inputs;
                error = "";
            } catch (e) {
                error = `Read audio devices failed: ${e.message}`;
            }
        }
        if (_refreshQueued) {
            _refreshQueued = false;
            refresh();
        }
    }

    function _run(args, label) {
        if (action.running) {
            root.error = "Audio command already in progress";
            return false;
        }
        action.stderrText = "";
        action.label = label;
        action.command = args;
        action.running = true;
        return true;
    }

    function cardProfileCommand(cardName, profileName) {
        return cardName && profileName ? ["pactl", "set-card-profile", cardName, profileName] : null;
    }

    function setCardProfile(cardName, profileName) {
        const command = cardProfileCommand(cardName, profileName);
        return command ? _run(command, "Set card profile") : false;
    }

    function portCommand(kind, objectName, portName) {
        return objectName && portName && (kind === "sink" || kind === "source")
            ? ["pactl", `set-${kind}-port`, objectName, portName] : null;
    }

    function setPort(kind, objectName, portName) {
        const command = portCommand(kind, objectName, portName);
        return command ? _run(command, "Set audio port") : false;
    }

    function balanceVolumes(sink, balance) {
        if (!sink)
            return null;
        const volume = sink.volume ?? {};
        const channels = sink.channel_list?.length ? sink.channel_list : Object.keys(volume);
        if (channels.length === 0)
            return null;
        const percent = key => {
            const entry = volume[key] ?? volume[key.replace(/_/g, "-")];
            const raw = entry?.value_percent;
            if (raw !== undefined) {
                const parsed = Number(String(raw).replace(/%$/, ""));
                return Number.isFinite(parsed) ? parsed : 0;
            }
            const rawValue = Number(entry?.value ?? 0);
            return Number.isFinite(rawValue) ? rawValue / 655.36 : 0;
        };
        const left = percent("front_left");
        const right = percent("front_right");
        const loud = Math.max(left, right, channels.length <= 1 ? percent(String(channels[0] ?? "").replace(/-/g, "_")) : 0);
        const b = Math.max(-1, Math.min(1, Number(balance)));
        if (!Number.isFinite(b))
            return null;
        if (channels.length <= 1)
            return [Math.round(loud)];
        return channels.map(ch => {
            const key = String(ch).replace(/-/g, "_");
            if (key === "front_left") return Math.round(loud * (b > 0 ? 1 - b : 1));
            if (key === "front_right") return Math.round(loud * (b < 0 ? 1 + b : 1));
            return Math.round(percent(key));
        });
    }

    function setBalance(sinkName, balance) {
        const sink = sinks.find(s => s.name === sinkName);
        const channelVolumes = balanceVolumes(sink, balance);
        if (!channelVolumes)
            return false;
        return _run(["pactl", "set-sink-volume", sinkName, ...channelVolumes.map(v => `${v}%`)], "Set balance");
    }

    function moveStreamCommand(stream, sinkName) {
        const index = stream?.sinkInput?.index;
        if (!Number.isInteger(index) || !sinkInputs.some(i => i.index === index) || !sinkName)
            return null;
        return ["pactl", "move-sink-input", String(index), sinkName];
    }

    function moveStream(stream, sinkName) {
        const command = moveStreamCommand(stream, sinkName);
        return command ? _run(command, "Move playback stream") : false;
    }

    function testSoundCommands(node) {
        return node ? ["left", "right"].map(channel => ["pw-play", "--target", String(node.id),
            `/usr/share/sounds/freedesktop/stereo/audio-channel-front-${channel}.oga`]) : [];
    }

    function testSound(node) {
        if (!node)
            return false;
        if (root._soundBusy || root._soundQueue.length > 0) {
            root.error = "A test sound is already queued";
            return false;
        }
        root._soundQueue = testSoundCommands(node);
        _playNext();
        return true;
    }

    function _playNext() {
        if (root._soundQueue.length === 0) {
            root._soundBusy = false;
            return;
        }
        root._soundBusy = true;
        soundTest.command = root._soundQueue.shift();
        soundTest.running = true;
    }

    onActiveChanged: {
        if (active) {
            subscribeRetry.stop();
            _subscribeRestartDelay = false;
            refresh();
        } else {
            subscribeRetry.stop();
            _subscribeRestartDelay = false;
            root.microphonePeak = 0;
        }
    }

    Process {
        id: listQuery
        property string stdoutText: ""
        property string stderrText: ""
        command: ["pactl", "-f", "json", "list"]
        stdout: StdioCollector { onStreamFinished: listQuery.stdoutText = text }
        stderr: StdioCollector { onStreamFinished: listQuery.stderrText = text }
        onExited: (code, status) => root._finishRefresh(code)
    }



    Process {
        id: subscribe
        command: ["pactl", "subscribe"]
        running: root.active && !root._subscribeRestartDelay
        stdout: SplitParser {
            onRead: data => {
                if (root.active && /\b(sink|source|card|sink-input)\b/.test(data))
                    refreshTimer.restart();
            }
        }
        onExited: (code, status) => {
            if (root.active) {
                root.error = `pactl subscribe ended unexpectedly (exit ${code})`;
                root._subscribeRestartDelay = true;
                subscribeRetry.restart();
            }
        }
    }
    Process {
        id: action
        property string label: "Audio action"
        property string stderrText: ""
        stdout: StdioCollector {}
        stderr: StdioCollector { onStreamFinished: action.stderrText = text }
        onExited: (code, status) => {
            if (code !== 0)
                root.error = `${action.label} failed${action.stderrText.trim() ? `: ${action.stderrText.trim()}` : ` (exit ${code})`}`;
            else {
                root.error = "";
                refresh();
            }
        }
    }
    Process {
        id: soundTest
        onExited: (code, status) => {
            if (code !== 0)
                root.error = `Test sound failed (exit ${code})`;
            root._playNext();
        }
    }

    PwObjectTracker {
        objects: Audio.streams
    }

    PwNodePeakMonitor {
        id: peakMonitor
        node: root.active ? Audio.source : null
        enabled: root.active
        onPeakChanged: root.microphonePeak = peak
    }

    Timer {
        id: subscribeRetry
        interval: 1000
        repeat: false
        onTriggered: root._subscribeRestartDelay = false
    }

    Timer {
        id: refreshTimer
        interval: 120
        onTriggered: root.refresh()
    }
}
