import QtQuick
import qs.services

ToggleSwitch {
    id: root
    required property string label
    property string description: ""
    activeFocusOnTab: enabled
    border.width: activeFocus || !checked ? Theme.hairlineWidth : 0
    border.color: activeFocus ? Theme.color.text : Theme.color.hairlineFocus
    Accessible.role: Accessible.CheckBox
    Accessible.name: label
    Accessible.description: description
    Accessible.checked: checked
    Accessible.onPressAction: if (enabled) toggled(!checked)
    Keys.onSpacePressed: if (enabled && !event.isAutoRepeat) toggled(!checked)
    Keys.onReturnPressed: if (enabled && !event.isAutoRepeat) toggled(!checked)
    Keys.onEnterPressed: if (enabled && !event.isAutoRepeat) toggled(!checked)
}
