import QtQuick
import qs.services

PillButton {
    id: root

    activeFocusOnTab: enabled
    Accessible.role: Accessible.Button
    Accessible.name: text
    Accessible.onPressAction: if (enabled) clicked()
    border.color: !enabled ? (variant === "ghost" ? "transparent" : Theme.color.hairline)
        : activeFocus ? Theme.color.accent
        : danger ? Theme.color.error
        : Theme.color.hairline

    Keys.onSpacePressed: if (enabled && !event.isAutoRepeat) clicked()
    Keys.onReturnPressed: if (enabled && !event.isAutoRepeat) clicked()
    Keys.onEnterPressed: if (enabled && !event.isAutoRepeat) clicked()
}
