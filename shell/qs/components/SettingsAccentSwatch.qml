import QtQuick
import qs.services

// One accent preset: a round swatch with a check when selected.
Rectangle {
    id: root

    required property string presetName
    required property color swatchColor
    required property color checkColor
    required property bool selected
    readonly property bool hovered: mouse.containsMouse

    signal clicked()

    implicitWidth: Theme.component.settings?.accentSwatchSize ?? 24
    implicitHeight: implicitWidth
    radius: Theme.radius.pill ?? 999
    color: swatchColor
    opacity: enabled ? 1.0 : 0.45
    border.width: Theme.hairlineWidth
    border.color: activeFocus ? Theme.color.text : (selected || hovered) ? Theme.color.hairlineFocus : Theme.color.hairline

    activeFocusOnTab: enabled
    Accessible.role: Accessible.RadioButton
    Accessible.name: presetName
    Accessible.checked: selected
    Accessible.onPressAction: if (enabled) clicked()
    Keys.onSpacePressed: if (enabled && !event.isAutoRepeat) clicked()
    Keys.onReturnPressed: if (enabled && !event.isAutoRepeat) clicked()
    Keys.onEnterPressed: if (enabled && !event.isAutoRepeat) clicked()

    Icon {
        anchors.centerIn: parent
        visible: root.selected
        name: "check"
        size: Theme.iconSizes.menu ?? 16
        color: root.checkColor
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        enabled: root.enabled
        hoverEnabled: true
        cursorShape: root.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: root.clicked()
    }
}
