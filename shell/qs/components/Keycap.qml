import QtQuick
import qs.services

// Mono keyboard shortcut keycap pill matching .keycap in shared.css.
Rectangle {
    id: root

    required property string text
    property real padX: Theme.component.keycap?.padX ?? 6

    implicitHeight: Theme.component.keycap?.height ?? 20
    implicitWidth: Math.max(implicitHeight, label.implicitWidth + padX * 2)
    radius: Theme.radius.keycap ?? 5
    color: Theme.color.well
    border.width: Theme.hairlineWidth
    border.color: Theme.color.hairlineFocus

    Text {
        id: label
        anchors.centerIn: parent
        text: root.text
        textFormat: Text.PlainText
        color: Theme.color.textSecondary
        font.family: Theme.font.mono
        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
        font.features: ({ "tnum": 1 })
        lineHeight: 1.0
        renderType: Text.NativeRendering
    }
}
