import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import qs.services

ColumnLayout {
    id: root

    readonly property var metrics: Theme.component.settings ?? ({})
    readonly property var ccMetrics: Theme.component.controlCenter ?? ({})
    // Keep AudioCards polling/monitoring active only while this page is visible in an open window.
    readonly property bool pageActive: visible && Window.window !== null && Window.window.visible
    readonly property bool controlsEnabled: !SettingsSystem.confirming

    readonly property var currentPactlSink: _pactlSink(Audio.sink)
    readonly property var currentPactlSource: _pactlSource(Audio.source)
    readonly property var currentSinkPorts: currentPactlSink ? AudioCards.portsFor(currentPactlSink) : []
    readonly property var currentSourcePorts: currentPactlSource ? AudioCards.portsFor(currentPactlSource) : []
    readonly property bool canBalance: _hasStereoBalance(currentPactlSink)

    readonly property real meterPitch: Theme.dots.specs?.bar?.pitch ?? 4
    readonly property real meterDotSize: Theme.dots.specs?.bar?.size ?? 2
    readonly property int meterCols: Math.max(16, Math.floor(((metrics.sliderWidth ?? 200) - meterDotSize) / meterPitch) + 1)
    readonly property real micPeak: Math.max(0, Math.min(1, Audio.sourceMuted ? 0 : AudioCards.microphonePeak))
    readonly property int micLitCols: micPeak <= 0 ? 0 : Math.max(1, Math.min(meterCols, Math.round(micPeak * meterCols)))

    spacing: metrics.sectionGap ?? 16

    onPageActiveChanged: AudioCards.active = pageActive
    Component.onCompleted: AudioCards.active = pageActive
    Component.onDestruction: AudioCards.active = false

    function _pactlSink(node) {
        if (!node)
            return null;
        return AudioCards.sinks.find(s => s.name === node.name) ?? null;
    }

    function _pactlSource(node) {
        if (!node)
            return null;
        return AudioCards.sources.find(s => s.name === node.name) ?? null;
    }

    function _channelPercent(volume, key) {
        const entry = volume[key] ?? volume[key.replace(/_/g, "-")];
        const raw = entry?.value_percent;
        if (raw !== undefined) {
            const parsed = Number(String(raw).replace(/%$/, ""));
            return Number.isFinite(parsed) ? parsed : 0;
        }
        const rawValue = Number(entry?.value ?? 0);
        return Number.isFinite(rawValue) ? rawValue / 655.36 : 0;
    }

    function _hasStereoBalance(sink) {
        if (!sink)
            return false;
        const channels = sink.channel_list?.length ? sink.channel_list : Object.keys(sink.volume ?? {});
        const normalized = channels.map(ch => String(ch).replace(/-/g, "_"));
        return normalized.includes("front_left") && normalized.includes("front_right");
    }

    function _sinkBalance(sink) {
        if (!sink)
            return 0;
        const volume = sink.volume ?? {};
        const left = _channelPercent(volume, "front_left");
        const right = _channelPercent(volume, "front_right");
        const loud = Math.max(left, right);
        if (loud <= 0)
            return 0;
        return Math.max(-1, Math.min(1, Number(((right - left) / loud).toFixed(2))));
    }

    function _formatBalance(value) {
        const pct = Math.round(value * 100);
        if (pct === 0)
            return "Center";
        return pct < 0 ? `${Math.abs(pct)}% L` : `${pct}% R`;
    }

    function _cardLabel(card) {
        const props = card?.properties ?? {};
        return (props["device.description"] || props["alsa.card_name"] || card?.name || "Audio card").trim();
    }

    function _sinkNameForStream(stream) {
        const sinkIndex = stream?.sinkInput?.sink;
        if (!Number.isInteger(sinkIndex))
            return "";
        return AudioCards.sinks.find(s => s.index === sinkIndex)?.name ?? "";
    }

    SettingsError { message: AudioCards.error }

    SettingsSection {
        title: "Output"

        SettingsRow {
            visible: Audio.sinks.length === 0
            label: "No output devices"
            divider: false
        }

        ColumnLayout {
            visible: Audio.sinks.length > 0
            Layout.fillWidth: true
            Layout.topMargin: root.metrics.rowPadY ?? 8
            Layout.bottomMargin: root.metrics.rowPadY ?? 8
            spacing: root.ccMetrics.listGap ?? 4

            Repeater {
                model: ScriptModel {
                    values: Audio.sinks
                }

                delegate: Rectangle {
                    id: sinkRow
                    required property var modelData
                    readonly property bool isCurrent: Audio.sink && modelData && Audio.sink.id === modelData.id
                    readonly property bool hovered: sinkMouse.containsMouse

                    Layout.fillWidth: true
                    implicitHeight: root.ccMetrics.rowHeight ?? 36
                    radius: Theme.radius.control ?? 8
                    color: isCurrent || hovered ? Theme.color.hover : "transparent"
                    border.width: activeFocus ? Theme.hairlineWidth : 0
                    border.color: Theme.color.text
                    opacity: root.controlsEnabled ? 1.0 : 0.45
                    activeFocusOnTab: root.controlsEnabled

                    Accessible.role: Accessible.RadioButton
                    Accessible.name: Audio.nodeLabel(sinkRow.modelData)
                    Accessible.checked: sinkRow.isCurrent
                    Accessible.onPressAction: if (root.controlsEnabled) Audio.setDefaultSink(sinkRow.modelData)

                    Keys.onSpacePressed: if (root.controlsEnabled && !event.isAutoRepeat) Audio.setDefaultSink(sinkRow.modelData)
                    Keys.onReturnPressed: if (root.controlsEnabled && !event.isAutoRepeat) Audio.setDefaultSink(sinkRow.modelData)
                    Keys.onEnterPressed: if (root.controlsEnabled && !event.isAutoRepeat) Audio.setDefaultSink(sinkRow.modelData)

                    Behavior on color {
                        ColorAnimation {
                            duration: Theme.motion.instant ?? 80
                        }
                    }

                    RowLayout {
                        anchors {
                            fill: parent
                            leftMargin: root.ccMetrics.rowPadX ?? 8
                            rightMargin: root.ccMetrics.rowPadX ?? 8
                        }
                        spacing: root.metrics.controlGap ?? 8

                        Icon {
                            name: Audio.nodeIcon(sinkRow.modelData)
                            size: Theme.iconSizes.control ?? 20
                            fill: sinkRow.isCurrent ? 1 : 0
                            color: sinkRow.isCurrent ? Theme.color.text : Theme.color.textSecondary
                        }

                        Text {
                            Layout.fillWidth: true
                            text: Audio.nodeLabel(sinkRow.modelData)
                            textFormat: Text.PlainText
                            color: sinkRow.isCurrent ? Theme.color.text : Theme.color.textSecondary
                            font.family: Theme.font.ui
                            font.pixelSize: Theme.fontSizes.ui.body ?? 13
                            elide: Text.ElideRight
                            renderType: Text.NativeRendering
                        }

                        LedDot {
                            active: sinkRow.isCurrent
                        }
                    }

                    MouseArea {
                        id: sinkMouse
                        anchors.fill: parent
                        enabled: root.controlsEnabled
                        hoverEnabled: true
                        cursorShape: root.controlsEnabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: Audio.setDefaultSink(sinkRow.modelData)
                    }
                }
            }
        }

        SettingsRow {
            label: "Volume"
            note: Audio.muted ? "Muted" : ""

            SettingsAction {
                text: Audio.muted ? "Unmute" : "Mute"
                enabled: root.controlsEnabled && Audio.ready
                onClicked: Audio.toggleMute()
            }

            SettingsSlider {
                label: "Output volume"
                enabled: root.controlsEnabled && Audio.ready
                value: Audio.volumePercent
                minimum: 0
                maximum: 100
                step: 5
                format: v => `${Math.round(v)}%`
                onCommitted: next => Audio.setVolume(next / 100, false)
            }
        }

        SettingsRow {
            visible: root.canBalance
            label: "Balance"

            SettingsSlider {
                label: "Output balance"
                enabled: root.controlsEnabled && !!root.currentPactlSink
                value: root._sinkBalance(root.currentPactlSink)
                minimum: -1
                maximum: 1
                step: 0.05
                format: v => root._formatBalance(v)
                error: AudioCards.error
                onCommitted: next => {
                    AudioCards.error = "";
                    if (root.currentPactlSink)
                        AudioCards.setBalance(root.currentPactlSink.name, next);
                }
            }
        }

        SettingsRow {
            visible: root.currentSinkPorts.length > 0
            label: "Port"

            SettingsChoice {
                label: "Output port"
                Layout.preferredWidth: (root.metrics.sliderWidth ?? 200) + (root.metrics.stepValueWidth ?? 56) + (root.metrics.controlGap ?? 8)
                enabled: root.controlsEnabled && !!root.currentPactlSink
                model: root.currentSinkPorts.map(p => ({ label: p.description, value: p.name }))
                selectedValue: root.currentPactlSink?.active_port ?? ""
                onSelected: portName => {
                    AudioCards.error = "";
                    if (root.currentPactlSink)
                        AudioCards.setPort("sink", root.currentPactlSink.name, portName);
                }
            }
        }

        SettingsRow {
            label: "Test speakers"
            note: "Plays left then right channel"

            SettingsAction {
                text: "Test left / right"
                enabled: root.controlsEnabled && Audio.ready
                onClicked: {
                    AudioCards.error = "";
                    AudioCards.testSound(Audio.sink);
                }
            }
        }
    }

    SettingsSection {
        title: "Input"

        SettingsRow {
            visible: Audio.sources.length === 0
            label: "No input devices"
            divider: false
        }

        ColumnLayout {
            visible: Audio.sources.length > 0
            Layout.fillWidth: true
            Layout.topMargin: root.metrics.rowPadY ?? 8
            Layout.bottomMargin: root.metrics.rowPadY ?? 8
            spacing: root.ccMetrics.listGap ?? 4

            Repeater {
                model: ScriptModel {
                    values: Audio.sources
                }

                delegate: Rectangle {
                    id: srcRow
                    required property var modelData
                    readonly property bool isCurrent: Audio.source && modelData && Audio.source.id === modelData.id
                    readonly property bool hovered: srcMouse.containsMouse

                    Layout.fillWidth: true
                    implicitHeight: root.ccMetrics.rowHeight ?? 36
                    radius: Theme.radius.control ?? 8
                    color: isCurrent || hovered ? Theme.color.hover : "transparent"
                    border.width: activeFocus ? Theme.hairlineWidth : 0
                    border.color: Theme.color.text
                    opacity: root.controlsEnabled ? 1.0 : 0.45
                    activeFocusOnTab: root.controlsEnabled

                    Accessible.role: Accessible.RadioButton
                    Accessible.name: Audio.nodeLabel(srcRow.modelData)
                    Accessible.checked: srcRow.isCurrent
                    Accessible.onPressAction: if (root.controlsEnabled) Audio.setDefaultSource(srcRow.modelData)

                    Keys.onSpacePressed: if (root.controlsEnabled && !event.isAutoRepeat) Audio.setDefaultSource(srcRow.modelData)
                    Keys.onReturnPressed: if (root.controlsEnabled && !event.isAutoRepeat) Audio.setDefaultSource(srcRow.modelData)
                    Keys.onEnterPressed: if (root.controlsEnabled && !event.isAutoRepeat) Audio.setDefaultSource(srcRow.modelData)

                    Behavior on color {
                        ColorAnimation {
                            duration: Theme.motion.instant ?? 80
                        }
                    }

                    RowLayout {
                        anchors {
                            fill: parent
                            leftMargin: root.ccMetrics.rowPadX ?? 8
                            rightMargin: root.ccMetrics.rowPadX ?? 8
                        }
                        spacing: root.metrics.controlGap ?? 8

                        Icon {
                            name: (srcRow.isCurrent && Audio.sourceReady && Audio.sourceMuted) ? "mic_off" : "mic"
                            size: Theme.iconSizes.control ?? 20
                            fill: srcRow.isCurrent ? 1 : 0
                            color: srcRow.isCurrent ? Theme.color.text : Theme.color.textSecondary
                        }

                        Text {
                            Layout.fillWidth: true
                            text: Audio.nodeLabel(srcRow.modelData)
                            textFormat: Text.PlainText
                            color: srcRow.isCurrent ? Theme.color.text : Theme.color.textSecondary
                            font.family: Theme.font.ui
                            font.pixelSize: Theme.fontSizes.ui.body ?? 13
                            elide: Text.ElideRight
                            renderType: Text.NativeRendering
                        }

                        LedDot {
                            active: srcRow.isCurrent
                        }
                    }

                    MouseArea {
                        id: srcMouse
                        anchors.fill: parent
                        enabled: root.controlsEnabled
                        hoverEnabled: true
                        cursorShape: root.controlsEnabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: Audio.setDefaultSource(srcRow.modelData)
                    }
                }
            }
        }

        SettingsRow {
            label: "Volume"
            note: Audio.sourceMuted ? "Muted" : ""

            SettingsAction {
                text: Audio.sourceMuted ? "Unmute" : "Mute"
                enabled: root.controlsEnabled && Audio.sourceReady
                onClicked: Audio.toggleSourceMute()
            }

            SettingsSlider {
                label: "Input volume"
                enabled: root.controlsEnabled && Audio.sourceReady
                value: Audio.sourceVolumePercent
                minimum: 0
                maximum: 100
                step: 5
                format: v => `${Math.round(v)}%`
                onCommitted: next => Audio.setSourceVolume(next / 100)
            }
        }

        SettingsRow {
            visible: root.currentSourcePorts.length > 0
            label: "Port"

            SettingsChoice {
                label: "Input port"
                Layout.preferredWidth: (root.metrics.sliderWidth ?? 200) + (root.metrics.stepValueWidth ?? 56) + (root.metrics.controlGap ?? 8)
                enabled: root.controlsEnabled && !!root.currentPactlSource
                model: root.currentSourcePorts.map(p => ({ label: p.description, value: p.name }))
                selectedValue: root.currentPactlSource?.active_port ?? ""
                onSelected: portName => {
                    AudioCards.error = "";
                    if (root.currentPactlSource)
                        AudioCards.setPort("source", root.currentPactlSource.name, portName);
                }
            }
        }

        SettingsRow {
            label: "Input level"

            Item {
                implicitWidth: root.metrics.sliderWidth ?? 200
                implicitHeight: root.metrics.sliderHitHeight ?? 28
                Accessible.role: Accessible.ProgressBar
                Accessible.name: "Microphone input level"
                Accessible.description: `${Math.round(root.micPeak * 100)}%`

                DotGrid {
                    anchors.centerIn: parent
                    cols: root.meterCols
                    rows: root.metrics.sliderRows ?? 2
                    pitch: root.meterPitch
                    dotSize: root.meterDotSize
                    round: false
                    revision: root.micLitCols + root.meterCols * 1000
                    lit: (x, y) => {
                        if (x >= root.micLitCols)
                            return 0;
                        return x === root.micLitCols - 1 ? 2 : 1;
                    }
                }
            }

            Text {
                Layout.minimumWidth: root.metrics.stepValueWidth ?? 56
                horizontalAlignment: Text.AlignRight
                text: `${Math.round(root.micPeak * 100)}%`
                textFormat: Text.PlainText
                color: Theme.color.textSecondary
                font.family: Theme.font.mono
                font.pixelSize: Theme.fontSizes.mono.body ?? 12
                font.features: ({ "tnum": 1 })
            }
        }
    }

    SettingsSection {
        visible: AudioCards.visibleCards.length > 0
        title: "Card profiles"

        Repeater {
            model: AudioCards.visibleCards

            delegate: SettingsRow {
                id: cardRow
                required property var modelData
                required property int index
                readonly property var profiles: AudioCards.profilesFor(modelData)

                label: root._cardLabel(modelData)
                divider: index > 0

                SettingsChoice {
                    label: cardRow.label + " profile"
                    Layout.preferredWidth: (root.metrics.sliderWidth ?? 200) + (root.metrics.stepValueWidth ?? 56) + (root.metrics.controlGap ?? 8)
                    enabled: root.controlsEnabled && cardRow.profiles.length > 0
                    model: cardRow.profiles.map(p => ({ label: p.description, value: p.name }))
                    selectedValue: cardRow.modelData?.active_profile ?? ""
                    onSelected: profileName => {
                        AudioCards.error = "";
                        AudioCards.setCardProfile(cardRow.modelData.name, profileName);
                    }
                }
            }
        }
    }

    SettingsSection {
        title: "Applications"

        SettingsRow {
            visible: AudioCards.streams.length === 0
            label: "No active audio streams"
            divider: false
        }

        Repeater {
            model: AudioCards.streams

            delegate: ColumnLayout {
                id: streamEntry
                required property var modelData
                required property int index
                readonly property real streamVol: {
                    const v = modelData?.node?.audio?.volume;
                    return (typeof v === "number" && !isNaN(v)) ? Math.max(0, Math.min(1, v)) : 0;
                }
                readonly property bool isMuted: !!(modelData?.node?.audio?.muted)
                readonly property string iconSrc: Audio.streamIconSource(modelData?.node)

                Layout.fillWidth: true
                spacing: 0

                HDivider {
                    Layout.fillWidth: true
                    visible: streamEntry.index > 0
                    color: Theme.color.divider
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: root.metrics.rowPadY ?? 8
                    Layout.bottomMargin: root.metrics.rowPadY ?? 8
                    spacing: root.metrics.controlGap ?? 8

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: root.metrics.controlGap ?? 8

                        IconImage {
                            visible: streamEntry.iconSrc.length > 0
                            implicitSize: Theme.iconSizes.bar ?? 18
                            source: streamEntry.iconSrc
                        }

                        Icon {
                            visible: streamEntry.iconSrc.length === 0
                            name: "graphic_eq"
                            size: Theme.iconSizes.bar ?? 18
                            color: Theme.color.textSecondary
                        }

                        Text {
                            Layout.fillWidth: true
                            text: streamEntry.modelData.label
                            textFormat: Text.PlainText
                            color: Theme.color.text
                            font.family: Theme.font.ui
                            font.pixelSize: Theme.fontSizes.ui.body ?? 13
                            elide: Text.ElideRight
                            renderType: Text.NativeRendering
                        }

                        SettingsAction {
                            text: streamEntry.isMuted ? "Unmute" : "Mute"
                            enabled: root.controlsEnabled && !!streamEntry.modelData.node
                            onClicked: Audio.toggleNodeMute(streamEntry.modelData.node)
                        }

                        SettingsSlider {
                            label: streamEntry.modelData.label + " volume"
                            enabled: root.controlsEnabled && !!streamEntry.modelData.node
                            value: Math.round(streamEntry.streamVol * 100)
                            minimum: 0
                            maximum: 100
                            step: 5
                            format: v => `${Math.round(v)}%`
                            onCommitted: next => Audio.setNodeVolume(streamEntry.modelData.node, next / 100)
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: root.metrics.controlGap ?? 8

                        Text {
                            Layout.fillWidth: true
                            text: streamEntry.modelData.movable ? "Play on" : "Play on (output switching unavailable)"
                            textFormat: Text.PlainText
                            color: Theme.color.textSecondary
                            font.family: Theme.font.ui
                            font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                            elide: Text.ElideRight
                        }

                        SettingsChoice {
                            label: streamEntry.modelData.label + " output"
                            Layout.preferredWidth: (root.metrics.sliderWidth ?? 200) + (root.metrics.stepValueWidth ?? 56) + (root.metrics.controlGap ?? 8)
                            enabled: root.controlsEnabled && streamEntry.modelData.movable && AudioCards.sinks.length > 0
                            model: AudioCards.sinks.map(s => ({ label: s.description || s.name, value: s.name }))
                            selectedValue: root._sinkNameForStream(streamEntry.modelData)
                            onSelected: sinkName => {
                                AudioCards.error = "";
                                AudioCards.moveStream(streamEntry.modelData, sinkName);
                            }
                        }
                    }
                }
            }
        }
    }
}
