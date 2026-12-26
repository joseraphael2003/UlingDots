import QtQuick
import QtQuick.Layouts
import qs.services

Item {
    id: root

    default property alias controls: controls.data
    required property string label
    property string note: ""
    property bool divider: true
    readonly property var metrics: Theme.component.settings ?? ({})

    Layout.fillWidth: true
    implicitHeight: Math.max(metrics.rowHeight ?? 44, body.implicitHeight + 2 * (metrics.rowPadY ?? 8))

    // Only caller-supplied controls go into the trailing layout.
    data: [
        RowLayout {
            id: body
            anchors.fill: parent
            anchors.topMargin: root.metrics.rowPadY ?? 8
            anchors.bottomMargin: anchors.topMargin
            spacing: root.metrics.rowPadX ?? 12

            Column {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                spacing: 2

                Text {
                    width: parent.width
                    text: root.label
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    color: Theme.color.text
                    font.family: Theme.font.ui
                    font.pixelSize: Theme.fontSizes.ui.body ?? 13
                    font.weight: Font.Normal
                }

                Text {
                    width: parent.width
                    visible: root.note.length > 0
                    text: root.note
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    color: Theme.color.textSecondary
                    font.family: Theme.font.ui
                    font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                }
            }

            RowLayout {
                id: controls
                spacing: root.metrics.controlGap ?? 8
            }
        },
        HDivider {
            anchors.top: parent.top
            width: parent.width
            height: implicitHeight
            visible: root.divider
            color: Theme.color.divider
        }
    ]
}
