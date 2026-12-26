import QtQuick
import QtQuick.Layouts
import qs.services

// Keep/Revert banner for a change to the connection in use: connecting, waiting for Keep,
// restoring, or restore still pending.
ColumnLayout {
    id: root

    readonly property var metrics: Theme.component.settings ?? ({})
    readonly property string phase: NetworkProfiles.trialState
    readonly property bool pending: NetworkProfiles.ticket.length > 0
    readonly property bool failed: phase === "restore-failed"
    property bool dismissed: false
    onPhaseChanged: dismissed = false

    Layout.fillWidth: true
    visible: pending || (failed && !dismissed)
    spacing: metrics.controlGap ?? 8

    SettingsError {
        message: root.failed ? (NetworkProfiles.error
            || "The previous network settings could not be restored yet. Reconnect the network or reboot.") : ""
    }

    RowLayout {
        visible: root.failed
        spacing: root.metrics.controlGap ?? 8

        SettingsAction {
            text: "Check again"
            iconName: "refresh"
            onClicked: NetworkProfiles.checkTrial()
        }
        SettingsAction {
            text: "Dismiss"
            variant: "ghost"
            onClicked: root.dismissed = true
        }
    }

    Rectangle {
        Layout.fillWidth: true
        visible: root.pending && !root.failed
        implicitHeight: row.implicitHeight + 2 * (root.metrics.shortcutBannerPadY ?? 8)
        radius: Theme.radius.control ?? 8
        color: Theme.c(root.metrics.warningFill)
        border.width: Theme.hairlineWidth
        border.color: Theme.c(root.metrics.warningBorder)
        Accessible.role: Accessible.AlertMessage
        Accessible.name: `${title.text} ${detail.text}`

        RowLayout {
            id: row
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: root.metrics.shortcutBannerPadX ?? 12
            anchors.rightMargin: anchors.leftMargin
            spacing: root.metrics.controlGap ?? 8

            Icon {
                name: "warning"
                size: Theme.iconSizes.menu ?? 16
                fill: 1
                color: Theme.color.warning
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2

                Text {
                    id: title
                    Layout.fillWidth: true
                    text: root.phase === "trial" ? "Keep these network settings?"
                        : root.phase === "restoring" ? "Restoring the previous settings…"
                        : "Connecting with the new settings…"
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    color: Theme.color.text
                    font.family: Theme.font.ui
                    font.pixelSize: Theme.fontSizes.ui.body ?? 13
                }

                Text {
                    id: detail
                    Layout.fillWidth: true
                    text: root.phase === "trial" ? `Reverting in ${NetworkProfiles.secondsLeft} s`
                        : root.phase === "restoring" ? "This can take a moment"
                        : `${NetworkProfiles.secondsLeft} s left to connect`
                    textFormat: Text.PlainText
                    color: Theme.color.textSecondary
                    font.family: Theme.font.mono
                    font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                    font.features: ({ "tnum": 1 })
                }
            }

            SettingsAction {
                id: revert
                text: "Revert"
                visible: root.phase !== "restoring"
                onClicked: NetworkProfiles.revert()
            }

            SettingsAction {
                text: "Keep changes"
                variant: "primary"
                visible: root.phase !== "restoring"
                enabled: root.phase === "trial"
                onClicked: NetworkProfiles.keep()
            }
        }
    }

    // The editor that started the trial has just closed; give the keyboard somewhere to be.
    onPendingChanged: {
        if (pending)
            Qt.callLater(() => revert.forceActiveFocus(Qt.TabFocusReason));
    }
}
