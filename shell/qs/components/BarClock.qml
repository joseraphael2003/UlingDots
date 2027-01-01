import QtQuick
import Quickshell
import qs.services
import qs.modules

// The clock, or the countdown of a running timer. Its width does not change with the digits.
Item {
    id: root

    required property var bar
    readonly property real topShift: tokens.islandBaselineOffset ?? 1
    readonly property var reports: ({ clock: [implicitWidth] })
    readonly property var tokens: Theme.component.clockPopup ?? {}
    readonly property string wallTime: TimeFormat.time(clock.date, Settings.showSeconds)
    readonly property int wallMinute: clock.date.getHours() * 60 + clock.date.getMinutes()
    readonly property string widestWallTime: Settings.use12Hour
        ? (Settings.showSeconds ? "12:00:00 AM" : "12:00 AM")
        : (Settings.showSeconds ? "23:59:59" : "23:59")
    readonly property bool showingTimer: Timers.active && !clockMouse.containsMouse
    readonly property string digits: showingTimer ? Timers.countdown : wallTime
    readonly property bool shimmering: visible && !Theme.reducedMotion
        && showingTimer && Timers.running && Timers.shimmer
    readonly property int passMs: Timers.phase === "work"
        ? tokens.shimmerFocusMs ?? 1200 : tokens.shimmerBreakMs ?? 2000
    readonly property real band: tokens.shimmerBand ?? 0.38
    property real shimmerPosition: -band

    implicitWidth: Math.ceil(Math.max(wallWidthMetric.advanceWidth, timerWidthMetric.advanceWidth))
    implicitHeight: digitMetric.height
    activeFocusOnTab: true
    Accessible.role: Accessible.Button
    Accessible.name: "Open Clock, " + digits
    Accessible.onPressAction: togglePopup()
    Keys.onReturnPressed: togglePopup()
    Keys.onEnterPressed: togglePopup()
    Keys.onSpacePressed: togglePopup()

    function togglePopup() {
        ShellRegistry.toggleFromIsland("clockPopup", bar.screen, "clock");
    }

    onWallMinuteChanged: {
        if (!Timers.active && visible)
            clockSweep.restart();
    }

    SystemClock {
        id: clock
        precision: Settings.showSeconds ? SystemClock.Seconds : SystemClock.Minutes
    }

    TextMetrics {
        id: digitMetric
        text: "0"
        font.family: Theme.numeralFamily
        font.pixelSize: Theme.fontSizes.display.bar ?? 15
        font.weight: Theme.numeralWeight(Theme.fontSizes.display.bar ?? 15)
        font.features: ({ "tnum": 1 })
    }

    TextMetrics {
        id: wallWidthMetric
        text: root.widestWallTime
        font: digitMetric.font
    }

    TextMetrics {
        id: timerWidthMetric
        text: "99:59"
        font: digitMetric.font
    }

    Rectangle {
        anchors.fill: parent
        anchors.margins: -(Theme.layout.island?.hitOverhang ?? 4)
        radius: Theme.radius.control ?? 8
        color: clockMouse.containsMouse ? Theme.color.hover : "transparent"
        border.width: root.activeFocus ? Theme.hairlineWidth : 0
        border.color: Theme.color.text
    }

    Row {
        id: clockFace
        anchors.centerIn: parent

        Repeater {
            model: root.digits.length
            delegate: Text {
                required property int index
                text: root.digits[index] ?? ""
                color: root.showingTimer && Timers.paused ? Theme.color.textSecondary : Theme.color.text
                font: digitMetric.font
                textFormat: Text.PlainText
                horizontalAlignment: Text.AlignHCenter
                renderType: Text.NativeRendering
                Accessible.ignored: true
                opacity: {
                    if (!root.shimmering)
                        return 1;
                    const base = root.tokens.shimmerBaseOpacity ?? 0.9;
                    const distance = Math.abs(root.shimmerPosition - (x + width / 2) / clockFace.width);
                    const weight = Math.max(0, 1 - distance / root.band);
                    return base + (1 - base) * weight * weight * (3 - 2 * weight);
                }
            }
        }
    }

    MouseArea {
        id: clockMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.togglePopup()
    }

    NumberAnimation {
        id: clockSweep
        target: clockFace
        property: "opacity"
        from: 0.45
        to: 1.0
        duration: Theme.motion.clockSweep ?? 160
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Theme.curve("enter")
    }

    SequentialAnimation {
        running: root.shimmering
        loops: Animation.Infinite

        NumberAnimation {
            target: root
            property: "shimmerPosition"
            from: -root.band
            to: 1 + root.band
            duration: root.passMs
        }

        PauseAnimation { duration: Math.max(0, (root.tokens.shimmerPeriodMs ?? 6000) - root.passMs) }
    }
}
