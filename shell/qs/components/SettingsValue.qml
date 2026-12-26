import QtQuick
import QtQuick.Layouts
import qs.services

Text {
    property bool wide: false
    Layout.maximumWidth: wide ? Number.POSITIVE_INFINITY : (Theme.component.settings?.fieldWidth ?? 192)
    horizontalAlignment: Text.AlignRight
    elide: wide ? Text.ElideRight : Text.ElideMiddle
    textFormat: Text.PlainText
    color: Theme.color.textSecondary
    font.family: Theme.font.mono
    font.pixelSize: Theme.fontSizes.mono.body ?? 12
    font.features: ({ "tnum": 1 })
}
