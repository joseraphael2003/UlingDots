import QtQuick
import QtQuick.Layouts
import qs.services

// Shared notification action pills and collapsible inline reply field for both
// NotificationCenter and NotificationToasts.
ColumnLayout {
    id: root

    property var notification: null
    property string draft: ""
    property bool replyOpen: false

    readonly property bool hasReply: !!(notification?.hasInlineReply)
    readonly property var actions: (notification?.actions ?? []).filter(a => a.identifier !== "default")
    readonly property bool inputFocused: replyOpen && replyInput.activeFocus

    signal draftEdited(string text)
    signal replySubmitted()
    signal replyClosed()
    signal replyToggled(bool open)

    visible: hasReply || actions.length > 0
    spacing: Theme.component.button?.gap ?? 6

    function openReply() {
        if (!hasReply)
            return;
        replyOpen = true;
        replyToggled(true);
        Qt.callLater(() => replyInput.forceActiveFocus());
    }

    function closeReply() {
        if (!replyOpen)
            return;
        replyOpen = false;
        replyToggled(false);
        replyClosed();
    }

    function submitReply() {
        if (!notification || replyInput.text.trim().length === 0)
            return;
        const notif = notification;
        const text = replyInput.text;
        replyInput.text = "";
        replyOpen = false;
        draftEdited("");
        replyToggled(false);
        replySubmitted();
        Notifications.reply(notif, text);
    }

    Component.onCompleted: {
        if (hasReply && draft.length > 0) {
            replyInput.text = draft;
            replyOpen = true;
            replyToggled(true);
        }
    }

    Component.onDestruction: {
        if (replyOpen) {
            replyOpen = false;
            replyToggled(false);
        }
    }

    Flow {
        Layout.fillWidth: true
        spacing: Theme.component.button?.gap ?? 6

        PillButton {
            visible: root.hasReply
            text: "Reply"
            pill: true
            variant: "default"
            onClicked: root.replyOpen ? root.closeReply() : root.openReply()
        }

        Repeater {
            model: root.actions

            PillButton {
                required property var modelData
                text: modelData.text ?? ""
                pill: true
                variant: "default"
                onClicked: {
                    if (root.notification)
                        Notifications.invoke(root.notification, modelData.identifier);
                }
            }
        }
    }

    RowLayout {
        Layout.fillWidth: true
        visible: root.hasReply && root.replyOpen
        spacing: Theme.component.button?.gap ?? 6

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: Theme.component.toast?.replyHeight ?? 28
            radius: Theme.radius.control ?? 8
            color: Theme.color.well
            border.width: Theme.hairlineWidth
            border.color: replyInput.activeFocus ? Theme.color.accent : Theme.color.hairlineFocus

            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.IBeamCursor
                onClicked: replyInput.forceActiveFocus()
            }

            TextInput {
                id: replyInput
                anchors {
                    fill: parent
                    leftMargin: 10
                    rightMargin: 10
                }
                verticalAlignment: Text.AlignVCenter
                color: Theme.color.text
                selectionColor: Theme.color.accent
                selectedTextColor: Theme.color.textOnAccent
                font.family: Theme.font.ui
                font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                clip: true

                onTextEdited: root.draftEdited(text)
                onAccepted: root.submitReply()

                Keys.onEscapePressed: ev => {
                    ev.accepted = true;
                    root.closeReply();
                }

                Text {
                    anchors.fill: parent
                    verticalAlignment: Text.AlignVCenter
                    visible: replyInput.text.length === 0
                    text: root.notification?.inlineReplyPlaceholder || "Reply…"
                    textFormat: Text.PlainText
                    color: Theme.color.textMuted
                    font: replyInput.font
                    elide: Text.ElideRight
                }
            }
        }

        PillButton {
            iconName: "send"
            iconSize: Theme.iconSizes.menu ?? 16
            variant: "primary"
            enabled: replyInput.text.trim().length > 0
            onClicked: root.submitReply()
        }
    }
}
