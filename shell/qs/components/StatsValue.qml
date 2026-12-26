import QtQuick
import QtQuick.Layouts
import qs.services

// Stats island value in a fixed, right-aligned column as wide as its widest possible string
// (reservedWidth, from TextMetrics in TopIslands), so the island never changes width as values change.
Text {
    required property real reservedWidth

    Layout.minimumWidth: Math.ceil(reservedWidth)
    Layout.preferredWidth: Layout.minimumWidth
    horizontalAlignment: Text.AlignRight
    textFormat: Text.PlainText
    color: Theme.color.text
    font.family: Theme.font.mono
    font.pixelSize: Theme.fontSizes.mono.body ?? 12
    font.features: ({ "tnum": 1 })
    lineHeight: 1.0
    renderType: Text.NativeRendering
}
