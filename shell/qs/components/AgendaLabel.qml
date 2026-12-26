import QtQuick
import qs.services

// Single-line mono label for the calendar agenda.
Text {
    textFormat: Text.PlainText
    elide: Text.ElideRight
    maximumLineCount: 1
    verticalAlignment: Text.AlignVCenter
    color: Theme.color.textSecondary
    font.family: Theme.font.mono
    font.pixelSize: Theme.fontSizes.mono.caption ?? 10
    font.features: ({ "tnum": 1 })
    renderType: Text.NativeRendering
}
