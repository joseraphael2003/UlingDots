import QtQuick
import qs.services

// Four icon-only power buttons (Lock, Suspend, Restart, Shut down) with hover tooltip
// and two-click confirmation for destructive actions (shared by Launcher & Power page).
Row {
    id: root

    property string confirmAction: ""
    property bool alignRightTooltips: false
    readonly property real btnSize: Theme.component.launcher?.powerBtnSize ?? 32
    readonly property real tooltipHeight: Theme.component.launcher?.powerTooltipHeight ?? 22

    signal beforeExecute()

    spacing: 4

    function resetConfirm() {
        confirmAction = "";
        confirmTimer.stop();
    }

    function activatePower(id, cmd, args) {
        if (id === "lock") {
            resetConfirm();
            root.beforeExecute();
            Power.runAction(cmd, args);
            return;
        }
        if (confirmAction === id) {
            resetConfirm();
            root.beforeExecute();
            Power.runAction(cmd, args);
            return;
        }
        confirmAction = id;
        confirmTimer.restart();
    }

    Timer {
        id: confirmTimer
        interval: Theme.component.launcher?.powerConfirmTimeout ?? 4000
        repeat: false
        onTriggered: root.confirmAction = ""
    }

    Repeater {
        model: [
            { id: "lock", icon: "lock", label: "Lock", danger: false, cmd: "loginctl", args: ["lock-session"] },
            { id: "suspend", icon: "bedtime", label: "Suspend", danger: false, cmd: "systemctl", args: ["suspend"] },
            { id: "restart", icon: "restart_alt", label: "Restart", danger: false, cmd: "systemctl", args: ["reboot"] },
            { id: "poweroff", icon: "power_settings_new", label: "Shut down", danger: true, cmd: "systemctl", args: ["poweroff"] }
        ]

        Item {
            id: pwrBtn
            required property var modelData
            readonly property bool confirming: root.confirmAction === modelData.id
            readonly property bool hovered: pwrMouse.containsMouse

            width: root.btnSize
            height: root.btnSize

            Rectangle {
                anchors.fill: parent
                radius: Theme.radius.control ?? 8
                color: (pwrBtn.hovered || pwrBtn.confirming) ? Theme.color.hover : "transparent"
                border.width: pwrBtn.confirming ? Theme.hairlineWidth : 0
                border.color: pwrBtn.confirming
                    ? (pwrBtn.modelData.danger ? Theme.color.error : Theme.color.accent)
                    : "transparent"

                Behavior on color {
                    ColorAnimation {
                        duration: Theme.motion.instant ?? 80
                    }
                }

                Icon {
                    anchors.centerIn: parent
                    name: pwrBtn.modelData.icon
                    size: Theme.iconSizes.bar ?? 18
                    color: pwrBtn.modelData.danger
                        ? Theme.color.error
                        : (pwrBtn.hovered || pwrBtn.confirming ? Theme.color.text : Theme.color.textSecondary)
                }
            }

            Rectangle {
                visible: pwrBtn.hovered || pwrBtn.confirming
                z: 10
                anchors.bottom: parent.top
                anchors.bottomMargin: 6
                x: {
                    const ideal = (parent.width - width) / 2;
                    if (!root.alignRightTooltips)
                        return ideal;
                    return Math.min(ideal, parent.width - width);
                }
                height: root.tooltipHeight
                width: tipLabel.implicitWidth + 16
                radius: Theme.radius.control ?? 8
                color: Theme.color.surface
                border.width: Theme.hairlineWidth
                border.color: pwrBtn.confirming && pwrBtn.modelData.danger
                    ? Theme.color.error
                    : Theme.color.hairline

                Text {
                    id: tipLabel
                    anchors.centerIn: parent
                    text: pwrBtn.confirming ? `Click again: ${pwrBtn.modelData.label}` : pwrBtn.modelData.label
                    textFormat: Text.PlainText
                    color: pwrBtn.confirming && pwrBtn.modelData.danger ? Theme.color.errorText : Theme.color.text
                    font.family: Theme.font.mono
                    font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                    lineHeight: 1.0
                    renderType: Text.NativeRendering
                }
            }

            MouseArea {
                id: pwrMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.activatePower(pwrBtn.modelData.id, pwrBtn.modelData.cmd, pwrBtn.modelData.args)
            }
        }
    }
}
