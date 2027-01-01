import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import qs.services

// Sound drill-in page matching 03-sound.html (output/input pickers, volumes/mute, per-app streams).
ColumnLayout {
    id: root

    signal back()

    spacing: Theme.component.controlCenter?.gap ?? 12

    PageHeader {
        Layout.fillWidth: true
        title: "Sound"
        onBackClicked: root.back()

        Rectangle {
            readonly property bool hovered: headerMuteMouse.containsMouse
            implicitHeight: 24
            implicitWidth: headerMuteRow.implicitWidth + 12
            radius: Theme.radius.control ?? 8
            color: hovered ? Theme.color.hover : "transparent"

            RowLayout {
                id: headerMuteRow
                anchors.centerIn: parent
                spacing: 6

                Icon {
                    name: Audio.muted ? "volume_off" : "volume_up"
                    size: Theme.iconSizes.menu ?? 16
                    color: Audio.muted ? Theme.color.error : Theme.color.textSecondary
                }

                Text {
                    text: Audio.muted ? "MUTE" : `${Audio.volumePercent}%`
                    textFormat: Text.PlainText
                    color: Audio.muted ? Theme.color.errorText : Theme.color.textSecondary
                    font.family: Theme.font.mono
                    font.pixelSize: Theme.fontSizes.mono.body ?? 12
                    font.features: ({ "tnum": 1 })
                    lineHeight: 1.0
                    renderType: Text.NativeRendering
                }
            }

            MouseArea {
                id: headerMuteMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: Audio.toggleMute()
            }
        }
    }

    HDivider {}

    // Output section
    ColumnLayout {
        Layout.fillWidth: true
        spacing: Theme.component.controlCenter?.listGap ?? 4

        Text {
            Layout.leftMargin: 2
            Layout.bottomMargin: 2
            text: "OUTPUT"
            textFormat: Text.PlainText
            color: Theme.color.textMuted
            font.family: Theme.font.mono
            font.pixelSize: Theme.fontSizes.mono.caption ?? 10
            font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
            lineHeight: 1.0
            renderType: Text.NativeRendering
        }

        Repeater {
            model: ScriptModel {
                values: Audio.sinks
            }

            Rectangle {
                id: sinkRow
                required property var modelData
                readonly property bool isCurrent: Audio.sink && modelData && Audio.sink.id === modelData.id
                readonly property bool hovered: sinkMouse.containsMouse

                Layout.fillWidth: true
                implicitHeight: Theme.component.controlCenter?.rowHeight ?? 36
                radius: Theme.radius.control ?? 8
                color: isCurrent ? Theme.color.hover : (hovered ? Theme.color.hover : "transparent")

                Behavior on color {
                    ColorAnimation {
                        duration: Theme.motion.instant ?? 80
                    }
                }

                RowLayout {
                    anchors {
                        fill: parent
                        leftMargin: Theme.component.controlCenter?.rowPadX ?? 8
                        rightMargin: Theme.component.controlCenter?.rowPadX ?? 8
                    }
                    spacing: 10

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
                        lineHeight: 1.2
                        renderType: Text.NativeRendering
                    }

                    LedDot {
                        active: sinkRow.isCurrent
                    }
                }

                MouseArea {
                    id: sinkMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: Audio.setDefaultSink(sinkRow.modelData)
                }
            }
        }

        ValueSlider {
            Layout.fillWidth: true
            Layout.topMargin: 4
            rows: Theme.component.controlCenter?.sliderRowsSecondary ?? 2
            value: Audio.volume
            muted: Audio.muted
            enabled: Audio.ready
            onMoved: v => Audio.setVolume(v, false)
        }
    }

    HDivider {}

    // Input section
    ColumnLayout {
        Layout.fillWidth: true
        spacing: Theme.component.controlCenter?.listGap ?? 4

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 2
            Layout.rightMargin: 2
            Layout.bottomMargin: 2

            Text {
                Layout.fillWidth: true
                text: "INPUT"
                textFormat: Text.PlainText
                color: Theme.color.textMuted
                font.family: Theme.font.mono
                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                lineHeight: 1.0
                renderType: Text.NativeRendering
            }

            Text {
                visible: Audio.sourceReady
                text: Audio.sourceMuted ? "MUTE" : `${Audio.sourceVolumePercent}%`
                textFormat: Text.PlainText
                color: Audio.sourceMuted ? Theme.color.errorText : Theme.color.textSecondary
                font.family: Theme.font.mono
                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                font.features: ({ "tnum": 1 })
                lineHeight: 1.0
                renderType: Text.NativeRendering

                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -4
                    cursorShape: Qt.PointingHandCursor
                    onClicked: Audio.toggleSourceMute()
                }
            }
        }

        Repeater {
            model: ScriptModel {
                values: Audio.sources
            }

            Rectangle {
                id: srcRow
                required property var modelData
                readonly property bool isCurrent: Audio.source && modelData && Audio.source.id === modelData.id
                readonly property bool hovered: srcMouse.containsMouse

                Layout.fillWidth: true
                implicitHeight: Theme.component.controlCenter?.rowHeight ?? 36
                radius: Theme.radius.control ?? 8
                color: isCurrent ? Theme.color.hover : (hovered ? Theme.color.hover : "transparent")

                Behavior on color {
                    ColorAnimation {
                        duration: Theme.motion.instant ?? 80
                    }
                }

                RowLayout {
                    anchors {
                        fill: parent
                        leftMargin: Theme.component.controlCenter?.rowPadX ?? 8
                        rightMargin: Theme.component.controlCenter?.rowPadX ?? 8
                    }
                    spacing: 10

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
                        lineHeight: 1.2
                        renderType: Text.NativeRendering
                    }

                    LedDot {
                        active: srcRow.isCurrent
                    }
                }

                MouseArea {
                    id: srcMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: Audio.setDefaultSource(srcRow.modelData)
                }
            }
        }

        ValueSlider {
            visible: Audio.sourceReady
            Layout.fillWidth: true
            Layout.topMargin: 4
            rows: Theme.component.controlCenter?.sliderRowsSecondary ?? 2
            value: Audio.sourceVolume
            muted: Audio.sourceMuted
            enabled: Audio.sourceReady
            onMoved: v => Audio.setSourceVolume(v)
        }
    }

    HDivider {}

    // Applications section
    ColumnLayout {
        Layout.fillWidth: true
        spacing: 8

        Text {
            Layout.leftMargin: 2
            text: "APPLICATIONS"
            textFormat: Text.PlainText
            color: Theme.color.textMuted
            font.family: Theme.font.mono
            font.pixelSize: Theme.fontSizes.mono.caption ?? 10
            font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
            lineHeight: 1.0
            renderType: Text.NativeRendering
        }

        Text {
            visible: Audio.streams.length === 0
            Layout.leftMargin: 2
            text: "No active audio streams"
            textFormat: Text.PlainText
            color: Theme.color.textMuted
            font.family: Theme.font.ui
            font.pixelSize: Theme.fontSizes.ui.caption ?? 11
            renderType: Text.NativeRendering
        }

        Repeater {
            model: ScriptModel {
                values: Audio.streams
            }

            ColumnLayout {
                id: streamItem
                required property var modelData
                readonly property real vol: {
                    const v = modelData?.audio?.volume;
                    return (typeof v === "number" && !isNaN(v)) ? Math.max(0, Math.min(1.0, v)) : 0;
                }
                readonly property bool isMuted: !!(modelData?.audio?.muted)
                readonly property string iconSrc: Audio.streamIconSource(modelData)

                Layout.fillWidth: true
                spacing: 6

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    IconImage {
                        visible: streamItem.iconSrc.length > 0
                        implicitSize: Theme.iconSizes.bar ?? 18
                        source: streamItem.iconSrc
                    }

                    Icon {
                        visible: streamItem.iconSrc.length === 0
                        name: "graphic_eq"
                        size: Theme.iconSizes.bar ?? 18
                        color: Theme.color.textSecondary
                    }

                    Text {
                        Layout.fillWidth: true
                        text: Audio.streamLabel(streamItem.modelData)
                        textFormat: Text.PlainText
                        color: Theme.color.text
                        font.family: Theme.font.ui
                        font.pixelSize: Theme.fontSizes.ui.body ?? 13
                        elide: Text.ElideRight
                        lineHeight: 1.2
                        renderType: Text.NativeRendering
                    }

                    Text {
                        text: streamItem.isMuted ? "MUTE" : `${Math.round(streamItem.vol * 100)}%`
                        textFormat: Text.PlainText
                        color: streamItem.isMuted ? Theme.color.errorText : Theme.color.text
                        font.family: Theme.font.mono
                        font.pixelSize: Theme.fontSizes.mono.body ?? 12
                        font.features: ({ "tnum": 1 })
                        lineHeight: 1.0
                        renderType: Text.NativeRendering

                        MouseArea {
                            anchors.fill: parent
                            anchors.margins: -4
                            cursorShape: Qt.PointingHandCursor
                            onClicked: Audio.toggleNodeMute(streamItem.modelData)
                        }
                    }
                }

                ValueSlider {
                    Layout.fillWidth: true
                    rows: Theme.component.controlCenter?.sliderRowsSecondary ?? 2
                    value: streamItem.vol
                    muted: streamItem.isMuted
                    onMoved: v => Audio.setNodeVolume(streamItem.modelData, v)
                }
            }
        }
    }
}
