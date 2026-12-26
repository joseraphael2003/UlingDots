import QtQuick
import QtQuick.Layouts
import qs.services

ColumnLayout {
    id: root

    default property alias rows: rows.data
    required property string title
    property bool uppercaseTitle: true
    readonly property var metrics: Theme.component.settings ?? ({})

    Layout.fillWidth: true
    spacing: metrics.sectionLabelGap ?? 6

    // Keep the section's own chrome out of the default property for caller rows.
    data: [
        Text {
            Layout.fillWidth: true
            text: root.uppercaseTitle ? root.title.toUpperCase() : root.title
            textFormat: Text.PlainText
            color: Theme.color.textMuted
            font.family: Theme.font.mono
            font.pixelSize: Theme.fontSizes.mono.caption ?? 10
            font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
        },
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: rows.implicitHeight
            color: Theme.c(root.metrics.sectionPanelFill)
            radius: Theme.radius.tile ?? 12

            ColumnLayout {
                id: rows
                anchors.fill: parent
                anchors.leftMargin: root.metrics.rowPadX ?? 12
                anchors.rightMargin: anchors.leftMargin
                spacing: 0
            }
        }
    ]
}
