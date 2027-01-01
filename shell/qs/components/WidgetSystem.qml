import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules

// System monitor desktop widget:
// - 4x6: three separate cards filling 612x924 with zero inset (11 process rows).
// - 2x2: compact flat surface card with side-by-side CPU/GPU sparklines, RAM/disk/net rows, and battery.
// Only the active form is instantiated via Loader so 2x2 does not keep SysMonitorContent alive.
Item {
    id: root

    property string size: "4x6"
    property bool live: false

    readonly property bool isCompact: size === "2x2"
    readonly property bool textCompact: Theme.textScale >= 1.2
    readonly property var tok: Theme.component.desktopWidgets ?? ({})
    readonly property real pad: tok.pad ?? 14
    readonly property real innerGap: tok.innerGap ?? 8
    readonly property real tightGap: tok.tightGap ?? 4
    readonly property int meterRows: tok.sysMeterRows ?? 2
    readonly property real heroSize: textCompact ? (tok.sysHeroSizeCompact ?? 17) : (tok.sysHeroSize ?? 19)
    readonly property real sparkH: textCompact ? (tok.sysSparkHeightCompact ?? 100) : (tok.sysSparkHeight ?? 112)
    readonly property real divGap: textCompact ? (tok.sysDividerGapCompact ?? 8) : (tok.sysDividerGap ?? 10)
    readonly property real labelCol: textCompact ? (tok.sysLabelColCompact ?? 34) : (tok.sysLabelCol ?? 30)
    readonly property real valCol: textCompact ? (tok.sysValColCompact ?? 48) : (tok.sysValCol ?? 42)
    readonly property real meterValCol: {
        valMetrics.font; // measured again when the font or text size changes
        return Math.ceil(Math.max(24, valMetrics.advanceWidth(`${SysStats.ramUsedGb.toFixed(1)}G`),
            valMetrics.advanceWidth(primaryDisk ? `${primaryDisk.usedGb}G` : "")));
    }
    readonly property bool hasGpu: SysStats.gpuName.length > 0
    readonly property var primaryDisk: SysStats.disks && SysStats.disks.length > 0 ? SysStats.disks[0] : null

    FontMetrics {
        id: valMetrics
        font.family: Theme.font.mono
        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
        font.features: ({ "tnum": 1 })
    }

    // Clicks between the cards go through to the wallpaper in 4x6; whole card in 2x2.
    // Never null while loading: falls back to [root].
    readonly property var inputItems: {
        if (isCompact)
            return compactLoader.item ? [compactLoader.item] : [root];
        const c = fullLoader.item?.contentItem ?? null;
        return c ? [c.computeCard, c.memCard, c.procCard] : [root];
    }

    Loader {
        id: fullLoader
        anchors.fill: parent
        active: !root.isCompact
        sourceComponent: fullComponent
    }

    Loader {
        id: compactLoader
        anchors.fill: parent
        active: root.isCompact
        sourceComponent: compactComponent
    }

    Component {
        id: fullComponent

        Item {
            readonly property alias contentItem: content

            SysMonitorContent {
                id: content
                anchors.fill: parent
                framedCards: true
                compact: false
                fullWidthGraphs: true
            }
        }
    }

    Component {
        id: compactComponent

        WidgetCard {
            id: compactCard
            onClicked: ShellRegistry.toggleFromIsland("sysMonitorPopup", root.Window.window?.screen ?? null)

            ColumnLayout {
                anchors {
                    fill: parent
                    margins: root.pad
                }
                spacing: 0

                // Header
                WidgetHeader {
                    title: "SYSTEM"
                    meta: {
                        let parts = [];
                        if (SysStats.hasCpuTemp && SysStats.cpuTempReady)
                            parts.push(`${SysStats.cpuTempC}°`);
                        if (root.hasGpu && SysStats.gpuReady && !SysStats.gpuTempMissing)
                            parts.push(`${SysStats.gpuTempC}°`);
                        return parts.join(" · ");
                    }
                    metaColor: Theme.color.textSecondary
                }

                // Side-by-side CPU & GPU sparklines
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.topMargin: root.divGap
                    spacing: root.divGap

                    // CPU column
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredWidth: 0
                        spacing: 6

                        RowLayout {
                            Layout.fillWidth: true

                            Text {
                                Layout.fillWidth: true
                                text: "CPU"
                                textFormat: Text.PlainText
                                color: Theme.color.textMuted
                                font.family: Theme.font.mono
                                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                                font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                                lineHeight: 1.0
                                renderType: Text.NativeRendering
                            }

                            Text {
                                Layout.alignment: Qt.AlignBaseline
                                text: `${SysStats.cpuPct}%`
                                textFormat: Text.PlainText
                                color: Theme.color.text
                                font.family: Theme.numeralFamily
                                font.pixelSize: root.heroSize
                                font.weight: Theme.numeralWeight(root.heroSize)
                                font.features: ({ "tnum": 1 })
                                lineHeight: 1.0
                                renderType: Text.NativeRendering
                            }
                        }

                        HistoryGraph {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            Layout.minimumHeight: 40
                            values: SysStats.cpuHistory
                            maxValue: 100
                            cols: Math.max(8, Math.floor(width / (Theme.dots.specs?.bar?.pitch ?? 4)))
                            rows: Math.max(4, Math.floor(height / (Theme.dots.specs?.bar?.pitch ?? 4)))
                            fillColor: Theme.color.accent
                            revision: SysStats.sampleRev
                        }
                    }

                    // Vertical divider between CPU and GPU
                    Rectangle {
                        visible: root.hasGpu
                        Layout.fillHeight: true
                        Layout.preferredWidth: Theme.hairlineWidth
                        color: Theme.color.divider
                    }

                    // GPU column
                    ColumnLayout {
                        visible: root.hasGpu
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredWidth: 0
                        spacing: 6

                        RowLayout {
                            Layout.fillWidth: true

                            Text {
                                Layout.fillWidth: true
                                text: "GPU"
                                textFormat: Text.PlainText
                                color: Theme.color.textMuted
                                font.family: Theme.font.mono
                                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                                font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                                lineHeight: 1.0
                                renderType: Text.NativeRendering
                            }

                            Text {
                                Layout.alignment: Qt.AlignBaseline
                                text: SysStats.gpuReady ? `${SysStats.gpuPct}%` : (SysStats.gpuAsleep ? "SLP" : "–")
                                textFormat: Text.PlainText
                                color: SysStats.gpuReady ? Theme.color.text : Theme.color.textMuted
                                font.family: Theme.numeralFamily
                                font.pixelSize: root.heroSize
                                font.weight: Theme.numeralWeight(root.heroSize)
                                font.features: ({ "tnum": 1 })
                                lineHeight: 1.0
                                renderType: Text.NativeRendering
                            }
                        }

                        HistoryGraph {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            Layout.minimumHeight: 40
                            values: SysStats.gpuHistory
                            maxValue: 100
                            hasData: SysStats.gpuReady
                            cols: Math.max(8, Math.floor(width / (Theme.dots.specs?.bar?.pitch ?? 4)))
                            rows: Math.max(4, Math.floor(height / (Theme.dots.specs?.bar?.pitch ?? 4)))
                            fillColor: Theme.color.textSecondary
                            revision: SysStats.sampleRev + (SysStats.gpuAsleep ? 500000 : 0)
                        }
                    }
                }

                HDivider {
                    Layout.topMargin: root.divGap
                    Layout.bottomMargin: root.divGap
                }

                // Stacked single-line RAM / Disk / Net rows
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: root.textCompact ? 6 : 7

                    // RAM
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: root.innerGap

                        Text {
                            Layout.preferredWidth: root.labelCol
                            text: "RAM"
                            textFormat: Text.PlainText
                            color: Theme.color.textMuted
                            font.family: Theme.font.mono
                            font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                            font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                            lineHeight: 1.0
                            renderType: Text.NativeRendering
                        }

                        Meter {
                            Layout.fillWidth: true
                            Layout.preferredWidth: 0
                            implicitWidth: 0
                            rows: root.meterRows
                            fillColor: Theme.color.accent
                            value: Math.max(0, Math.min(1, SysStats.ramPct / 100))
                        }

                        Text {
                            Layout.preferredWidth: root.meterValCol
                            horizontalAlignment: Text.AlignRight
                            text: `${SysStats.ramUsedGb.toFixed(1)}G`
                            textFormat: Text.PlainText
                            color: Theme.color.text
                            font.family: Theme.font.mono
                            font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                            font.features: ({ "tnum": 1 })
                            lineHeight: 1.0
                            renderType: Text.NativeRendering
                        }
                    }

                    // Primary disk
                    RowLayout {
                        visible: root.primaryDisk !== null
                        Layout.fillWidth: true
                        spacing: root.innerGap

                        Text {
                            Layout.preferredWidth: root.labelCol
                            elide: Text.ElideRight
                            text: root.primaryDisk ? root.primaryDisk.label : ""
                            textFormat: Text.PlainText
                            color: Theme.color.textMuted
                            font.family: Theme.font.mono
                            font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                            font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                            lineHeight: 1.0
                            renderType: Text.NativeRendering
                        }

                        Meter {
                            Layout.fillWidth: true
                            Layout.preferredWidth: 0
                            implicitWidth: 0
                            rows: root.meterRows
                            fillColor: Theme.color.accent
                            value: root.primaryDisk ? Math.max(0, Math.min(1, (root.primaryDisk.pct ?? 0) / 100)) : 0
                        }

                        Text {
                            Layout.preferredWidth: root.meterValCol
                            horizontalAlignment: Text.AlignRight
                            text: root.primaryDisk ? `${root.primaryDisk.usedGb}G` : ""
                            textFormat: Text.PlainText
                            color: Theme.color.text
                            font.family: Theme.font.mono
                            font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                            font.features: ({ "tnum": 1 })
                            lineHeight: 1.0
                            renderType: Text.NativeRendering
                        }
                    }

                    // Network rates
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 12

                        Text {
                            Layout.preferredWidth: root.labelCol
                            text: "NET"
                            textFormat: Text.PlainText
                            color: Theme.color.textMuted
                            font.family: Theme.font.mono
                            font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                            font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                            lineHeight: 1.0
                            renderType: Text.NativeRendering
                        }

                        Item { Layout.fillWidth: true }

                        RowLayout {
                            // Fixed width, so the row stands still as the numbers change; the arrow stays at its number.
                            Layout.fillWidth: false
                            Layout.preferredWidth: root.valCol + 10
                            spacing: 3

                            Item { Layout.fillWidth: true }

                            Text {
                                text: "↓"
                                textFormat: Text.PlainText
                                color: Theme.color.textMuted
                                font.family: Theme.font.mono
                                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                                lineHeight: 1.0
                                renderType: Text.NativeRendering
                            }

                            Text {
                                text: SysStats.netDownLabel
                                textFormat: Text.PlainText
                                color: Theme.color.textSecondary
                                font.family: Theme.font.mono
                                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                                font.features: ({ "tnum": 1 })
                                lineHeight: 1.0
                                renderType: Text.NativeRendering
                            }
                        }

                        RowLayout {
                            // Fixed width, so the row stands still as the numbers change; the arrow stays at its number.
                            Layout.fillWidth: false
                            Layout.preferredWidth: root.valCol + 10
                            spacing: 3

                            Item { Layout.fillWidth: true }

                            Text {
                                text: "↑"
                                textFormat: Text.PlainText
                                color: Theme.color.textMuted
                                font.family: Theme.font.mono
                                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                                lineHeight: 1.0
                                renderType: Text.NativeRendering
                            }

                            Text {
                                text: SysStats.netUpLabel
                                textFormat: Text.PlainText
                                color: Theme.color.textSecondary
                                font.family: Theme.font.mono
                                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                                font.features: ({ "tnum": 1 })
                                lineHeight: 1.0
                                renderType: Text.NativeRendering
                            }
                        }
                    }
                }

                // Battery row (only when present)
                HDivider {
                    visible: Power.ready
                    Layout.topMargin: root.divGap
                    Layout.bottomMargin: root.divGap
                }

                RowLayout {
                    visible: Power.ready
                    Layout.fillWidth: true
                    spacing: root.innerGap

                    BatteryInline {}

                    Item { Layout.fillWidth: true }

                    Text {
                        text: Power.charging ? "CHARGING"
                            : Power.fullyCharged && !Power.onBattery ? "FULL"
                            : Power.critical ? "CRITICAL"
                            : Power.low ? "LOW"
                            : (Power.shortTimeLabel || "")
                        textFormat: Text.PlainText
                        color: Power.critical ? Theme.color.errorText
                            : Power.low ? Theme.color.warningText
                            : Power.charging || (Power.fullyCharged && !Power.onBattery) ? Theme.color.successText
                            : Theme.color.textMuted
                        font.family: Theme.font.mono
                        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                        font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                        lineHeight: 1.0
                        renderType: Text.NativeRendering
                    }
                }
            }
        }
    }
}
