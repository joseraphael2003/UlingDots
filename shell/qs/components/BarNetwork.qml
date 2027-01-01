import QtQuick
import QtQuick.Layouts
import qs.services

BarStatHit {
    id: root

    item: "network"
    readonly property var reports: ({ network: [Math.ceil(implicitWidth)] })

    TextMetrics {
        id: rateMetric
        text: "99.9M"
        font.family: Theme.font.mono
        font.pixelSize: Theme.fontSizes.mono.body ?? 12
        font.features: ({ "tnum": 1 })
    }

    BarLabel { text: "↓" }

    StatsValue {
        reservedWidth: rateMetric.advanceWidth
        horizontalAlignment: Text.AlignLeft
        text: SysStats.pillNetDownLabel
    }

    BarLabel {
        Layout.leftMargin: Theme.component.islands?.netPairGap ?? 3
        text: "↑"
    }

    StatsValue {
        reservedWidth: rateMetric.advanceWidth
        horizontalAlignment: Text.AlignLeft
        text: SysStats.pillNetUpLabel
    }
}
