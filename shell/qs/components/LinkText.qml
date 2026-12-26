import QtQuick
import qs.services

// Keyboard-focusable, accessible external link with underline on hover/focus.
Item {
    id: root

    property string prefix: ""
    property string text: ""
    property string suffix: ""
    property string url: ""
    property bool focusable: true
    property string fontFamily: Theme.font.ui
    property int fontSize: Theme.fontSizes.ui.caption ?? 11
    property color textColor: Theme.color.textSecondary
    property color linkColor: Theme.color.textSecondary
    property color hoverColor: Theme.color.text
    property int horizontalAlignment: Text.AlignLeft

    readonly property bool hovered: linkMouse.containsMouse

    implicitWidth: row.implicitWidth
    implicitHeight: row.implicitHeight

    activeFocusOnTab: focusable && url.length > 0
    Accessible.role: Accessible.Link
    Accessible.name: (prefix + text + suffix).trim()
    Accessible.onPressAction: if (url.length > 0) Qt.openUrlExternally(url)

    Keys.onReturnPressed: event => {
        if (url.length > 0 && !event.isAutoRepeat) {
            Qt.openUrlExternally(url);
            event.accepted = true;
        }
    }
    Keys.onEnterPressed: event => {
        if (url.length > 0 && !event.isAutoRepeat) {
            Qt.openUrlExternally(url);
            event.accepted = true;
        }
    }
    Keys.onSpacePressed: event => {
        if (url.length > 0 && !event.isAutoRepeat) {
            Qt.openUrlExternally(url);
            event.accepted = true;
        }
    }

    Rectangle {
        visible: root.activeFocus
        anchors.fill: linkLabel
        anchors.margins: -2
        radius: 3
        color: "transparent"
        border.width: Theme.hairlineWidth
        border.color: Theme.color.accent
    }

    Row {
        id: row
        anchors.verticalCenter: parent.verticalCenter
        anchors.horizontalCenter: root.horizontalAlignment === Text.AlignHCenter ? parent.horizontalCenter : undefined
        anchors.left: root.horizontalAlignment === Text.AlignHCenter ? undefined : parent.left
        spacing: 0

        Text {
            visible: root.prefix.length > 0
            text: root.prefix
            textFormat: Text.PlainText
            color: root.textColor
            font.family: root.fontFamily
            font.pixelSize: root.fontSize
            renderType: Text.NativeRendering
            Accessible.ignored: true
        }

        Text {
            id: linkLabel
            text: root.text
            textFormat: Text.PlainText
            color: (root.hovered || root.activeFocus) ? root.hoverColor : root.linkColor
            font.family: root.fontFamily
            font.pixelSize: root.fontSize
            font.underline: root.hovered || root.activeFocus
            renderType: Text.NativeRendering
            Accessible.ignored: true

            MouseArea {
                id: linkMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: root.url.length > 0 ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: if (root.url.length > 0) Qt.openUrlExternally(root.url)
            }
        }

        Text {
            visible: root.suffix.length > 0
            text: root.suffix
            textFormat: Text.PlainText
            color: root.textColor
            font.family: root.fontFamily
            font.pixelSize: root.fontSize
            renderType: Text.NativeRendering
            Accessible.ignored: true
        }
    }
}
