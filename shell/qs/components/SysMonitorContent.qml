import QtQuick
import QtQuick.Layouts
import qs.services

// Shared SysMonitor body reused by both the 4x6 desktop widget (`framedCards: true`, 3 separate
// single-layer bento cards) and the primary-screen popup (`framedCards: false`, flat
// single-layer layout directly on the popup surface separated by hairline dividers).
Item {
    id: root

    property bool framedCards: true
    property bool compact: true
    property bool fullWidthGraphs: false

    readonly property alias computeCard: computeBox
    readonly property alias memCard: memBox
    readonly property alias procCard: procBox
    readonly property real desiredHeight: rootCol.implicitHeight

    readonly property real cardGap: Theme.component.sysMonitor?.cardGap ?? 12
    readonly property real cardPadX: framedCards
        ? (compact ? (Theme.component.sysMonitor?.cardPadXDocked ?? 14) : (Theme.component.sysMonitor?.cardPadXLaptop ?? 16))
        : 0
    readonly property real cardPadY: framedCards
        ? (compact ? (Theme.component.sysMonitor?.cardPadYDocked ?? 11) : (Theme.component.sysMonitor?.cardPadYLaptop ?? 14))
        : 0
    readonly property real cardInnerGap: compact
        ? (Theme.component.sysMonitor?.cardGapDocked ?? 8)
        : (Theme.component.sysMonitor?.cardGapLaptop ?? 10)
    readonly property int sparkCols: Theme.component.sysMonitor?.sparkCols ?? 62
    readonly property int sparkRows: compact
        ? (Theme.component.sysMonitor?.sparkRowsDocked ?? 4)
        : (Theme.component.sysMonitor?.sparkRowsLaptop ?? 5)
    readonly property int meterCols: Theme.component.sysMonitor?.meterCols ?? 89
    readonly property int meterRows: Theme.component.sysMonitor?.meterRows ?? 2
    readonly property real meterLabelWidth: Theme.component.sysMonitor?.meterLabelWidth ?? 56
    readonly property real meterValWidth: Theme.component.sysMonitor?.meterValWidth ?? 118
    readonly property int threadRows: Theme.component.sysMonitor?.threadRows ?? 5
    readonly property int procLimit: compact
        ? (Theme.component.sysMonitor?.procLimitDocked ?? 8)
        : (Theme.component.sysMonitor?.procLimitLaptop ?? 11)
    readonly property real procRowMinHeight: Theme.component.sysMonitor?.procRowMinHeight ?? 30
    readonly property real procCpuWidth: Theme.component.sysMonitor?.procCpuWidth ?? 56
    readonly property real procMemWidth: Theme.component.sysMonitor?.procMemWidth ?? 76
    readonly property color procFillColor: Theme.component.sysMonitor?.procFill
        ? Theme.c(Theme.component.sysMonitor.procFill)
        : Theme.accentAlpha(Theme.alphaOf(Theme.component.sysMonitor?.procFillColor, 0.11))
    readonly property int degSize: Theme.component.sysMonitor?.degSize ?? 16
    readonly property real sortHeight: Theme.component.sysMonitor?.sortHeight ?? 20
    readonly property real sortPadX: Theme.component.sysMonitor?.sortPadX ?? 10
    readonly property real spaceUnit: Theme.space.unit ?? 4
    readonly property real gapSm: Theme.space.scale?.[1] ?? 8
    readonly property real gapMd: Theme.space.scale?.[2] ?? 12
    readonly property real splitGap: Theme.component.sysMonitor?.splitGap ?? 14
    readonly property real tightGap: Theme.component.sysMonitor?.tightGap ?? 2
    readonly property real rowGap: Theme.component.sysMonitor?.rowGap ?? 3
    readonly property real peakGap: Theme.component.sysMonitor?.peakGap ?? 5
    readonly property real subGap: Theme.component.sysMonitor?.subGap ?? 6
    readonly property real meterGap: compact
        ? (Theme.component.sysMonitor?.meterGapDocked ?? 7)
        : (Theme.component.sysMonitor?.meterGapLaptop ?? 9)
    readonly property real meterColGap: Theme.component.sysMonitor?.meterColGap ?? 10
    readonly property real sortPad: Theme.component.sysMonitor?.sortPad ?? 3
    readonly property real procRowPadX: Theme.component.sysMonitor?.procRowPadX ?? 10
    readonly property real procFillInsetY: Theme.component.sysMonitor?.procFillInsetY ?? 2
    readonly property real procFillRadius: Theme.component.sysMonitor?.procFillRadius ?? 6

    readonly property bool hasGpu: SysStats.gpuName.length > 0
    readonly property int peakLevel: SysStats.peakThreadPct >= 90 ? 2 : (SysStats.peakThreadPct >= 75 ? 1 : 0)
    readonly property real downSparkMax: netMax(SysStats.downHistory)
    readonly property real upSparkMax: netMax(SysStats.upHistory)

    implicitWidth: rootCol.implicitWidth
    implicitHeight: rootCol.implicitHeight

    function sparkDot(values, maxVal, col, row) {
        const v = values[col] ?? 0;
        if (v <= 0)
            return 0;
        const h = Math.max(1, Math.min(root.sparkRows, Math.round((v / Math.max(1, maxVal)) * root.sparkRows)));
        const thr = root.sparkRows - h;
        if (row === thr)
            return 2;
        return row > thr ? 1 : 0;
    }

    function netMax(arr) {
        let m = 102400; // 100 KB/s floor so idle traffic stays near baseline
        if (arr) {
            for (let i = 0; i < arr.length; i++) {
                if (arr[i] > m)
                    m = arr[i];
            }
        }
        return m;
    }

    ColumnLayout {
        id: rootCol
        anchors.fill: parent
        spacing: root.cardGap

        // Section 1: Compute (CPU + both GPUs + 12-thread matrix)
        Rectangle {
            id: computeBox
            Layout.fillWidth: true
            implicitHeight: computeCol.implicitHeight + root.cardPadY * 2
            radius: root.framedCards ? (Theme.radius.outer ?? 20) : 0
            color: root.framedCards ? Theme.color.surfaceShell : "transparent"
            border.width: root.framedCards ? Theme.hairlineWidth : 0
            border.color: Theme.color.hairline

            ColumnLayout {
                id: computeCol
                anchors {
                    left: parent.left
                    right: parent.right
                    top: parent.top
                    leftMargin: root.cardPadX
                    rightMargin: root.cardPadX
                    topMargin: root.cardPadY
                }
                spacing: root.cardInnerGap

                RowLayout {
                    Layout.fillWidth: true
                    spacing: root.gapSm

                    Text {
                        Layout.fillWidth: true
                        text: "COMPUTE"
                        textFormat: Text.PlainText
                        color: Theme.color.textMuted
                        font.family: Theme.font.mono
                        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                        font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                        lineHeight: 1.0
                        renderType: Text.NativeRendering
                    }

                    Text {
                        text: SysStats.hardwareLabel
                        textFormat: Text.PlainText
                        color: Theme.color.textSecondary
                        font.family: Theme.font.mono
                        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                        font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                        lineHeight: 1.0
                        renderType: Text.NativeRendering
                    }
                }

                // CPU | divider | GPU 2-column grid
                RowLayout {
                    Layout.fillWidth: true
                    spacing: root.splitGap

                    // Left: CPU
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.preferredWidth: 0
                        spacing: root.gapSm

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: root.gapSm

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: root.tightGap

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

                                Row {
                                    spacing: root.tightGap

                                    Text {
                                        text: SysStats.hasCpuTemp
                                            ? (SysStats.cpuTempReady ? `${SysStats.cpuTempC}°` : "--")
                                            : String(SysStats.cpuPct)
                                        textFormat: Text.PlainText
                                        color: Theme.color.text
                                        font.family: Theme.numeralFamily
                                        font.weight: Theme.numeralWeight(Theme.fontSizes.display.tile ?? 32)
                                        font.pixelSize: Theme.fontSizes.display.tile ?? 32
                                        font.letterSpacing: (Theme.fontSizes.display.tile ?? 32) * (Theme.tracking.tight ?? -0.02)
                                        font.features: ({ "tnum": 1 })
                                        lineHeight: 0.9
                                        renderType: Text.NativeRendering
                                    }

                                    Text {
                                        visible: !SysStats.hasCpuTemp
                                        anchors.baseline: parent.children[0].baseline
                                        text: "%"
                                        textFormat: Text.PlainText
                                        color: Theme.color.textMuted
                                        font.family: Theme.font.mono
                                        font.pixelSize: root.degSize
                                        lineHeight: 1.0
                                        renderType: Text.NativeRendering
                                    }
                                }
                            }

                            ColumnLayout {
                                Layout.alignment: Qt.AlignBottom
                                spacing: root.rowGap

                                Text {
                                    visible: SysStats.hasCpuTemp
                                    Layout.alignment: Qt.AlignRight
                                    text: `${SysStats.cpuPct}%`
                                    textFormat: Text.PlainText
                                    color: Theme.color.text
                                    font.family: Theme.font.mono
                                    font.pixelSize: Theme.fontSizes.mono.body ?? 12
                                    font.features: ({ "tnum": 1 })
                                    lineHeight: 1.0
                                    renderType: Text.NativeRendering
                                }

                                Text {
                                    Layout.alignment: Qt.AlignRight
                                    text: SysStats.cpuFreqGhz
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

                        HistoryGraph {
                            Layout.alignment: root.fullWidthGraphs ? Qt.AlignLeft : Qt.AlignHCenter
                            Layout.fillWidth: root.fullWidthGraphs
                            cols: root.fullWidthGraphs
                                ? Math.max(root.sparkCols, Math.floor((width - dotSize) / pitch) + 1)
                                : root.sparkCols
                            rows: root.sparkRows
                            pitch: Theme.dots.specs?.bar?.pitch ?? 4
                            dotSize: Theme.dots.specs?.bar?.size ?? 2
                            values: SysStats.cpuHistory
                            maxValue: 100
                            revision: SysStats.sampleRev + (root.sparkRows * 100000)
                        }
                    }

                    // Hairline vertical divider
                    Rectangle {
                        visible: root.hasGpu
                        Layout.fillHeight: true
                        Layout.preferredWidth: Theme.hairlineWidth
                        color: Theme.color.divider
                    }

                    // Right: GPU
                    ColumnLayout {
                        visible: root.hasGpu
                        Layout.fillWidth: true
                        Layout.preferredWidth: 0
                        spacing: root.gapSm

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: root.gapSm

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: root.tightGap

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

                                Row {
                                    spacing: root.tightGap

                                    Text {
                                        text: !SysStats.gpuReady ? "--"
                                            : SysStats.gpuTempMissing ? String(SysStats.gpuPct) : `${SysStats.gpuTempC}°`
                                        textFormat: Text.PlainText
                                        color: SysStats.gpuReady ? Theme.color.text : Theme.color.textMuted
                                        font.family: Theme.numeralFamily
                                        font.weight: Theme.numeralWeight(Theme.fontSizes.display.tile ?? 32)
                                        font.pixelSize: Theme.fontSizes.display.tile ?? 32
                                        font.letterSpacing: (Theme.fontSizes.display.tile ?? 32) * (Theme.tracking.tight ?? -0.02)
                                        font.features: ({ "tnum": 1 })
                                        lineHeight: 0.9
                                        renderType: Text.NativeRendering
                                    }

                                    Text {
                                        visible: SysStats.gpuReady && SysStats.gpuTempMissing
                                        anchors.baseline: parent.children[0].baseline
                                        text: "%"
                                        textFormat: Text.PlainText
                                        color: Theme.color.textMuted
                                        font.family: Theme.font.mono
                                        font.pixelSize: root.degSize
                                        lineHeight: 1.0
                                        renderType: Text.NativeRendering
                                    }
                                }
                            }

                            ColumnLayout {
                                Layout.alignment: Qt.AlignBottom
                                spacing: root.rowGap

                                Text {
                                    visible: !SysStats.gpuTempMissing
                                    Layout.alignment: Qt.AlignRight
                                    text: SysStats.gpuReady ? `${SysStats.gpuPct}%` : (SysStats.gpuAsleep ? "SLEEP" : "--")
                                    textFormat: Text.PlainText
                                    color: SysStats.gpuReady ? Theme.color.text : Theme.color.textMuted
                                    font.family: Theme.font.mono
                                    font.pixelSize: SysStats.gpuAsleep ? (Theme.fontSizes.mono.caption ?? 10) : (Theme.fontSizes.mono.body ?? 12)
                                    font.letterSpacing: SysStats.gpuAsleep ? (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08) : 0
                                    font.features: ({ "tnum": 1 })
                                    lineHeight: 1.0
                                    renderType: Text.NativeRendering
                                }

                                Text {
                                    Layout.fillWidth: true
                                    Layout.alignment: Qt.AlignRight
                                    horizontalAlignment: Text.AlignRight
                                    elide: Text.ElideRight
                                    visible: SysStats.gpuAsleep || (SysStats.hardwareLabel.indexOf(SysStats.gpuName) < 0)
                                    text: SysStats.gpuAsleep ? "SUSPENDED" : SysStats.gpuName
                                    textFormat: Text.PlainText
                                    color: SysStats.gpuAsleep ? Theme.color.textMuted : Theme.color.textSecondary
                                    font.family: Theme.font.mono
                                    font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                                    font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                                    font.features: ({ "tnum": 1 })
                                    lineHeight: 1.0
                                    renderType: Text.NativeRendering
                                }
                            }
                        }

                        Item {
                            Layout.alignment: root.fullWidthGraphs ? Qt.AlignLeft : Qt.AlignHCenter
                            Layout.fillWidth: root.fullWidthGraphs
                            implicitWidth: gpuSpark.implicitWidth
                            implicitHeight: gpuSpark.implicitHeight

                            HistoryGraph {
                                id: gpuSpark
                                width: root.fullWidthGraphs ? parent.width : implicitWidth
                                cols: root.fullWidthGraphs
                                    ? Math.max(root.sparkCols, Math.floor((width - dotSize) / pitch) + 1)
                                    : root.sparkCols
                                rows: root.sparkRows
                                pitch: Theme.dots.specs?.bar?.pitch ?? 4
                                dotSize: Theme.dots.specs?.bar?.size ?? 2
                                values: SysStats.gpuHistory
                                maxValue: 100
                                hasData: SysStats.gpuReady
                                revision: SysStats.sampleRev + (root.sparkRows * 100000) + (SysStats.gpuAsleep ? 500000 : 0)
                            }

                            Text {
                                visible: SysStats.gpuAsleep
                                anchors.centerIn: parent
                                text: "SUSPENDED · RUNTIME PM"
                                textFormat: Text.PlainText
                                color: Theme.color.textMuted
                                font.family: Theme.font.mono
                                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                                font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                                lineHeight: 1.0
                                renderType: Text.NativeRendering
                            }
                        }
                    }
                }

                HDivider {}

                // Per-thread activity bar matrix
                RowLayout {
                    Layout.fillWidth: true
                    spacing: root.gapMd

                    Text {
                        text: `${SysStats.threadCount} THREADS`
                        textFormat: Text.PlainText
                        color: Theme.color.textMuted
                        font.family: Theme.font.mono
                        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                        font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                        font.features: ({ "tnum": 1 })
                        lineHeight: 1.0
                        renderType: Text.NativeRendering
                    }

                    Item { Layout.fillWidth: true }

                    ThreadMatrix {
                        count: SysStats.threadCount
                        rows: root.threadRows
                        usages: SysStats.threadUsages
                        revision: SysStats.sampleRev
                        pitch: Theme.dots.specs?.bar?.pitch ?? 4
                        dotSize: Theme.dots.specs?.bar?.size ?? 2
                    }

                    Item { Layout.fillWidth: true }

                    RowLayout {
                        spacing: root.peakGap

                        LedDot {
                            active: root.peakLevel > 0
                            activeColor: root.peakLevel >= 2 ? Theme.color.error : Theme.color.warning
                        }

                        Text {
                            text: `PEAK ${SysStats.peakThreadPct}%`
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
            }
        }

        HDivider {
            visible: !root.framedCards
        }

        // Section 2: Memory, Storage & Network
        Rectangle {
            id: memBox
            Layout.fillWidth: true
            implicitHeight: memCol.implicitHeight + root.cardPadY * 2
            radius: root.framedCards ? (Theme.radius.outer ?? 20) : 0
            color: root.framedCards ? Theme.color.surfaceShell : "transparent"
            border.width: root.framedCards ? Theme.hairlineWidth : 0
            border.color: Theme.color.hairline

            ColumnLayout {
                id: memCol
                anchors {
                    left: parent.left
                    right: parent.right
                    top: parent.top
                    leftMargin: root.cardPadX
                    rightMargin: root.cardPadX
                    topMargin: root.cardPadY
                }
                spacing: root.cardInnerGap

                Text {
                    Layout.fillWidth: true
                    text: "MEMORY & STORAGE"
                    textFormat: Text.PlainText
                    color: Theme.color.textMuted
                    font.family: Theme.font.mono
                    font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                    font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                    lineHeight: 1.0
                    renderType: Text.NativeRendering
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: root.meterGap

                    // Fixed memory meters: RAM, VRAM (only when GPU present), SWAP
                    Repeater {
                        model: {
                            const rows = [
                                {
                                    label: "RAM",
                                    pct: SysStats.ramPct,
                                    used: SysStats.ramUsedGb.toFixed(1),
                                    total: ` / ${SysStats.ramTotalGb.toFixed(1)} GB`,
                                    muted: false
                                }
                            ];
                            if (root.hasGpu && !SysStats.gpuVramMissing) {
                                rows.push({
                                    label: "VRAM",
                                    pct: SysStats.vramPct,
                                    used: SysStats.gpuReady ? SysStats.vramUsedGb.toFixed(1) : (SysStats.gpuAsleep ? "SLEEP" : "--"),
                                    total: ` / ${SysStats.vramTotalGb.toFixed(1)} GB`,
                                    muted: !SysStats.gpuReady
                                });
                            }
                            rows.push({
                                label: "SWAP",
                                pct: SysStats.swapPct,
                                used: SysStats.swapUsedGb.toFixed(1),
                                total: ` / ${SysStats.swapTotalGb.toFixed(1)} GB`,
                                muted: false
                            });
                            return rows;
                        }

                        RowLayout {
                            required property var modelData
                            readonly property int litCols: Math.round((Math.max(0, Math.min(100, modelData.pct)) / 100) * root.meterCols)

                            Layout.fillWidth: true
                            spacing: root.meterColGap

                            Text {
                                Layout.preferredWidth: root.meterLabelWidth
                                text: modelData.label
                                textFormat: Text.PlainText
                                color: Theme.color.textSecondary
                                font.family: Theme.font.mono
                                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                                font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                                elide: Text.ElideRight
                                lineHeight: 1.0
                                renderType: Text.NativeRendering
                            }

                            Meter {
                                Layout.fillWidth: true
                                cols: root.meterCols
                                rows: root.meterRows
                                pitch: Theme.dots.specs?.bar?.pitch ?? 4
                                dotSize: Theme.dots.specs?.bar?.size ?? 2
                                tip: true
                                value: Math.max(0, Math.min(1, modelData.pct / 100))
                            }

                            Row {
                                Layout.preferredWidth: root.meterValWidth
                                layoutDirection: Qt.RightToLeft

                                Text {
                                    text: modelData.total
                                    textFormat: Text.PlainText
                                    color: Theme.color.textMuted
                                    font.family: Theme.font.mono
                                    font.pixelSize: Theme.fontSizes.mono.body ?? 12
                                    font.features: ({ "tnum": 1 })
                                    lineHeight: 1.0
                                    renderType: Text.NativeRendering
                                }

                                Text {
                                    text: modelData.used
                                    textFormat: Text.PlainText
                                    color: modelData.muted ? Theme.color.textMuted : Theme.color.text
                                    font.family: Theme.font.mono
                                    font.pixelSize: Theme.fontSizes.mono.body ?? 12
                                    font.features: ({ "tnum": 1 })
                                    lineHeight: 1.0
                                    renderType: Text.NativeRendering
                                }
                            }
                        }
                    }

                    // Drives discovered by UUID / label (in GB)
                    Repeater {
                        model: SysStats.disks

                        RowLayout {
                            required property var modelData
                            readonly property int litCols: Math.round((Math.max(0, Math.min(100, modelData.pct)) / 100) * root.meterCols)

                            Layout.fillWidth: true
                            spacing: root.meterColGap

                            Text {
                                Layout.preferredWidth: root.meterLabelWidth
                                text: modelData.label
                                textFormat: Text.PlainText
                                color: Theme.color.textSecondary
                                font.family: Theme.font.mono
                                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                                font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                                elide: Text.ElideRight
                                lineHeight: 1.0
                                renderType: Text.NativeRendering
                            }

                            Meter {
                                Layout.fillWidth: true
                                cols: root.meterCols
                                rows: root.meterRows
                                pitch: Theme.dots.specs?.bar?.pitch ?? 4
                                dotSize: Theme.dots.specs?.bar?.size ?? 2
                                tip: true
                                value: Math.max(0, Math.min(1, modelData.pct / 100))
                            }

                            Row {
                                Layout.preferredWidth: root.meterValWidth
                                layoutDirection: Qt.RightToLeft

                                Text {
                                    text: ` / ${modelData.totalGb} GB`
                                    textFormat: Text.PlainText
                                    color: Theme.color.textMuted
                                    font.family: Theme.font.mono
                                    font.pixelSize: Theme.fontSizes.mono.body ?? 12
                                    font.features: ({ "tnum": 1 })
                                    lineHeight: 1.0
                                    renderType: Text.NativeRendering
                                }

                                Text {
                                    text: String(modelData.usedGb)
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
                }

                HDivider {}

                // Network Down / Up sparklines
                RowLayout {
                    Layout.fillWidth: true
                    spacing: root.splitGap

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.preferredWidth: 0
                        spacing: root.subGap

                        RowLayout {
                            Layout.fillWidth: true

                            Text {
                                Layout.fillWidth: true
                                text: "↓ DOWN"
                                textFormat: Text.PlainText
                                color: Theme.color.textMuted
                                font.family: Theme.font.mono
                                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                                font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                                lineHeight: 1.0
                                renderType: Text.NativeRendering
                            }

                            Text {
                                text: SysStats.netDownLabel
                                textFormat: Text.PlainText
                                color: Theme.color.text
                                font.family: Theme.font.mono
                                font.pixelSize: Theme.fontSizes.mono.body ?? 12
                                font.features: ({ "tnum": 1 })
                                lineHeight: 1.0
                                renderType: Text.NativeRendering
                            }
                        }

                        HistoryGraph {
                            Layout.alignment: root.fullWidthGraphs ? Qt.AlignLeft : Qt.AlignHCenter
                            Layout.fillWidth: root.fullWidthGraphs
                            cols: root.fullWidthGraphs
                                ? Math.max(root.sparkCols, Math.floor((width - dotSize) / pitch) + 1)
                                : root.sparkCols
                            rows: root.sparkRows
                            pitch: Theme.dots.specs?.bar?.pitch ?? 4
                            dotSize: Theme.dots.specs?.bar?.size ?? 2
                            values: SysStats.downHistory
                            maxValue: root.downSparkMax
                            revision: SysStats.sampleRev + (root.sparkRows * 100000)
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.preferredWidth: 0
                        spacing: root.subGap

                        RowLayout {
                            Layout.fillWidth: true

                            Text {
                                Layout.fillWidth: true
                                text: "↑ UP"
                                textFormat: Text.PlainText
                                color: Theme.color.textMuted
                                font.family: Theme.font.mono
                                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                                font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                                lineHeight: 1.0
                                renderType: Text.NativeRendering
                            }

                            Text {
                                text: SysStats.netUpLabel
                                textFormat: Text.PlainText
                                color: Theme.color.text
                                font.family: Theme.font.mono
                                font.pixelSize: Theme.fontSizes.mono.body ?? 12
                                font.features: ({ "tnum": 1 })
                                lineHeight: 1.0
                                renderType: Text.NativeRendering
                            }
                        }

                        HistoryGraph {
                            Layout.alignment: root.fullWidthGraphs ? Qt.AlignLeft : Qt.AlignHCenter
                            Layout.fillWidth: root.fullWidthGraphs
                            cols: root.fullWidthGraphs
                                ? Math.max(root.sparkCols, Math.floor((width - dotSize) / pitch) + 1)
                                : root.sparkCols
                            rows: root.sparkRows
                            pitch: Theme.dots.specs?.bar?.pitch ?? 4
                            dotSize: Theme.dots.specs?.bar?.size ?? 2
                            values: SysStats.upHistory
                            maxValue: root.upSparkMax
                            revision: SysStats.sampleRev + (root.sparkRows * 100000)
                        }
                    }
                }
            }
        }

        HDivider {
            visible: !root.framedCards
        }

        // Section 3: Active Processes (RAM | CPU segmented sort toggle + top grouped rows)
        Rectangle {
            id: procBox
            Layout.fillWidth: true
            Layout.fillHeight: root.framedCards
            implicitHeight: root.framedCards ? -1 : (procCol.implicitHeight + root.cardPadY * 2)
            radius: root.framedCards ? (Theme.radius.outer ?? 20) : 0
            color: root.framedCards ? Theme.color.surfaceShell : "transparent"
            border.width: root.framedCards ? Theme.hairlineWidth : 0
            border.color: Theme.color.hairline
            clip: root.framedCards

            ColumnLayout {
                id: procCol
                anchors {
                    left: parent.left
                    right: parent.right
                    top: parent.top
                    bottom: root.framedCards ? parent.bottom : undefined
                    leftMargin: root.cardPadX
                    rightMargin: root.cardPadX
                    topMargin: root.cardPadY
                    bottomMargin: root.framedCards ? root.cardPadY : 0
                }
                spacing: root.cardInnerGap

                RowLayout {
                    Layout.fillWidth: true
                    spacing: root.gapSm

                    Text {
                        Layout.fillWidth: true
                        text: "ACTIVE PROCESSES"
                        textFormat: Text.PlainText
                        color: Theme.color.textMuted
                        font.family: Theme.font.mono
                        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                        font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                        lineHeight: 1.0
                        renderType: Text.NativeRendering
                    }

                    // RAM / CPU segmented switcher (interactive control)
                    Rectangle {
                        implicitHeight: root.sortHeight + root.sortPad * 2
                        implicitWidth: segRow.implicitWidth + root.sortPad * 2
                        radius: Theme.radius.pill ?? 999
                        color: Theme.color.well
                        border.width: Theme.hairlineWidth
                        border.color: Theme.color.divider

                        RowLayout {
                            id: segRow
                            anchors.centerIn: parent
                            spacing: root.tightGap

                            Repeater {
                                model: [
                                    { key: "ram", label: "RAM" },
                                    { key: "cpu", label: "CPU" }
                                ]

                                Rectangle {
                                    required property var modelData
                                    readonly property bool active: SysStats.procSortMode === modelData.key
                                    implicitHeight: root.sortHeight
                                    implicitWidth: sortLbl.implicitWidth + root.sortPadX * 2
                                    radius: Theme.radius.pill ?? 999
                                    color: active ? Theme.color.accent : (sortMouse.containsMouse ? Theme.color.hover : "transparent")

                                    Behavior on color {
                                        ColorAnimation { duration: Theme.motion.instant ?? 80 }
                                    }

                                    Text {
                                        id: sortLbl
                                        anchors.centerIn: parent
                                        text: modelData.label
                                        textFormat: Text.PlainText
                                        color: parent.active ? Theme.color.textOnAccent : Theme.color.textMuted
                                        font.family: Theme.font.mono
                                        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                                        lineHeight: 1.0
                                        renderType: Text.NativeRendering
                                    }

                                    MouseArea {
                                        id: sortMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: SysStats.setProcSortMode(parent.modelData.key)
                                    }
                                }
                            }
                        }
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: root.framedCards
                    spacing: root.rowGap

                    Repeater {
                        model: SysStats.processes.slice(0, root.procLimit)

                        Item {
                            id: procRow
                            required property var modelData

                            Layout.fillWidth: true
                            Layout.fillHeight: root.framedCards
                            Layout.minimumHeight: root.procRowMinHeight
                            implicitHeight: root.procRowMinHeight

                            Rectangle {
                                x: 0
                                y: root.procFillInsetY
                                height: parent.height - root.procFillInsetY * 2
                                width: Math.max(root.spaceUnit, Math.round(parent.width * procRow.modelData.frac))
                                radius: root.procFillRadius
                                color: root.procFillColor
                            }

                            RowLayout {
                                anchors {
                                    fill: parent
                                    leftMargin: root.procRowPadX
                                    rightMargin: root.procRowPadX
                                }
                                spacing: root.gapSm

                                Item {
                                    id: nameCell
                                    Layout.fillWidth: true
                                    implicitHeight: Math.max(nameTxt.implicitHeight, cntLbl.implicitHeight)

                                    Text {
                                        id: nameTxt
                                        anchors.left: parent.left
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: Math.min(implicitWidth, Math.max(0, nameCell.width - (cntLbl.visible ? cntLbl.implicitWidth + root.subGap : 0)))
                                        text: procRow.modelData.name
                                        textFormat: Text.PlainText
                                        color: Theme.color.text
                                        font.family: Theme.font.ui
                                        font.pixelSize: Theme.fontSizes.ui.body ?? 13
                                        elide: Text.ElideRight
                                        lineHeight: 1.15
                                        renderType: Text.NativeRendering
                                    }

                                    Text {
                                        id: cntLbl
                                        anchors.left: nameTxt.right
                                        anchors.leftMargin: root.subGap
                                        anchors.verticalCenter: parent.verticalCenter
                                        visible: procRow.modelData.count > 1
                                        text: `×${procRow.modelData.count}`
                                        textFormat: Text.PlainText
                                        color: Theme.color.textMuted
                                        font.family: Theme.font.mono
                                        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                                        font.features: ({ "tnum": 1 })
                                        lineHeight: 1.0
                                        renderType: Text.NativeRendering
                                    }
                                }

                                Text {
                                    Layout.preferredWidth: root.procCpuWidth
                                    horizontalAlignment: Text.AlignRight
                                    text: procRow.modelData.cpuLabel
                                    textFormat: Text.PlainText
                                    color: procRow.modelData.warn ? Theme.color.textSecondary : Theme.color.textMuted
                                    font.family: Theme.font.mono
                                    font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                                    font.features: ({ "tnum": 1 })
                                    lineHeight: 1.0
                                    renderType: Text.NativeRendering
                                }

                                Text {
                                    Layout.preferredWidth: root.procMemWidth
                                    horizontalAlignment: Text.AlignRight
                                    text: procRow.modelData.memLabel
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

                    Item {
                        Layout.fillHeight: root.framedCards
                        visible: root.framedCards && SysStats.processes.length < root.procLimit
                    }
                }
            }
        }
    }
}
