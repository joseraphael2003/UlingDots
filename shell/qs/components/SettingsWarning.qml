import QtQuick
import QtQuick.Layouts
import qs.services

// Amber warning banner (a shortcut conflict or rejected key): warning glyph + text, never colour alone.
Rectangle {
    id: root

    required property string message
    readonly property var metrics: Theme.component.settings ?? ({})

    Layout.fillWidth: true
    visible: message.length > 0
    implicitHeight: row.implicitHeight + 2 * (metrics.shortcutBannerPadY ?? 8)
    radius: Theme.radius.control ?? 8
    color: Theme.c(metrics.warningFill)
    border.width: Theme.hairlineWidth
    border.color: Theme.c(metrics.warningBorder)

    Accessible.role: Accessible.AlertMessage
    Accessible.name: message

    RowLayout {
        id: row
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.leftMargin: root.metrics.shortcutBannerPadX ?? 12
        anchors.rightMargin: anchors.leftMargin
        spacing: root.metrics.controlGap ?? 8

        Icon {
            name: "warning"
            size: Theme.iconSizes.menu ?? 16
            fill: 1
            color: Theme.color.warning
        }

        Text {
            Layout.fillWidth: true
            text: root.message
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            color: Theme.color.text
            font.family: Theme.font.ui
            font.pixelSize: Theme.fontSizes.ui.body ?? 13
        }
    }
}
