import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import qs.services

T.Button {
    id: root

    required property string iconName
    property bool selected: false
    readonly property var metrics: Theme.component.settings ?? ({})

    implicitHeight: metrics.rowHeight ?? 44
    leftPadding: metrics.navPadX ?? 8
    rightPadding: leftPadding
    topPadding: 0
    bottomPadding: 0
    hoverEnabled: true
    Accessible.selected: selected
    Keys.onReturnPressed: if (!event.isAutoRepeat) clicked()
    Keys.onEnterPressed: if (!event.isAutoRepeat) clicked()

    HoverHandler { cursorShape: Qt.PointingHandCursor }

    background: Rectangle {
        radius: Theme.radius.control ?? 8
        color: root.selected
            ? (root.metrics.navSelectedFill ? Theme.c(root.metrics.navSelectedFill) : Theme.color.hover)
            : (root.down ? Theme.color.hover : (root.hovered ? Theme.color.tile : "transparent"))
        border.width: root.activeFocus && (root.focusReason === Qt.TabFocusReason || root.focusReason === Qt.BacktabFocusReason) ? Theme.hairlineWidth : 0
        border.color: Theme.color.accent
    }

    contentItem: RowLayout {
        spacing: root.metrics.controlGap ?? 8

        Icon {
            Layout.alignment: Qt.AlignVCenter
            name: root.iconName
            size: Theme.iconSizes.menu ?? 16
            fill: root.selected ? 1 : (Theme.t.icon?.axes?.FILL ?? 0)
            color: root.selected ? Theme.color.accent : Theme.color.textSecondary
        }

        Text {
            Layout.fillWidth: true
            text: root.text
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: Theme.color.text
            font.family: Theme.font.ui
            font.pixelSize: Theme.fontSizes.ui.body ?? 13
            font.weight: root.selected ? Font.Medium : Font.Normal
        }
    }
}
