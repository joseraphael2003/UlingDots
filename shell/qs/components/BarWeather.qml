import QtQuick
import qs.services
import qs.modules

IslandHit {
    id: root

    required property var bar
    readonly property var reports: ({ weather: Weather.hasLocation ? [Math.ceil(implicitWidth)] : null })

    forceHover: bar.weatherHoverOverride || (ShellRegistry.weatherPopup?.shown ?? false)
    onClicked: ev => {
        if (ev.button === Qt.RightButton)
            root.bar.openDateMenu(root, ev.x, ev.y);
        else
            ShellRegistry.toggleFromIsland("weatherPopup", root.bar.screen, "weather");
    }

    Text {
        text: Weather.hasData ? `${Weather.tempC}°` : "--°"
        textFormat: Text.PlainText
        color: Theme.color.text
        font.family: Theme.font.mono
        font.pixelSize: Theme.fontSizes.mono.body ?? 12
        font.features: ({ "tnum": 1 })
        lineHeight: 1.0
        renderType: Text.NativeRendering
    }

    Icon {
        name: Weather.iconName
        size: Theme.iconSizes.bar ?? 18
        color: Weather.stale ? Theme.color.textSecondary : Theme.color.text
    }
}
