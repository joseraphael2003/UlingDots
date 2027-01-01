import QtQuick
import qs.services

// CPU, GPU or RAM: caption, percentage and, where there is one, the temperature.
BarStatHit {
    id: root

    required property string label
    property bool available: true
    property int percent: 0
    property bool ready: true
    property bool asleep: false
    property bool hasTemperature: false
    property string temperature: ""

    readonly property bool sleeps: item === "gpu"
    readonly property int valueWidth: Math.ceil(Math.max(percentMetric.advanceWidth, sleeps ? sleepMetric.advanceWidth : 0))
    readonly property int smallWidth: Math.ceil(caption.implicitWidth) + spacing + valueWidth + (padX - overhang) * 2
    readonly property var reports: ({
        [item]: !available ? null
            : hasTemperature ? [smallWidth + spacing + Math.ceil(temperatureMetric.advanceWidth), smallWidth] : [smallWidth]
    })

    TextMetrics {
        id: percentMetric
        text: "100%"
        font.family: Theme.font.mono
        font.pixelSize: Theme.fontSizes.mono.body ?? 12
        font.features: ({ "tnum": 1 })
    }

    TextMetrics {
        id: temperatureMetric
        text: "100°"
        font: percentMetric.font
    }

    TextMetrics {
        id: sleepMetric
        text: "SLEEP"
        font: caption.font
    }

    BarLabel {
        id: caption
        text: root.label
    }

    StatsValue {
        reservedWidth: root.valueWidth
        text: root.ready ? `${root.percent}%` : root.asleep ? sleepMetric.text : "–"
        color: root.ready ? Theme.color.text : Theme.color.textMuted
        font: root.asleep ? sleepMetric.font : percentMetric.font
    }

    StatsValue {
        visible: root.hasTemperature && root.bar.levelOf(root.item) === 0
        reservedWidth: temperatureMetric.advanceWidth
        text: root.temperature
        color: Theme.color.textSecondary
    }
}
