import QtQuick
import QtQuick.Layouts
import Quickshell.Services.UPower
import qs.services

// Inline 5-dot battery meter + percentage for top islands.
RowLayout {
    id: root

    readonly property var dev: UPower.displayDevice
    readonly property bool ready: !!(dev && dev.ready && dev.isPresent)
    readonly property int percentage: {
        if (!ready)
            return 0;
        const raw = dev.percentage;
        const pct = (raw > 0 && raw <= 1.0) ? raw * 100 : raw;
        return Math.max(0, Math.min(100, Math.round(pct)));
    }
    readonly property bool charging: ready && dev.state === UPowerDeviceState.Charging
    readonly property bool low: ready && !charging && percentage <= 20
    readonly property bool critical: ready && !charging && percentage <= 10
    readonly property int litCount: (!ready || percentage <= 0) ? 0 : Math.max(1, Math.min(5, Math.round(percentage / 20)))

    spacing: Theme.layout.island?.batGap ?? 6

    DotGrid {
        cols: 5
        rows: 1
        pitch: Theme.dots.specs?.bar?.pitch ?? 4
        dotSize: Theme.dots.specs?.bar?.size ?? 2
        round: false
        revision: root.percentage + (root.charging ? 1000 : 0) + (root.ready ? 10000 : 0)
        lit: (x, y) => {
            if (x >= root.litCount)
                return 0;
            if (root.critical)
                return Theme.color.error;
            if (root.low)
                return Theme.color.warning;
            if (root.charging)
                return x === root.litCount - 1 ? 2 : Theme.color.success;
            return 2;
        }
    }

    Text {
        text: root.ready ? `${root.percentage}%` : "--%"
        textFormat: Text.PlainText
        color: !root.ready
            ? Theme.color.textMuted
            : root.critical
                ? Theme.color.error
                : root.low
                    ? Theme.color.warning
                    : Theme.color.text
        font.family: Theme.font.mono
        font.pixelSize: Theme.fontSizes.mono.body ?? 12
        font.features: ({ "tnum": 1 })
        lineHeight: 1.0
        renderType: Text.NativeRendering
    }
}
