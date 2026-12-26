import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules

// Desktop Focus Timer widget (1x1, 2x1).
// Uses Timers service directly; respects Timers.ready and Timers.loadError.
// Click on body opens ClockPopup on the Focus tab; right-click passes through.
Rectangle {
    id: root

    property string size: "2x1"
    property bool live: false

    readonly property bool isWide: size === "2x1"
    readonly property var tok: Theme.component.desktopWidgets ?? ({})
    readonly property real pad: tok.pad ?? 14
    readonly property real innerGap: tok.innerGap ?? 8
    readonly property real tightGap: tok.tightGap ?? 4
    readonly property real pipGap: tok.focusPipGap ?? 5
    readonly property real btnHeight: tok.focusBtnHeight ?? 24
    readonly property int progressRows: tok.mediaProgressRows ?? 2

    readonly property bool hasError: Timers.loadError.length > 0
    readonly property bool controlsEnabled: Timers.ready && !hasError

    function openPopup() {
        if (ShellRegistry.clockPopup)
            ShellRegistry.clockPopup.activeTab = "focus";
        ShellRegistry.toggleFromIsland("clockPopup", root.Window.window?.screen ?? null);
    }

    radius: Theme.radius.outer ?? 20
    color: Theme.color.surface
    border.width: Theme.hairlineWidth
    border.color: Theme.color.hairline

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton
        cursorShape: Qt.PointingHandCursor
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

            Icon {
                visible: root.hasError
                name: "error"
                size: root.tok.smallIconSize ?? 14
                color: Theme.color.error
            }

            Text {
                Layout.fillWidth: true
                elide: Text.ElideRight
                text: root.hasError ? "ERROR" : (!Timers.ready ? "LOADING" : Timers.phaseLabel.toUpperCase())
                textFormat: Text.PlainText
                color: root.hasError ? Theme.color.error : Theme.color.textMuted
                font.family: Theme.font.mono
                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                renderType: Text.NativeRendering
            }
        }

        Item { Layout.fillHeight: true }

        Text {
            Layout.alignment: Qt.AlignHCenter
            visible: !root.hasError && Timers.ready
            text: Timers.countdown
            textFormat: Text.PlainText
            color: Timers.running ? Theme.color.text : (Timers.paused ? Theme.color.textSecondary : Theme.color.text)
            font.family: Theme.font.display
            font.pixelSize: Math.round((Theme.fontSizes.display.tile ?? 32) * 0.9)
            font.features: ({ "tnum": 1 })
            lineHeight: 0.9
            renderType: Text.NativeRendering
        }

        Text {
            Layout.fillWidth: true
            visible: root.hasError || !Timers.ready
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            text: root.hasError ? "Alarms error" : "Loading..."
            textFormat: Text.PlainText
            color: root.hasError ? Theme.color.textSecondary : Theme.color.textMuted
            font.family: Theme.font.ui
            font.pixelSize: Theme.fontSizes.ui.caption ?? 11
            renderType: Text.NativeRendering
        }

        RowLayout {
            Layout.alignment: Qt.AlignHCenter
            visible: !root.hasError && Timers.ready
            spacing: root.pipGap

            Repeater {
                model: Timers.roundsPerCycle
                delegate: LedDot {
                    required property int index
                    active: index + 1 <= Timers.round
                    activeColor: (index + 1 === Timers.round && Timers.running)
                        ? Theme.color.accent
                        : Theme.color.textSecondary
                }
            }
        }

        Item { Layout.fillHeight: true }

        RowLayout {
            Layout.fillWidth: true
            spacing: root.tightGap

            PillButton {
                Layout.fillWidth: true
                buttonHeight: root.btnHeight
                padX: root.tightGap * 2
                text: Timers.running ? "Pause" : "Start"
                variant: Timers.running ? "primary" : "default"
                enabled: root.controlsEnabled
                onClicked: Timers.running ? Timers.pause() : Timers.start()
            }

            PillButton {
                buttonHeight: root.btnHeight
                iconName: "restart_alt"
                variant: "ghost"
                Accessible.name: "Reset"
                enabled: root.controlsEnabled && (Timers.active || Timers.phase !== "work" || Timers.round !== 1)
                onClicked: Timers.reset()
            }
        }
    }

    // 2x1 wide layout
    ColumnLayout {
        anchors {
            fill: parent
            margins: root.pad
        }
        visible: root.isWide
        spacing: root.tightGap

        RowLayout {
            Layout.fillWidth: true
            spacing: root.innerGap

            RowLayout {
                Layout.fillWidth: true
                spacing: root.tightGap

                Icon {
                    visible: root.hasError
                    name: "error"
                    size: root.tok.smallIconSize ?? 14
                    color: Theme.color.error
                }

                Text {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: root.hasError ? "FOCUS · ERROR"
                        : (!Timers.ready ? "FOCUS · LOADING"
                            : (Timers.phaseLabel.toUpperCase() + (Timers.paused ? " · PAUSED" : "")))
                    textFormat: Text.PlainText
                    color: root.hasError ? Theme.color.error : Theme.color.textMuted
                    font.family: Theme.font.mono
                    font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                    font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                    renderType: Text.NativeRendering
                }
            }

            RowLayout {
                visible: !root.hasError && Timers.ready
                spacing: root.pipGap

                Repeater {
                    model: Timers.roundsPerCycle
                    delegate: LedDot {
                        required property int index
                        active: index + 1 <= Timers.round
                        activeColor: (index + 1 === Timers.round && Timers.running)
                            ? Theme.color.accent
                            : Theme.color.textSecondary
                    }
                }
            }
        }

        // Countdown + inline controls
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: root.innerGap

            Text {
                Layout.alignment: Qt.AlignVCenter
                visible: !root.hasError && Timers.ready
                text: Timers.countdown
                textFormat: Text.PlainText
                color: Timers.paused ? Theme.color.textSecondary : Theme.color.text
                font.family: Theme.font.display
                font.pixelSize: Theme.fontSizes.display.tile ?? 32
                font.features: ({ "tnum": 1 })
                lineHeight: 0.9
                renderType: Text.NativeRendering
            }

            Text {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
                visible: root.hasError || !Timers.ready
                elide: Text.ElideRight
                text: root.hasError ? Timers.loadError : "Loading timers..."
                textFormat: Text.PlainText
                color: root.hasError ? Theme.color.textSecondary : Theme.color.textMuted
                font.family: Theme.font.ui
                font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                renderType: Text.NativeRendering
            }

            Item { Layout.fillWidth: true; visible: !root.hasError && Timers.ready }

            PillButton {
                buttonHeight: root.btnHeight
                text: Timers.running ? "Pause" : "Start"
                variant: Timers.running ? "primary" : "default"
                enabled: root.controlsEnabled
                onClicked: Timers.running ? Timers.pause() : Timers.start()
            }

            PillButton {
                buttonHeight: root.btnHeight
                iconName: "restart_alt"
                variant: "ghost"
                Accessible.name: "Reset"
                enabled: root.controlsEnabled && (Timers.active || Timers.phase !== "work" || Timers.round !== 1)
                onClicked: Timers.reset()
            }
        }

        // Dot progress bar (holds revision while not live; paints once at start)
        DotGrid {
            id: focusProgress
            Layout.fillWidth: true
            Layout.preferredWidth: 0
            implicitWidth: 0
            cols: Math.max(1, Math.floor(width / pitch))
            rows: root.progressRows
            pitch: Theme.dots.specs?.bar?.pitch ?? 4
            dotSize: Theme.dots.specs?.bar?.size ?? 2
            round: false
            accentColor: Timers.running ? Theme.color.accent : Theme.color.textSecondary
            Component.onCompleted: revision = Timers.remainingSeconds
            Binding on revision {
                when: root.live
                value: Timers.remainingSeconds
                restoreMode: Binding.RestoreNone
            }
            lit: (x, y) => {
                if (!Timers.active)
                    return 0;
                const filled = Math.round(Timers.progress * cols);
                return x < filled ? 1 : 0;
            }
        }
    }
}
