import QtQuick
import QtQuick.Layouts
import qs.services

// Shared desktop widget header row: tracked mono title on the left, optional status icon/meta/trailing on the right.
RowLayout {
    id: root

    property string title: ""
    property color titleColor: Theme.color.textMuted
    property string meta: ""
    property color metaColor: Theme.color.textMuted
    property bool metaTracking: true
    property string statusIcon: ""
    property color statusColor: Theme.color.warning
    property real iconSize: Theme.component.desktopWidgets?.smallIconSize ?? 14

    default property alias trailing: trailingBox.data

    Layout.fillWidth: true
    spacing: Theme.component.desktopWidgets?.tightGap ?? 4

    Text {
        Layout.fillWidth: true
        elide: Text.ElideRight
        maximumLineCount: 1
        text: root.title
        textFormat: Text.PlainText
        color: root.titleColor
        font.family: Theme.font.mono
        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
        font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
        font.features: ({ "tnum": 1 })
        lineHeight: 1.0
        renderType: Text.NativeRendering
    }

    Icon {
        visible: root.statusIcon.length > 0
        Layout.alignment: Qt.AlignVCenter
        name: root.statusIcon
        size: root.iconSize
        color: root.statusColor
    }

    Text {
        visible: root.meta.length > 0
        Layout.alignment: Qt.AlignBaseline
        maximumLineCount: 1
        text: root.meta
        textFormat: Text.PlainText
        color: root.metaColor
        font.family: Theme.font.mono
        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
        font.letterSpacing: root.metaTracking ? (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08) : 0
        font.features: ({ "tnum": 1 })
        lineHeight: 1.0
        renderType: Text.NativeRendering
    }

    RowLayout {
        id: trailingBox
        visible: children.length > 0
        Layout.alignment: Qt.AlignVCenter
        spacing: Theme.component.desktopWidgets?.tightGap ?? 4
    }
}
