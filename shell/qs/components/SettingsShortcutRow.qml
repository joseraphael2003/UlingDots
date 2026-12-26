import QtQuick
import QtQuick.Layouts
import qs.services

// One shortcut: description, current keys as keycaps (click to record a new combination),
// Reset (back to the default) and Unbind. Locked rows only show their keys and a lock.
SettingsRow {
    id: root

    required property string description
    required property var effectiveTokens
    required property string defaultDisplay
    required property bool locked
    required property bool overridden
    required property bool unbound
    required property bool recording
    required property bool canEdit

    signal toggleRecord()
    signal cancelRecord()
    signal resetClicked()
    signal unbindClicked()

    label: description
    note: locked ? "Locked"
        : unbound ? "Unbound · default " + defaultDisplay
        : overridden ? "Custom · default " + defaultDisplay : ""

    LedDot {
        visible: root.overridden && !root.recording
        active: true
    }

    Icon {
        visible: root.locked
        name: "lock"
        size: Theme.iconSizes.menu ?? 16
        color: Theme.color.textMuted
    }

    Rectangle {
        id: capture
        readonly property bool hovered: mouse.containsMouse
        Layout.preferredHeight: root.metrics.shortcutCaptureHeight ?? 28
        Layout.preferredWidth: keys.implicitWidth + 2 * (root.metrics.shortcutCapturePadX ?? 8)
        radius: Theme.radius.control ?? 8
        color: hovered && root.canEdit && !root.locked ? Theme.color.hover : root.locked ? "transparent" : Theme.color.well
        border.width: root.locked ? 0 : Theme.hairlineWidth
        border.color: root.recording ? Theme.color.accent : activeFocus || hovered ? Theme.color.hairlineFocus : Theme.color.hairline
        opacity: root.canEdit || root.locked ? 1.0 : 0.45

        activeFocusOnTab: root.canEdit && !root.locked
        Accessible.role: Accessible.Button
        Accessible.name: root.description + ", " + (root.recording ? "recording" : root.unbound ? "unbound" : root.effectiveTokens.join(" "))
        Accessible.onPressAction: if (root.canEdit && !root.locked) root.toggleRecord()
        Keys.onSpacePressed: if (root.canEdit && !root.locked && !root.recording && !event.isAutoRepeat) root.toggleRecord()
        Keys.onReturnPressed: if (root.canEdit && !root.locked && !root.recording && !event.isAutoRepeat) root.toggleRecord()
        Keys.onEnterPressed: if (root.canEdit && !root.locked && !root.recording && !event.isAutoRepeat) root.toggleRecord()

        RowLayout {
            id: keys
            anchors.centerIn: parent
            spacing: Theme.space?.unit ?? 4

            Text {
                visible: root.recording || root.unbound
                text: root.recording ? "Press keys… · Esc" : "Unbound"
                textFormat: Text.PlainText
                color: root.recording ? Theme.color.text : Theme.color.textMuted
                font.family: Theme.font.mono
                font.pixelSize: Theme.fontSizes.mono.body ?? 12
            }

            Repeater {
                model: root.recording || root.unbound ? [] : root.effectiveTokens
                delegate: Keycap {
                    required property string modelData
                    text: modelData
                }
            }
        }

        MouseArea {
            id: mouse
            anchors.fill: parent
            enabled: root.canEdit && !root.locked
            hoverEnabled: true
            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: root.toggleRecord()
        }
    }

    SettingsAction {
        visible: root.recording
        text: "Cancel"
        variant: "ghost"
        onClicked: root.cancelRecord()
    }

    SettingsAction {
        visible: !root.locked && !root.recording && root.overridden
        text: "Reset"
        variant: "ghost"
        enabled: root.canEdit
        onClicked: root.resetClicked()
    }

    SettingsAction {
        visible: !root.locked && !root.recording && !root.unbound
        text: "Unbind"
        variant: "ghost"
        enabled: root.canEdit
        onClicked: root.unbindClicked()
    }
}
