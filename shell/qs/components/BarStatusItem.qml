import QtQuick
import qs.services
import qs.modules

// Wi-Fi, Bluetooth, volume or battery. All open the Control Center.
IslandHit {
    id: root

    required property var bar
    required property string item

    readonly property bool lit: item === "wifi" ? NetworkService.wifiEnabled || NetworkService.wiredConnected
        : item === "bluetooth" ? BluetoothService.enabled : !Audio.muted
    readonly property var reports: ({ [item]: item === "battery" && !Power.ready ? null : [Math.ceil(implicitWidth)] })

    onClicked: ev => {
        if (item === "volume" && ev.button !== Qt.LeftButton)
            Audio.toggleMute();
        else
            ShellRegistry.toggleOnly(ShellRegistry.controlCenter);
    }
    onWheeled: ev => {
        if (item === "volume")
            bar.handleVolumeWheel(ev);
        else
            ev.accepted = false;
    }

    Icon {
        visible: root.item !== "battery"
        name: {
            switch (root.item) {
            case "wifi": return NetworkService.primaryIcon;
            case "bluetooth": return root.lit ? "bluetooth" : "bluetooth_disabled";
            case "volume": return Audio.muted ? "volume_off" : Audio.volumePercent > 50 ? "volume_up"
                : Audio.volumePercent > 0 ? "volume_down" : "volume_mute";
            }
            return "";
        }
        size: Theme.iconSizes.bar ?? 18
        color: root.lit ? Theme.color.text : Theme.color.textMuted
    }

    Loader {
        active: root.item === "battery"
        visible: active
        sourceComponent: BatteryInline {}
    }
}
