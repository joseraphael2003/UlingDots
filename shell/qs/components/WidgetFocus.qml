import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules

// Desktop Focus Timer widget (1x1, 2x1).
// 1x1: phase + pips (hidden at 125%), countdown, 2-row Meter, Start/Pause + Reset.
// 2x1: phase · round + ENDS time, countdown + Start/Pause + Reset, 3-row Meter.
WidgetCard {
    id: root

    property string size: "2x1"
    property bool live: false

    readonly property bool isWide: size === "2x1"
    readonly property bool compact: Theme.textScale >= 1.2
    readonly property var tok: Theme.component.desktopWidgets ?? ({})
    readonly property real pad: tok.pad ?? 14
    readonly property real innerGap: tok.innerGap ?? 8
    readonly property real tightGap: tok.tightGap ?? 4
    readonly property real btnHeight: tok.focusBtnHeight ?? 24
    readonly property real heroSize: isWide
        ? (compact ? (tok.focusHeroWideCompact ?? 30) : (tok.focusHeroWide ?? 34))
        : (compact ? (tok.focusHeroSmallCompact ?? 24) : (tok.focusHeroSmall ?? 26))
    readonly property int meterRows: isWide ? (tok.focusMeterRowsWide ?? 3) : (tok.focusMeterRowsSmall ?? 2)

    readonly property bool hasError: Timers.loadError.length > 0
    readonly property bool controlsEnabled: Timers.ready && !hasError
    readonly property string phaseText: root.hasError ? "ERROR"
        : (!Timers.ready ? "LOADING" : Timers.phaseLabel.toUpperCase())

    function openPopup() {
        if (ShellRegistry.clockPopup)
            ShellRegistry.clockPopup.activeTab = "focus";
        ShellRegistry.toggleFromIsland("clockPopup", root.Window.window?.screen ?? null);
    }

    onClicked: root.openPopup()

    ColumnLayout {
        anchors {
            fill: parent
            margins: root.pad
        }
        spacing: root.isWide ? 6 : 5

        // Header
        WidgetHeader {
            title: root.isWide
                ? (root.hasError || !Timers.ready
                    ? `FOCUS · ${root.phaseText}`
                    : `${root.phaseText} · ROUND ${Timers.round}/${Timers.roundsPerCycle}${Timers.paused ? " · PAUSED" : ""}`)
                : root.phaseText
            titleColor: root.hasError ? Theme.color.errorText : Theme.color.textMuted
            statusIcon: root.hasError ? "error" : ""
            statusColor: Theme.color.error
            meta: root.isWide && !root.hasError && Timers.ready && Timers.running && Timers.endsAtLabel.length > 0
                ? `ENDS ${Timers.endsAtLabel}`
                : ""

            Repeater {
                model: (!root.isWide && !root.compact && !root.hasError && Timers.ready) ? Timers.roundsPerCycle : 0

                LedDot {
                    required property int index
                    active: index + 1 <= Timers.round
                    activeColor: (index + 1 === Timers.round && Timers.running)
                        ? Theme.color.accent
                        : Theme.color.textSecondary
                }
            }
        }

        Item { Layout.fillHeight: true }

        // 1x1 Countdown
        Text {
            visible: !root.isWide && !root.hasError && Timers.ready
            Layout.alignment: Qt.AlignHCenter
            text: Timers.countdown
            textFormat: Text.PlainText
            color: Timers.paused ? Theme.color.textSecondary : Theme.color.text
            font.family: Theme.numeralFamily
            font.pixelSize: root.heroSize
            font.weight: Theme.numeralWeight(root.heroSize)
            font.features: ({ "tnum": 1 })
            lineHeight: 0.95
            renderType: Text.NativeRendering
        }

        // 2x1 Countdown + inline controls
        RowLayout {
            visible: root.isWide
            Layout.fillWidth: true
            spacing: root.innerGap

            Text {
                visible: !root.hasError && Timers.ready
                Layout.alignment: Qt.AlignVCenter
                text: Timers.countdown
                textFormat: Text.PlainText
                color: Timers.paused ? Theme.color.textSecondary : Theme.color.text
                font.family: Theme.numeralFamily
                font.pixelSize: root.heroSize
                font.weight: Theme.numeralWeight(root.heroSize)
                font.features: ({ "tnum": 1 })
                lineHeight: 0.95
                renderType: Text.NativeRendering
            }

            Text {
                visible: root.hasError || !Timers.ready
                Layout.fillWidth: true
                elide: Text.ElideRight
                text: root.hasError ? "Timer unavailable" : "Loading timers"
                textFormat: Text.PlainText
                color: root.hasError ? Theme.color.errorText : Theme.color.textMuted
                font.family: Theme.font.ui
                font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                renderType: Text.NativeRendering
            }

            Item { Layout.fillWidth: true }

            PillButton {
                buttonHeight: root.btnHeight
                text: Timers.running ? "Pause" : (Timers.paused ? "Resume" : "Start")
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

        Text {
            visible: !root.isWide && (root.hasError || !Timers.ready)
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            text: root.hasError ? "Unavailable" : "Loading"
            textFormat: Text.PlainText
            color: root.hasError ? Theme.color.errorText : Theme.color.textMuted
            font.family: Theme.font.ui
            font.pixelSize: Theme.fontSizes.ui.caption ?? 11
            renderType: Text.NativeRendering
        }

        Item { Layout.fillHeight: true }

        // Progress meter (holds value while not live; updates once at start)
        Meter {
            id: focusProgress
            Layout.fillWidth: true
            Layout.preferredWidth: 0
            implicitWidth: 0
            rows: root.meterRows
            pitch: Theme.dots.specs?.bar?.pitch ?? 4
            dotSize: Theme.dots.specs?.bar?.size ?? 2
            fillColor: Timers.running ? Theme.color.accent : Theme.color.textSecondary
            hasData: Timers.active
            Component.onCompleted: value = Timers.active ? Math.max(0, Math.min(1, Timers.progress)) : 0
            Binding on value {
                when: root.live
                value: Timers.active ? Math.max(0, Math.min(1, Timers.progress)) : 0
                restoreMode: Binding.RestoreNone
            }
        }

        // 1x1 Bottom buttons
        RowLayout {
            visible: !root.isWide
            Layout.fillWidth: true
            spacing: root.tightGap

            PillButton {
                Layout.fillWidth: true
                buttonHeight: root.btnHeight
                text: Timers.running ? "Pause" : (Timers.paused ? "Resume" : "Start")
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
}
