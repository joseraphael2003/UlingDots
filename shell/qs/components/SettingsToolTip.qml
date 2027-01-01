import QtQuick
import QtQuick.Controls.Basic as Basic
import qs.services

// A short reason shown while the pointer rests on its parent.
Basic.ToolTip {
    id: root

    delay: 350
    padding: Theme.component.dockTooltip?.padX ?? 8

    contentItem: Text {
        text: root.text
        textFormat: Text.PlainText
        color: Theme.color.text
        font.family: Theme.font.ui
        font.pixelSize: Theme.fontSizes.ui.caption ?? 11
        renderType: Text.NativeRendering
    }

    background: Rectangle {
        radius: Theme.radius.control ?? 8
        color: Theme.color.surface
        border.width: Theme.hairlineWidth
        border.color: Theme.color.hairline
    }
}
