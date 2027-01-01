import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Quickshell
import qs.services
import qs.modules

// Desktop Media / Now Playing widget (1x1, 2x1).
// EQ timer and progress bindings run strictly while playing and live.
WidgetCard {
    id: root

    property string size: "2x1"
    property bool live: false

    readonly property bool isWide: size === "2x1"
    readonly property var tok: Theme.component.desktopWidgets ?? ({})
    readonly property real pad: tok.pad ?? 14
    readonly property real innerGap: tok.innerGap ?? 8
    readonly property real tightGap: tok.tightGap ?? 4
    readonly property real artSize: isWide ? (tok.mediaArtSize ?? 52) : (tok.mediaArtSizeSmall ?? 44)
    readonly property real playBtnSize: isWide ? (tok.mediaPlaySizeWide ?? 30) : (tok.mediaPlaySize ?? 28)
    readonly property int eqCols: tok.mediaEqCols ?? 9
    readonly property int eqRows: tok.mediaEqRows ?? 5
    readonly property int eqMs: tok.mediaEqMs ?? 220
    readonly property int progressRows: tok.mediaProgressRows ?? 2

    readonly property bool hasPlayer: Media.hasPlayer
    readonly property bool isPlaying: Media.isPlaying
    property int eqPhase: 0

    function eqHeight(col, phase, playing) {
        const base = [2, 4, 3, 5, 4, 2, 5, 3, 2];
        if (!playing)
            return Math.min(2, base[col] ?? 2);
        return ((base[col] + phase + col) % 5) + 1;
    }

    function openPopup() {
        if (hasPlayer && ShellRegistry.mediaPopup)
            ShellRegistry.toggleOnly(ShellRegistry.mediaPopup);
    }

    Timer {
        interval: root.eqMs
        repeat: true
        running: root.live && root.isPlaying && root.hasPlayer
        onTriggered: root.eqPhase = (root.eqPhase + 1) % 5
    }

    onClicked: root.openPopup()

    ColumnLayout {
        anchors {
            fill: parent
            margins: root.pad
        }
        spacing: root.isWide ? 6 : 4

        // Top row: album art + (meta/EQ when wide) + play button
        RowLayout {
            Layout.fillWidth: true
            spacing: root.isWide ? 10 : root.innerGap

            Item {
                Layout.alignment: root.hasPlayer ? Qt.AlignVCenter : Qt.AlignTop
                width: root.artSize
                height: root.artSize

                Rectangle {
                    anchors.fill: parent
                    radius: root.isWide ? (Theme.radius.tile ?? 12) : 10
                    color: Theme.color.well
                    border.width: Theme.hairlineWidth
                    border.color: Theme.color.hairline

                    Icon {
                        anchors.centerIn: parent
                        name: "music_note"
                        size: root.isWide ? (Theme.iconSizes.page ?? 24) : (Theme.iconSizes.control ?? 20)
                        color: Theme.color.textMuted
                    }
                }

                Image {
                    id: artImg
                    anchors.fill: parent
                    source: root.hasPlayer ? Media.artUrl : ""
                    sourceSize: Qt.size(root.artSize * 2, root.artSize * 2)
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    smooth: true
                    mipmap: true
                    visible: false
                }

                Rectangle {
                    id: artMask
                    anchors.fill: parent
                    radius: root.isWide ? (Theme.radius.tile ?? 12) : 10
                    visible: false
                    layer.enabled: true
                }

                MultiEffect {
                    anchors.fill: parent
                    visible: artImg.status === Image.Ready
                    source: artImg
                    maskEnabled: true
                    maskSource: artMask
                }
            }

            ColumnLayout {
                visible: root.isWide
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                spacing: 2

                Text {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    maximumLineCount: 1
                    text: root.hasPlayer ? Media.title : "Nothing playing"
                    textFormat: Text.PlainText
                    color: root.hasPlayer ? Theme.color.text : Theme.color.textMuted
                    font.family: Theme.font.ui
                    font.pixelSize: Theme.fontSizes.ui.body ?? 13
                    font.weight: Font.DemiBold
                    lineHeight: 1.15
                    renderType: Text.NativeRendering
                }

                Text {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    maximumLineCount: 1
                    text: root.hasPlayer ? (Media.artist || Media.identity) : "No player"
                    textFormat: Text.PlainText
                    color: Theme.color.textSecondary
                    font.family: Theme.font.ui
                    font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                    lineHeight: 1.15
                    renderType: Text.NativeRendering
                }

                Equalizer {
                    Layout.topMargin: 2
                    cols: root.eqCols
                    rows: root.eqRows
                    pitch: Theme.dots.specs?.bar?.pitch ?? 4
                    dotSize: Theme.dots.specs?.bar?.size ?? 2
                    active: root.hasPlayer
                    playing: root.isPlaying
                    phase: root.eqPhase
                    fillColor: root.isPlaying ? Theme.color.accent : Theme.color.textMuted
                    heightFn: root.eqHeight
                }
            }

            Item {
                visible: !root.isWide
                Layout.fillWidth: true
            }

            Rectangle {
                Layout.alignment: root.isWide ? Qt.AlignVCenter : Qt.AlignTop
                width: root.playBtnSize
                height: root.playBtnSize
                radius: Theme.radius.pill ?? 999
                color: {
                    const hot = playMouse.containsMouse && root.hasPlayer && Media.canTogglePlaying;
                    if (root.isPlaying)
                        return hot ? Theme.color.accentHover : Theme.color.accent;
                    return hot ? Theme.color.hover : Theme.color.tile;
                }
                border.width: root.isPlaying ? 0 : Theme.hairlineWidth
                border.color: Theme.color.hairline
                opacity: root.hasPlayer && Media.canTogglePlaying ? 1.0 : 0.45

                Icon {
                    anchors.centerIn: parent
                    name: root.isPlaying ? "pause" : "play_arrow"
                    size: Theme.iconSizes.menu ?? 16
                    fill: 1
                    color: root.isPlaying ? Theme.color.textOnAccent : Theme.color.text
                }

                MouseArea {
                    id: playMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    enabled: root.hasPlayer && Media.canTogglePlaying
                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: Media.togglePlaying()
                }
            }
        }

        Item { Layout.fillHeight: true }

        // 1x1 Title + artist
        ColumnLayout {
            visible: !root.isWide
            Layout.fillWidth: true
            spacing: 2

            Text {
                Layout.fillWidth: true
                elide: Text.ElideRight
                maximumLineCount: 1
                text: root.hasPlayer ? Media.title : "No media"
                textFormat: Text.PlainText
                color: root.hasPlayer ? Theme.color.text : Theme.color.textMuted
                font.family: Theme.font.ui
                font.pixelSize: Theme.fontSizes.ui.body ?? 13
                font.weight: Font.Medium
                lineHeight: 1.15
                renderType: Text.NativeRendering
            }

            Text {
                Layout.fillWidth: true
                elide: Text.ElideRight
                maximumLineCount: 1
                text: root.hasPlayer ? (Media.artist || Media.identity) : "No player"
                textFormat: Text.PlainText
                color: Theme.color.textSecondary
                font.family: Theme.font.ui
                font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                lineHeight: 1.15
                renderType: Text.NativeRendering
            }
        }

        // Progress + optional elapsed/total times (2x1)
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 3

            RowLayout {
                visible: root.isWide && root.hasPlayer && Media.lengthSec > 0
                Layout.fillWidth: true

                Text {
                    id: posLabel
                    textFormat: Text.PlainText
                    color: Theme.color.textSecondary
                    font.family: Theme.font.mono
                    font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                    font.features: ({ "tnum": 1 })
                    lineHeight: 1.0
                    renderType: Text.NativeRendering
                    Component.onCompleted: text = Media.formatTime(Media.positionSec)
                    Binding on text {
                        when: root.live
                        value: Media.formatTime(Media.positionSec)
                        restoreMode: Binding.RestoreNone
                    }
                }

                Item { Layout.fillWidth: true }

                Text {
                    text: Media.formatTime(Media.lengthSec)
                    textFormat: Text.PlainText
                    color: Theme.color.textSecondary
                    font.family: Theme.font.mono
                    font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                    font.features: ({ "tnum": 1 })
                    lineHeight: 1.0
                    renderType: Text.NativeRendering
                }
            }

            Meter {
                id: mediaProgress
                Layout.fillWidth: true
                Layout.preferredWidth: 0
                implicitWidth: 0
                rows: root.progressRows
                pitch: Theme.dots.specs?.bar?.pitch ?? 4
                dotSize: Theme.dots.specs?.bar?.size ?? 2
                fillColor: root.isPlaying ? Theme.color.accent : Theme.color.textSecondary
                hasData: root.hasPlayer && Media.lengthSec > 0
                Component.onCompleted: value = root.hasPlayer && Media.lengthSec > 0 ? Math.max(0, Math.min(1, Media.progress)) : 0
                Binding on value {
                    when: root.live
                    value: root.hasPlayer && Media.lengthSec > 0 ? Math.max(0, Math.min(1, Media.progress)) : 0
                    restoreMode: Binding.RestoreNone
                }
            }
        }
    }
}
