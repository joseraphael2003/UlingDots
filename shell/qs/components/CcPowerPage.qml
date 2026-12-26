import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.UPower
import qs.services

// Power drill-in page matching 07-power.html + shared power action buttons.
ColumnLayout {
    id: root

    signal back()
    signal closeShell()

    spacing: Theme.component.controlCenter?.gap ?? 12

    function resetConfirm() {
        powerActions.resetConfirm();
    }

    onVisibleChanged: {
        if (!visible)
            resetConfirm();
    }

    Component.onDestruction: resetConfirm()

    PageHeader {
        Layout.fillWidth: true
        title: "Power"
        onBackClicked: root.back()
    }

    HDivider {
        visible: Power.ready
    }

    // Battery instrument: exact charge at left, state and matrix at right.
    ColumnLayout {
        id: battery
        visible: Power.ready

        readonly property string statusLabel: Power.critical ? "CRITICAL BATTERY"
            : Power.low ? "LOW BATTERY" : Power.stateLabel

        Layout.fillWidth: true
        spacing: Theme.component.controlCenter?.sectionGap ?? 8

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.component.controlCenter?.gap ?? 12

            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.space.unit ?? 4

                Text {
                    Layout.alignment: Qt.AlignBaseline
                    text: Power.ready ? String(Power.percentage) : "—"
                    textFormat: Text.PlainText
                    color: !Power.ready || Power.low || Power.critical ? chargeMeter.statusColor : Theme.color.text
                    font.family: Theme.font.display
                    font.pixelSize: Theme.fontSizes.display.hero ?? 56
                    font.letterSpacing: (Theme.fontSizes.display.hero ?? 56) * (Theme.tracking.tight ?? -0.02)
                    font.features: ({ "tnum": 1 })
                    lineHeight: 0.86
                    renderType: Text.NativeRendering
                }

                Text {
                    Layout.alignment: Qt.AlignBaseline
                    visible: Power.ready
                    text: "%"
                    textFormat: Text.PlainText
                    color: Theme.color.textSecondary
                    font.family: Theme.font.mono
                    font.pixelSize: Theme.fontSizes.mono.body ?? 12
                    renderType: Text.NativeRendering
                }

                Item { Layout.fillWidth: true }
            }

            ColumnLayout {
                Layout.fillWidth: false
                Layout.alignment: Qt.AlignVCenter
                spacing: Theme.component.controlCenter?.listGap ?? 4

                RowLayout {
                    Layout.alignment: Qt.AlignRight
                    spacing: Theme.space.unit ?? 4

                    Icon {
                        name: chargeMeter.statusIcon
                        visible: name.length > 0
                        size: Theme.iconSizes.menu ?? 16
                        color: chargeMeter.statusColor
                        Accessible.ignored: true
                    }

                    Text {
                        text: battery.statusLabel
                        textFormat: Text.PlainText
                        color: Theme.color.textSecondary
                        font.family: Theme.font.mono
                        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                        font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                        renderType: Text.NativeRendering
                    }
                }

                BatteryChargeMeter {
                    id: chargeMeter
                    Layout.alignment: Qt.AlignRight
                }
            }
        }

        Text {
            Layout.fillWidth: true
            // An AC-powered battery may be held below full at a charge limit.
            visible: Power.ready && (Power.charging || Power.onBattery || chargeMeter.chargeComplete)
            text: Power.heroMetaLabel
            textFormat: Text.PlainText
            color: Theme.color.textSecondary
            font.family: Theme.font.mono
            font.pixelSize: Theme.fontSizes.mono.caption ?? 10
            font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
            font.features: ({ "tnum": 1 })
            elide: Text.ElideRight
            renderType: Text.NativeRendering
        }

        RowLayout {
            visible: Power.healthSupported || Power.energyLabel.length > 0
            Layout.fillWidth: true

            Text {
                visible: Power.healthSupported
                text: `HEALTH ${Power.healthPercent}%`
                textFormat: Text.PlainText
                color: Theme.color.textSecondary
                font.family: Theme.font.mono
                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                font.features: ({ "tnum": 1 })
                lineHeight: 1.0
                renderType: Text.NativeRendering
            }

            Item { Layout.fillWidth: true }

            Text {
                visible: Power.energyLabel.length > 0
                text: Power.energyLabel
                textFormat: Text.PlainText
                color: Theme.color.textSecondary
                font.family: Theme.font.mono
                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                font.features: ({ "tnum": 1 })
                lineHeight: 1.0
                renderType: Text.NativeRendering
            }
        }
    }

    HDivider {}

    // Power Profile Switcher
    ColumnLayout {
        Layout.fillWidth: true
        spacing: 8

        Text {
            Layout.leftMargin: 2
            text: "POWER PROFILE"
            textFormat: Text.PlainText
            color: Theme.color.textMuted
            font.family: Theme.font.mono
            font.pixelSize: Theme.fontSizes.mono.caption ?? 10
            font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
            lineHeight: 1.0
            renderType: Text.NativeRendering
        }

        SegmentedControl {
            Layout.fillWidth: true
            model: [
                { id: "saver", label: "Saver", icon: "eco", enabled: true },
                { id: "balanced", label: "Balanced", icon: "balance", enabled: true },
                { id: "perf", label: "Perf", icon: "bolt", enabled: Power.hasPerformance }
            ]
            activeId: Power.profile === PowerProfile.PowerSaver
                ? "saver"
                : Power.profile === PowerProfile.Performance
                    ? "perf"
                    : "balanced"
            onSelected: id => {
                if (id === "saver")
                    Power.setProfile(PowerProfile.PowerSaver);
                else if (id === "perf")
                    Power.setProfile(PowerProfile.Performance);
                else
                    Power.setProfile(PowerProfile.Balanced);
            }
        }
    }

    HDivider {}

    // Keep Awake (systemd-inhibit)
    RowLayout {
        Layout.fillWidth: true
        Layout.leftMargin: 2
        Layout.rightMargin: 2
        spacing: 10

        Icon {
            name: "coffee"
            size: Theme.iconSizes.control ?? 20
            fill: Power.keepAwake ? 1 : 0
            color: Power.keepAwake ? Theme.color.text : Theme.color.textSecondary
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2

            Text {
                text: "Keep Awake"
                textFormat: Text.PlainText
                color: Theme.color.text
                font.family: Theme.font.ui
                font.pixelSize: Theme.fontSizes.ui.body ?? 13
                lineHeight: 1.2
                renderType: Text.NativeRendering
            }

            Text {
                text: Power.keepAwake ? "SCREEN & SLEEP INHIBITED" : "ALLOW NORMAL IDLE & SLEEP"
                textFormat: Text.PlainText
                color: Theme.color.textSecondary
                font.family: Theme.font.mono
                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                elide: Text.ElideRight
                Layout.fillWidth: true
                lineHeight: 1.0
                renderType: Text.NativeRendering
            }
        }

        ToggleSwitch {
            checked: Power.keepAwake
            onToggled: next => Power.setKeepAwake(next)
        }
    }

    HDivider {
        visible: Power.peripheralBatteries.length > 0
    }

    // Peripheral Batteries
    ColumnLayout {
        visible: Power.peripheralBatteries.length > 0
        Layout.fillWidth: true
        spacing: 6

        Text {
            Layout.leftMargin: 2
            Layout.bottomMargin: 2
            text: "PERIPHERAL BATTERIES"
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
                values: Power.peripheralBatteries
            }

            RowLayout {
                id: periphRow
                required property var modelData
                Layout.fillWidth: true
                Layout.leftMargin: (Theme.space.unit ?? 4) / 2
                Layout.rightMargin: Layout.leftMargin
                spacing: Theme.component.controlCenter?.sectionGap ?? 8

                Icon {
                    name: periphRow.modelData.icon ?? "battery_std"
                    size: Theme.iconSizes.bar ?? 18
                    color: Theme.color.textSecondary
                }

                Text {
                    Layout.fillWidth: true
                    text: periphRow.modelData.name ?? ""
                    textFormat: Text.PlainText
                    color: Theme.color.text
                    font.family: Theme.font.ui
                    font.pixelSize: Theme.fontSizes.ui.body ?? 13
                    elide: Text.ElideRight
                    lineHeight: 1.2
                    renderType: Text.NativeRendering
                }

                DotGrid {
                    readonly property int percent: periphRow.modelData.percent
                    readonly property int filledCols: percent === 0 ? 0 : percent === 100 ? cols
                        : Math.min(cols - 1, Math.max(1, Math.floor(percent * cols / 100)))

                    cols: Theme.component.controlCenter?.peripheralBatteryCols ?? 24
                    pitch: Theme.dots.specs?.bar?.pitch ?? 4
                    dotSize: Theme.dots.specs?.bar?.size ?? 2
                    round: false
                    accentColor: Theme.color.textSecondary
                    revision: filledCols
                    lit: (x, y) => x >= filledCols ? 0 : x === filledCols - 1 ? 2 : 1
                    Accessible.ignored: true
                }

                Text {
                    Layout.preferredWidth: Theme.component.controlCenter?.peripheralBatteryLabelWidth ?? 32
                    horizontalAlignment: Text.AlignRight
                    text: `${periphRow.modelData.percent}%`
                    textFormat: Text.PlainText
                    color: Theme.color.text
                    font.family: Theme.font.mono
                    font.pixelSize: Theme.fontSizes.mono.body ?? 12
                    font.features: ({ "tnum": 1 })
                    lineHeight: 1.0
                    renderType: Text.NativeRendering
                }
            }
        }
    }

    HDivider {}

    // Session power actions (shared with Launcher)
    RowLayout {
        Layout.fillWidth: true
        Layout.leftMargin: 2
        Layout.rightMargin: 2

        Text {
            Layout.fillWidth: true
            text: "SESSION"
            textFormat: Text.PlainText
            color: Theme.color.textMuted
            font.family: Theme.font.mono
            font.pixelSize: Theme.fontSizes.mono.caption ?? 10
            font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
            lineHeight: 1.0
            renderType: Text.NativeRendering
        }

        PowerActionsRow {
            id: powerActions
            alignRightTooltips: true
            onBeforeExecute: root.closeShell()
        }
    }
}
