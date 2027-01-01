import QtQuick
import qs.services
import qs.modules

IslandHit {
    id: root

    required property var bar
    readonly property var reports: ({ notifications: [Math.ceil(implicitWidth)] })

    spacing: Theme.layout.island?.notifGap ?? 6
    onClicked: ev => {
        if (ev.button === Qt.RightButton)
            Quiet.setEnabled(!Notifications.dnd);
        else
            ShellRegistry.toggleOnly(ShellRegistry.notificationCenter);
    }

    Item { // 18 px icon slot, like the other bar icons
        implicitWidth: Theme.iconSizes.bar ?? 18
        implicitHeight: implicitWidth

        LedDot {
            anchors.centerIn: parent
            visible: !Notifications.dnd
            active: Notifications.count > 0
        }

        Icon {
            anchors.centerIn: parent
            visible: Notifications.dnd
            name: "do_not_disturb_on"
            size: Theme.iconSizes.bar ?? 18
            fill: 1
            color: Theme.color.accent
        }
    }

    Text {
        text: String(Notifications.count)
        textFormat: Text.PlainText
        color: Notifications.dnd ? Theme.color.textMuted : Theme.color.text
        font.family: Theme.font.mono
        font.pixelSize: Theme.fontSizes.mono.body ?? 12
        font.features: ({ "tnum": 1 })
        lineHeight: 1.0
        renderType: Text.NativeRendering
    }
}
