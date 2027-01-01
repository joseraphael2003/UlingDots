import QtQuick
import QtQuick.Layouts
import qs.services

// In-place Volume OSD segment for the right top island: icon + 12-dot meter + percentage/MUTE.
RowLayout {
    id: root

    readonly property int dotCount: Theme.component.osdMeterDots ?? 12
    readonly property int litCount: Audio.muted
        ? 0
        : Math.round(Math.max(0, Math.min(1, Audio.volume)) * dotCount)

    spacing: Theme.layout.island?.gap ?? 8

    Icon {
        name: Audio.muted
            ? "volume_off"
            : Audio.volumePercent > 50
                ? "volume_up"
                : Audio.volumePercent > 0
                    ? "volume_down"
                    : "volume_mute"
        size: Theme.iconSizes.bar ?? 18
        color: Audio.muted ? Theme.color.textMuted : Theme.color.text
    }

    Meter {
        cols: root.dotCount
        rows: 1
        pitch: Theme.dots.specs?.osd?.pitch ?? 5
        dotSize: Theme.dots.specs?.osd?.size ?? 3
        round: true
        tip: true
        hasData: !Audio.muted
        value: Math.max(0, Math.min(1, Audio.volume))
    }

    Text {
        text: Audio.muted ? "MUTE" : `${Audio.volumePercent}%`
        textFormat: Text.PlainText
        color: Audio.muted ? Theme.color.textMuted : Theme.color.text
        font.family: Theme.font.mono
        font.pixelSize: Theme.fontSizes.mono.body ?? 12
        font.features: ({ "tnum": 1 })
        lineHeight: 1.0
        horizontalAlignment: Text.AlignRight
        Layout.minimumWidth: Audio.muted
            ? (Theme.component.osdLabelWidth?.muted ?? 30)
            : (Theme.component.osdLabelWidth?.percent ?? 28)
        renderType: Text.NativeRendering
    }
}
