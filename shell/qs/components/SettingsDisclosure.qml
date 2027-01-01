import QtQuick
import QtQuick.Layouts
import qs.services

// Row of a Settings section that folds the rows below it away.
ColumnLayout {
    id: root

    required property string label
    property string note: ""
    property bool expanded: false
    readonly property var metrics: Theme.component.settings ?? ({})

    signal toggled()

    Layout.fillWidth: true
    spacing: 0

    HDivider {
        Layout.fillWidth: true
        height: implicitHeight
        color: Theme.color.divider
    }

    Item {
        id: header
        Layout.fillWidth: true
        implicitHeight: Math.max(root.metrics.rowHeight ?? 44, headerRow.implicitHeight + 2 * (root.metrics.rowPadY ?? 8))
        activeFocusOnTab: true

        Accessible.role: Accessible.Button
        Accessible.name: root.label
        Accessible.description: root.expanded ? "Expanded" : "Collapsed"
        Accessible.onPressAction: root.toggled()

        Keys.onSpacePressed: event => { if (!event.isAutoRepeat) root.toggled(); }
        Keys.onReturnPressed: event => { if (!event.isAutoRepeat) root.toggled(); }
        Keys.onEnterPressed: event => { if (!event.isAutoRepeat) root.toggled(); }

        Rectangle {
            anchors.fill: parent
            anchors.leftMargin: -(root.metrics.navGap ?? 4)
            anchors.rightMargin: anchors.leftMargin
            radius: Theme.radius.control ?? 8
            color: mouse.containsMouse ? Theme.color.hover : "transparent"
            border.width: header.activeFocus ? Theme.hairlineWidth : 0
            border.color: Theme.color.text
        }

        MouseArea {
            id: mouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.toggled()
        }

        RowLayout {
            id: headerRow
            anchors.fill: parent
            anchors.topMargin: root.metrics.rowPadY ?? 8
            anchors.bottomMargin: anchors.topMargin
            spacing: root.metrics.rowPadX ?? 12

            ColumnLayout {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                spacing: 2

                Text {
                    Layout.fillWidth: true
                    text: root.label
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: Theme.color.text
                    font.family: Theme.font.ui
                    font.pixelSize: Theme.fontSizes.ui.body ?? 13
                }

                Text {
                    Layout.fillWidth: true
                    visible: text.length > 0
                    text: root.note
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: Theme.color.textSecondary
                    font.family: Theme.font.ui
                    font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                }
            }

            Icon {
                name: root.expanded ? "expand_less" : "expand_more"
                size: Theme.iconSizes.menu ?? 16
                color: Theme.color.textSecondary
            }
        }
    }
}
