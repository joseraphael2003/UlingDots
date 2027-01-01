import QtQuick
import Quickshell
import qs.services
import qs.modules

IslandHit {
    id: root

    required property var bar
    readonly property bool small: bar.levelOf("date") > 0
    readonly property int extra: (padX - overhang) * 2
    readonly property var reports: ({ date: [Math.ceil(fullMetric.advanceWidth) + extra, Math.ceil(smallMetric.advanceWidth) + extra] })

    forceHover: ShellRegistry.calendarPopup?.shown ?? false
    onClicked: ev => {
        if (ev.button === Qt.RightButton)
            root.bar.openDateMenu(root, ev.x, ev.y);
        else
            ShellRegistry.toggleFromIsland("calendarPopup", root.bar.screen, "date");
    }

    SystemClock {
        id: clock
        precision: SystemClock.Minutes
    }

    TextMetrics {
        id: fullMetric
        text: Qt.formatDate(clock.date, "ddd d MMM").toUpperCase()
        font: label.font
    }

    TextMetrics {
        id: smallMetric
        text: Qt.formatDate(clock.date, "d MMM").toUpperCase()
        font: label.font
    }

    Text {
        id: label
        text: root.small ? smallMetric.text : fullMetric.text
        textFormat: Text.PlainText
        color: Theme.color.textSecondary
        font.family: Theme.font.mono
        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
        font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.date ?? 0.06)
        font.features: ({ "tnum": 1 })
        lineHeight: 1.0
        renderType: Text.NativeRendering
    }
}
