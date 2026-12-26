import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Quickshell
import qs.services
import qs.modules

// Desktop Media / Now Playing widget (1x1, 2x1).
// EQ timer runs only while playing and live.
// Click on body opens MediaPopup; right-click passes through.
Rectangle {
    id: root

    property string size: "2x1"
    property bool live: false

    readonly property bool isWide: size === "2x1"
    readonly property var tok: Theme.component.desktopWidgets ?? ({})
    readonly property real pad: tok.pad ?? 14
    readonly property real innerGap: tok.innerGap ?? 8
    readonly property real tightGap: tok.tightGap ?? 4
    readonly property real artSize: tok.mediaArtSize ?? 52
    readonly property real playBtnSize: tok.mediaPlaySize ?? 28
    readonly property real skipBtnSize: tok.mediaSkipSize ?? 24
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

    radius: Theme.radius.outer ?? 20
    color: Theme.color.surface
    border.width: Theme.hairlineWidth
    border.color: Theme.color.hairline

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton
        cursorShape: root.hasPlayer ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: root.openPopup()
    }

    // 1x1 compact layout
    ColumnLayout {
        anchors {
            fill: parent
            margins: root.pad
        }
        visible: !root.isWide
        spacing: root.tightGap

        RowLayout {
            Layout.fillWidth: true
            spacing: root.tightGap

            Item {
                width: root.artSize
                height: root.artSize

                Rectangle {
                    anchors.fill: parent
                    radius: Theme.radius.tile ?? 12
                    color: Theme.color.well
                    border.width: Theme.hairlineWidth
                    border.color: Theme.color.hairline

                    Icon {
                        anchors.centerIn: parent
                        visible: artImgCompact.status !== Image.Ready
                        name: "music_note"
                        size: Theme.iconSizes.control ?? 20
                        color: Theme.color.textMuted
                    }
                }

                Image {
                    id: artImgCompact
                    anchors.fill: parent
                    source: root.hasPlayer ? Media.artUrl : ""
                    sourceSize: Qt.size(Math.ceil(width * (Screen.devicePixelRatio || 1)),
                        Math.ceil(height * (Screen.devicePixelRatio || 1)))
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    smooth: true
                    mipmap: true
                    visible: false
                }

                Rectangle {
                    id: artMaskCompact
                    anchors.fill: parent
                    radius: Theme.radius.tile ?? 12
                    visible: false
                    layer.enabled: true
                }

                MultiEffect {
                    anchors.fill: parent
                    visible: artImgCompact.status === Image.Ready
                    source: artImgCompact
                    maskEnabled: true
                    maskSource: artMaskCompact
                }
            }

            Item { Layout.fillWidth: true }

            Rectangle {
                Layout.alignment: Qt.AlignBottom
                width: root.playBtnSize
                height: root.playBtnSize
                radius: width / 2
                color: {
                    const hot = playMouseCompact.containsMouse && playMouseCompact.enabled;
                    if (root.isPlaying)
                        return hot ? Qt.lighter(Theme.color.accent, 1.1) : Theme.color.accent;
                    return hot ? Theme.color.hover : Theme.color.tile;
                }
                border.width: root.isPlaying ? 0 : Theme.hairlineWidth
                border.color: Theme.color.hairline
                opacity: root.hasPlayer ? 1.0 : 0.45

                Icon {
                    anchors.centerIn: parent
                    name: root.isPlaying ? "pause" : "play_arrow"
                    size: Theme.iconSizes.menu ?? 16
                    color: root.isPlaying ? Theme.color.textOnAccent : Theme.color.text
                }

                MouseArea {
                    id: playMouseCompact
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton
                    hoverEnabled: true
                    enabled: root.hasPlayer && Media.canTogglePlaying
                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: Media.togglePlaying()
                }
            }
        }

        Item { Layout.fillHeight: true }

        Text {
            Layout.fillWidth: true
            elide: Text.ElideRight
            maximumLineCount: 1
            text: root.hasPlayer ? Media.title : "Nothing playing"
            textFormat: Text.PlainText
            color: root.hasPlayer ? Theme.color.text : Theme.color.textMuted
            font.family: Theme.font.ui
            font.pixelSize: Theme.fontSizes.ui.menu ?? 12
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
            renderType: Text.NativeRendering
        }
    }

    // 2x1 wide layout
    ColumnLayout {
        anchors {
            fill: parent
            margins: root.pad
        }
        visible: root.isWide
        spacing: root.innerGap

        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: root.innerGap

            // Album art
            Item {
                Layout.alignment: Qt.AlignVCenter
                width: root.artSize
                height: root.artSize

                Rectangle {
                    anchors.fill: parent
                    radius: Theme.radius.tile ?? 12
                    color: Theme.color.well
                    border.width: Theme.hairlineWidth
                    border.color: Theme.color.hairline

                    Icon {
                        anchors.centerIn: parent
                        visible: artImgWide.status !== Image.Ready
                        name: "music_note"
                        size: Theme.iconSizes.control ?? 20
                        color: Theme.color.textMuted
                    }
                }

                Image {
                    id: artImgWide
                    anchors.fill: parent
                    source: root.hasPlayer ? Media.artUrl : ""
                    sourceSize: Qt.size(Math.ceil(width * (Screen.devicePixelRatio || 1)),
                        Math.ceil(height * (Screen.devicePixelRatio || 1)))
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    smooth: true
                    mipmap: true
                    visible: false
                }

                Rectangle {
                    id: artMaskWide
                    anchors.fill: parent
                    radius: Theme.radius.tile ?? 12
                    visible: false
                    layer.enabled: true
                }

                MultiEffect {
                    anchors.fill: parent
                    visible: artImgWide.status === Image.Ready
                    source: artImgWide
                    maskEnabled: true
                    maskSource: artMaskWide
                }
            }

            // Track info + EQ + transport
            ColumnLayout {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                Layout.fillHeight: true
                spacing: root.tightGap

                Text {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    maximumLineCount: 1
                    text: root.hasPlayer ? Media.title : "Nothing playing"
                    textFormat: Text.PlainText
                    color: root.hasPlayer ? Theme.color.text : Theme.color.textMuted
                    font.family: Theme.font.ui
                    font.pixelSize: Theme.fontSizes.ui.body ?? 13
                    renderType: Text.NativeRendering
                }

                Text {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    maximumLineCount: 1
                    text: root.hasPlayer ? (Media.artist || Media.identity) : "Open a media player"
                    textFormat: Text.PlainText
                    color: Theme.color.textSecondary
                    font.family: Theme.font.ui
                    font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                    renderType: Text.NativeRendering
                }

                Item { Layout.fillHeight: true }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: root.tightGap

                    DotGrid {
                        cols: root.eqCols
                        rows: root.eqRows
                        pitch: Theme.dots.specs?.bar?.pitch ?? 4
                        dotSize: Theme.dots.specs?.bar?.size ?? 2
                        round: false
                        revision: root.isPlaying ? (root.eqPhase + 1) : 0
                        accentColor: root.isPlaying ? Theme.color.accent : Theme.color.textMuted
                        lit: (x, y) => {
                            if (!root.hasPlayer)
                                return 0;
                            const h = root.eqHeight(x, root.eqPhase, root.isPlaying);
                            return (root.eqRows - y) <= h ? 1 : 0;
                        }
                    }

                    Item { Layout.fillWidth: true }

                    // Prev
                    Rectangle {
                        width: root.skipBtnSize
                        height: root.skipBtnSize
                        radius: Theme.radius.control ?? 8
                        color: (prevMouse.containsMouse && prevMouse.enabled) ? Theme.color.hover : "transparent"
                        opacity: (root.hasPlayer && Media.canGoPrevious) ? 1.0 : 0.4

                        Icon {
                            anchors.centerIn: parent
                            name: "skip_previous"
                            size: Theme.iconSizes.menu ?? 16
                            color: Theme.color.text
                        }

                        MouseArea {
                            id: prevMouse
                            anchors.fill: parent
                            acceptedButtons: Qt.LeftButton
                            hoverEnabled: true
                            enabled: root.hasPlayer && Media.canGoPrevious
                            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: Media.previous()
                        }
                    }

                    // Play / Pause
                    Rectangle {
                        width: root.playBtnSize
                        height: root.playBtnSize
                        radius: width / 2
                        color: {
                            const hot = playMouseWide.containsMouse && playMouseWide.enabled;
                            if (root.isPlaying)
                                return hot ? Qt.lighter(Theme.color.accent, 1.1) : Theme.color.accent;
                            return hot ? Theme.color.hover : Theme.color.tile;
                        }
                        border.width: root.isPlaying ? 0 : Theme.hairlineWidth
                        border.color: Theme.color.hairline
                        opacity: root.hasPlayer ? 1.0 : 0.45

                        Icon {
                            anchors.centerIn: parent
                            name: root.isPlaying ? "pause" : "play_arrow"
                            size: Theme.iconSizes.menu ?? 16
                            color: root.isPlaying ? Theme.color.textOnAccent : Theme.color.text
                        }

                        MouseArea {
                            id: playMouseWide
                            anchors.fill: parent
                            acceptedButtons: Qt.LeftButton
                            hoverEnabled: true
                            enabled: root.hasPlayer && Media.canTogglePlaying
                            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: Media.togglePlaying()
                        }
                    }

                    // Next
                    Rectangle {
                        width: root.skipBtnSize
                        height: root.skipBtnSize
                        radius: Theme.radius.control ?? 8
                        color: (nextMouse.containsMouse && nextMouse.enabled) ? Theme.color.hover : "transparent"
                        opacity: (root.hasPlayer && Media.canGoNext) ? 1.0 : 0.4

                        Icon {
                            anchors.centerIn: parent
                            name: "skip_next"
                            size: Theme.iconSizes.menu ?? 16
                            color: Theme.color.text
                        }

                        MouseArea {
                            id: nextMouse
                            anchors.fill: parent
                            acceptedButtons: Qt.LeftButton
                            hoverEnabled: true
                            enabled: root.hasPlayer && Media.canGoNext
                            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: Media.next()
                        }
                    }
                }
            }
        }

        // Bottom dot progress bar (holds revision while not live; paints once at start)
        DotGrid {
            id: mediaProgress
            Layout.fillWidth: true
            Layout.preferredWidth: 0
            implicitWidth: 0
            cols: Math.max(1, Math.floor(width / pitch))
            rows: root.progressRows
            pitch: Theme.dots.specs?.bar?.pitch ?? 4
            dotSize: Theme.dots.specs?.bar?.size ?? 2
            round: false
            accentColor: root.isPlaying ? Theme.color.accent : Theme.color.textSecondary
            Component.onCompleted: revision = root.hasPlayer ? Math.round(Media.progress * 1000) : 0
            Binding on revision {
                when: root.live
                value: root.hasPlayer ? Math.round(Media.progress * 1000) : 0
                restoreMode: Binding.RestoreNone
            }
            lit: (x, y) => {
                if (!root.hasPlayer || Media.lengthSec <= 0)
                    return 0;
                const filled = Math.round(Media.progress * cols);
                return x < filled ? 1 : 0;
            }
        }
    }
}
