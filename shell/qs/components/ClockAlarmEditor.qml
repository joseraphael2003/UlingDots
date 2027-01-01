import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as Controls
import qs.services

ColumnLayout {
    id: root

    property string draftId: ""
    property string draftTime: ""
    property string draftLabel: ""
    property var draftDays: []
    property bool draftWake: false
    readonly property var tokens: Theme.component.clockPopup ?? {}
    readonly property real controlHeight: tokens.controlHeight ?? 28
    readonly property real inputHeight: tokens.inputHeight ?? 32
    readonly property bool validTime: Timers.validAlarmTime(draftTime)
    signal finished()

    spacing: tokens.controlGap ?? 8

    function edit(alarm) {
        draftId = alarm?.id ?? "";
        draftTime = alarm?.time ?? "";
        draftLabel = alarm?.label ?? "";
        draftDays = alarm?.days ?? [];
        draftWake = alarm?.wake ?? false;
        timeInput.forceActiveFocus();
        timeInput.selectAll();
    }

    function save() {
        if (!validTime)
            return;
        Timers.saveAlarm(draftId, draftTime, draftLabel, draftDays, draftWake);
        finished();
    }

    function remove() {
        if (draftId)
            Timers.removeAlarm(draftId);
        finished();
    }

    PageHeader {
        Layout.fillWidth: true
        title: root.draftId ? "Edit alarm" : "New alarm"
        onBackClicked: root.finished()

        SettingsAction {
            visible: root.draftId.length > 0
            iconName: "delete"
            variant: "ghost"
            danger: true
            buttonHeight: root.controlHeight
            Accessible.name: "Delete alarm"
            onClicked: root.remove()
        }
    }

    HDivider {}

    RowLayout {
        Layout.fillWidth: true
        spacing: root.spacing

        ColumnLayout {
            spacing: root.tokens.fieldLabelGap ?? 4

            Text {
                text: "Time (24-hour)"
                color: Theme.color.textSecondary
                font.family: Theme.font.ui
                font.pixelSize: Theme.fontSizes.ui.caption ?? 11
            }

            Controls.TextField {
                id: timeInput
                Layout.preferredWidth: root.tokens.timeFieldWidth ?? 96
                Layout.preferredHeight: root.inputHeight
                text: root.draftTime
                placeholderText: "HH:MM"
                placeholderTextColor: Theme.color.textMuted
                Accessible.name: "Alarm time (24-hour)"
                color: Theme.color.text
                font.family: Theme.font.mono
                font.pixelSize: Theme.fontSizes.mono.body ?? 12
                font.features: ({ "tnum": 1 })
                maximumLength: 5
                selectByMouse: true
                onTextEdited: root.draftTime = text
                onAccepted: root.save()
                background: Rectangle {
                    radius: Theme.radius.control ?? 8
                    color: Theme.color.well
                    border.width: Theme.hairlineWidth
                    border.color: timeInput.activeFocus ? Theme.color.text : Theme.color.hairline
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: root.tokens.fieldLabelGap ?? 4

            Text {
                text: "Label (optional)"
                color: Theme.color.textSecondary
                font.family: Theme.font.ui
                font.pixelSize: Theme.fontSizes.ui.caption ?? 11
            }

            Controls.TextField {
                id: labelInput
                Layout.fillWidth: true
                Layout.preferredHeight: root.inputHeight
                Accessible.name: "Alarm label"
                text: root.draftLabel
                color: Theme.color.text
                font.family: Theme.font.ui
                font.pixelSize: Theme.fontSizes.ui.body ?? 13
                selectByMouse: true
                onTextEdited: root.draftLabel = text
                onAccepted: root.save()
                background: Rectangle {
                    radius: Theme.radius.control ?? 8
                    color: Theme.color.well
                    border.width: Theme.hairlineWidth
                    border.color: labelInput.activeFocus ? Theme.color.text : Theme.color.hairline
                }
            }
        }
    }

    Text {
        text: root.draftDays.length ? "Repeat on selected days" : "Once · select days to repeat"
        color: Theme.color.textSecondary
        font.family: Theme.font.ui
        font.pixelSize: Theme.fontSizes.ui.caption ?? 11
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: root.tokens.fieldLabelGap ?? 4

        Repeater {
            model: Timers.dayLetters
            delegate: Controls.Button {
                id: day
                required property int index
                required property string modelData
                readonly property int weekday: index + 1
                readonly property bool selected: root.draftDays.includes(weekday)
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                Layout.preferredWidth: 1
                Layout.preferredHeight: root.controlHeight
                text: modelData
                hoverEnabled: true
                activeFocusOnTab: true
                onClicked: root.draftDays = selected ? root.draftDays.filter(value => value !== weekday)
                    : root.draftDays.concat([weekday])
                Accessible.role: Accessible.CheckBox
                Accessible.name: Timers.dayNames[index]
                Accessible.checked: selected
                padding: 0
                HoverHandler { cursorShape: Qt.PointingHandCursor }
                contentItem: Text {
                    text: day.text
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    color: day.selected ? Theme.color.textOnAccent : Theme.color.textSecondary
                    font.family: Theme.font.mono
                    font.pixelSize: Theme.fontSizes.mono.body ?? 12
                }
                background: Rectangle {
                    radius: Theme.radius.control ?? 8
                    border.width: Theme.hairlineWidth
                    border.color: day.visualFocus ? Theme.color.text : Theme.color.hairline
                    color: day.selected ? Theme.color.accent : day.hovered || day.down ? Theme.color.hover : Theme.color.tile
                }
            }
        }
    }

    RowLayout {
        Layout.fillWidth: true
        Layout.minimumHeight: root.controlHeight
        spacing: root.spacing

        ColumnLayout {
            Layout.fillWidth: true
            spacing: root.tokens.rowTextGap ?? 2

            Text {
                Layout.fillWidth: true
                text: "Wake from sleep"
                color: Timers.wakeHelperPresent ? Theme.color.text : Theme.color.textMuted
                font.family: Theme.font.ui
                font.pixelSize: Theme.fontSizes.ui.body ?? 13
            }

            Text {
                Layout.fillWidth: true
                visible: !Timers.wakeHelperPresent
                text: "Requires uling-dots-wake system helper"
                color: Theme.color.textMuted
                font.family: Theme.font.ui
                font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                wrapMode: Text.Wrap
            }
        }

        SettingsSwitch {
            label: "Wake from sleep"
            enabled: Timers.wakeHelperState !== "missing"
            checked: root.draftWake
            onToggled: next => root.draftWake = next
        }
    }

    RowLayout {
        Layout.fillWidth: true
        visible: root.draftTime.length > 0 && !root.validTime
        spacing: root.tokens.fieldLabelGap ?? 4

        Icon {
            name: "error"
            size: Theme.iconSizes.menu ?? 16
            fill: 1
            color: Theme.color.error
        }

        Text {
            Layout.fillWidth: true
            text: "Use HH:MM (00:00–23:59)"
            color: Theme.color.errorText
            font.family: Theme.font.ui
            font.pixelSize: Theme.fontSizes.ui.caption ?? 11
            wrapMode: Text.Wrap
        }
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: root.spacing

        Item { Layout.fillWidth: true }

        SettingsAction {
            text: "Cancel"
            buttonHeight: root.controlHeight
            onClicked: root.finished()
        }

        SettingsAction {
            text: "Save"
            variant: "primary"
            enabled: root.validTime
            buttonHeight: root.controlHeight
            border.width: activeFocus ? Theme.hairlineWidth : 0
            border.color: Theme.color.text
            onClicked: root.save()
        }
    }
}
