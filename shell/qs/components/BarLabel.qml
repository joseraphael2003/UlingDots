import QtQuick
import qs.services

// Small muted caption in the top bar: CPU, GPU, RAM and the network arrows.
Text {
    textFormat: Text.PlainText
    color: Theme.color.textMuted
    font.family: Theme.font.mono
    font.pixelSize: Theme.fontSizes.mono.caption ?? 10
    font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
    lineHeight: 1.0
    renderType: Text.NativeRendering
}
