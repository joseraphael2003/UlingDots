import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules

// Desktop Clock & World widget (2x1, 2x2).
// 2x1: hero time + date/week + vertical divider + next alarm (or week number when none).
// 2x2: hero time + UTC offset + up to 3 world clocks with equal divider gaps.
WidgetCard {
    id: root

    property string size: "2x1"
    property bool live: false

    readonly property bool isLarge: size === "2x2"
    readonly property bool compact: Theme.textScale >= 1.2
    readonly property var tok: Theme.component.desktopWidgets ?? ({})
    readonly property real pad: tok.pad ?? 14
    readonly property real innerGap: tok.innerGap ?? 8
    readonly property real tightGap: tok.tightGap ?? 4
    readonly property real alarmColWidth: tok.clockAlarmCol ?? 94
    readonly property real divGap: compact ? (tok.clockDividerGapCompact ?? 11) : (tok.clockDividerGap ?? 14)

    readonly property date now: ShellRegistry.now
    readonly property string fullTime: TimeFormat.time(now, false)
    readonly property string timeText: Settings.use12Hour ? fullTime.replace(/\s*(AM|PM)$/i, "") : fullTime
    readonly property string ampmText: {
        if (!Settings.use12Hour)
            return "";
        const m = fullTime.match(/(AM|PM)$/i);
        return m ? m[1].toUpperCase() : "";
    }
    readonly property string dateText: Qt.formatDate(now, "ddd, MMM d").toUpperCase()
    readonly property string weekText: "W" + String(root._isoWeek(now)).padStart(2, "0")
    readonly property var worldRows: WorldClock.rows.slice(0, 3)
    readonly property var nextAlarm: root._findNextAlarm(Timers.alarms, now)

    readonly property real heroSize: isLarge
        ? (compact ? (tok.clockHeroLargeCompact ?? 44) : (tok.clockHeroLarge ?? 50))
        : (compact ? (tok.clockHeroWideCompact ?? 36) : (tok.clockHeroWide ?? 42))

    function _isoWeek(d) {
        const tmp = new Date(Date.UTC(d.getFullYear(), d.getMonth(), d.getDate()));
        const dayNum = tmp.getUTCDay() || 7;
        tmp.setUTCDate(tmp.getUTCDate() + 4 - dayNum);
        const yearStart = new Date(Date.UTC(tmp.getUTCFullYear(), 0, 1));
        return Math.ceil((((tmp - yearStart) / 86400000) + 1) / 7);
    }

    function _formatOffset(hours) {
        if (hours === null || hours === undefined || !isFinite(hours))
            return "";
        if (Math.abs(hours) < 0.001)
            return "0h";
        const sign = hours < 0 ? "\u2212" : "+";
        const abs = Math.abs(hours);
        const num = Math.abs(abs - Math.round(abs)) < 0.001 ? String(Math.round(abs)) : String(Number(abs.toFixed(1)));
        return sign + num + "h";
    }

    function _isDaytime(timeStr) {
        if (!timeStr)
            return true;
        const m = String(timeStr).match(/^(\d{1,2}):(\d{2})/);
        if (!m)
            return true;
        let h = Number(m[1]);
        if (/PM$/i.test(timeStr) && h < 12)
            h += 12;
        if (/AM$/i.test(timeStr) && h === 12)
            h = 0;
        return h >= 6 && h < 18;
    }

    function _findNextAlarm(list, nowDate) {
        if (!list || list.length === 0)
            return null;
        const nowMs = nowDate.getTime();
        let best = null;
        let bestMs = Infinity;
        for (let i = 0; i < list.length; i++) {
            const alarm = list[i];
            if (!alarm || !alarm.enabled || !alarm.time)
                continue;
            const hh = Number(alarm.time.slice(0, 2));
            const mm = Number(alarm.time.slice(3, 5));
            if (isNaN(hh) || isNaN(mm))
                continue;
            const days = Array.isArray(alarm.days) ? alarm.days : [];
            for (let off = 0; off <= 7; off++) {
                const cand = new Date(nowDate.getFullYear(), nowDate.getMonth(), nowDate.getDate() + off, hh, mm, 0, 0);
                const weekday = cand.getDay() === 0 ? 6 : cand.getDay() - 1;
                if (days.length > 0 && !days.includes(weekday))
                    continue;
                const ms = cand.getTime();
                if (ms > nowMs && ms < bestMs) {
                    bestMs = ms;
                    best = { time: TimeFormat.time(cand, false), label: alarm.label || "Alarm" };
                    break;
                }
            }
        }
        return best;
    }

    onClicked: ShellRegistry.toggleFromIsland("clockPopup", root.Window.window?.screen ?? null)

    // 2x1 Layout
    RowLayout {
        visible: !root.isLarge
        anchors {
            fill: parent
            margins: root.pad
        }
        spacing: 0

        FontMetrics {
            id: heroFm
            font.family: Theme.numeralFamily
            font.pixelSize: root.heroSize
            font.weight: Theme.numeralWeight(root.heroSize)
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.rightMargin: Theme.space.scale?.[2] ?? 12
            Layout.bottomMargin: Math.max(0, Math.round(heroFm.ascent - (heroFm.boundingRect("0").height)))
            spacing: 6

            Item { Layout.fillHeight: true }

            RowLayout {
                Layout.fillWidth: true
                spacing: root.tightGap

                Text {
                    Layout.alignment: Qt.AlignBaseline
                    text: root.timeText
                    textFormat: Text.PlainText
                    color: Theme.color.text
                    font.family: Theme.numeralFamily
                    font.pixelSize: root.heroSize
                    font.weight: Theme.numeralWeight(root.heroSize)
                    font.letterSpacing: root.heroSize * (Theme.tracking.tight ?? -0.02)
                    font.features: ({ "tnum": 1 })
                    lineHeight: 0.9
                    renderType: Text.NativeRendering
                }

                Text {
                    visible: root.ampmText.length > 0
                    Layout.alignment: Qt.AlignBaseline
                    text: root.ampmText
                    textFormat: Text.PlainText
                    color: Theme.color.textMuted
                    font.family: Theme.font.mono
                    font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                    font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                    lineHeight: 1.0
                    renderType: Text.NativeRendering
                }

                Item { Layout.fillWidth: true }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                Text {
                    elide: Text.ElideRight
                    text: root.dateText
                    textFormat: Text.PlainText
                    color: Theme.color.textMuted
                    font.family: Theme.font.mono
                    font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                    font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                    font.features: ({ "tnum": 1 })
                    lineHeight: 1.0
                    renderType: Text.NativeRendering
                }

                Rectangle {
                    visible: root.nextAlarm !== null
                    implicitWidth: weekPillText.implicitWidth + 8
                    implicitHeight: weekPillText.implicitHeight + 4
                    radius: Theme.radius.keycap ?? 5
                    color: Theme.color.tile
                    border.width: Theme.hairlineWidth
                    border.color: Theme.color.hairline

                    Text {
                        id: weekPillText
                        anchors.centerIn: parent
                        text: root.weekText
                        textFormat: Text.PlainText
                        color: Theme.color.textSecondary
                        font.family: Theme.font.mono
                        font.pixelSize: Math.max(8, (Theme.fontSizes.mono.caption ?? 10) - 1)
                        font.features: ({ "tnum": 1 })
                        lineHeight: 1.0
                        renderType: Text.NativeRendering
                    }
                }

                Item { Layout.fillWidth: true }
            }

            Item { Layout.fillHeight: true }
        }

        Rectangle {
            Layout.fillHeight: true
            Layout.preferredWidth: Theme.hairlineWidth
            color: Theme.color.divider
        }

        ColumnLayout {
            Layout.preferredWidth: root.alarmColWidth
            Layout.fillHeight: true
            Layout.leftMargin: Theme.space.scale?.[2] ?? 12
            spacing: root.tightGap

            Item { Layout.fillHeight: true }

            Text {
                Layout.fillWidth: true
                elide: Text.ElideRight
                text: root.nextAlarm ? (root.compact ? "ALARM" : "NEXT ALARM") : "WEEK"
                textFormat: Text.PlainText
                color: Theme.color.textMuted
                font.family: Theme.font.mono
                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                lineHeight: 1.0
                renderType: Text.NativeRendering
            }

            Text {
                Layout.fillWidth: true
                elide: Text.ElideRight
                text: root.nextAlarm ? root.nextAlarm.time : root.weekText
                textFormat: Text.PlainText
                color: Theme.color.text
                font.family: Theme.font.mono
                font.pixelSize: Math.round((root.tok.clockAlarmTimeSize ?? 16) * Theme.textScale)
                font.weight: Font.Bold
                font.features: ({ "tnum": 1 })
                lineHeight: 1.1
                renderType: Text.NativeRendering
            }

            Text {
                Layout.fillWidth: true
                elide: Text.ElideRight
                text: root.nextAlarm ? root.nextAlarm.label : (WorldClock.utcOffsetLabel || "")
                textFormat: Text.PlainText
                color: Theme.color.textSecondary
                font.family: Theme.font.ui
                font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                lineHeight: 1.1
                renderType: Text.NativeRendering
            }

            Item { Layout.fillHeight: true }
        }
    }

    // 2x2 Layout
    ColumnLayout {
        visible: root.isLarge
        anchors {
            fill: parent
            margins: root.pad
        }
        spacing: 0

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 5

            RowLayout {
                Layout.fillWidth: true
                spacing: root.tightGap

                Text {
                    Layout.alignment: Qt.AlignBaseline
                    text: root.timeText
                    textFormat: Text.PlainText
                    color: Theme.color.text
                    font.family: Theme.numeralFamily
                    font.pixelSize: root.heroSize
                    font.weight: Theme.numeralWeight(root.heroSize)
                    font.letterSpacing: root.heroSize * (Theme.tracking.tight ?? -0.02)
                    font.features: ({ "tnum": 1 })
                    lineHeight: 0.9
                    renderType: Text.NativeRendering
                }

                Text {
                    visible: root.ampmText.length > 0
                    Layout.alignment: Qt.AlignBaseline
                    text: root.ampmText
                    textFormat: Text.PlainText
                    color: Theme.color.textMuted
                    font.family: Theme.font.mono
                    font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                    font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                    lineHeight: 1.0
                    renderType: Text.NativeRendering
                }

                Item { Layout.fillWidth: true }

                Text {
                    visible: WorldClock.utcOffsetLabel.length > 0
                    Layout.alignment: Qt.AlignBaseline
                    text: WorldClock.utcOffsetLabel
                    textFormat: Text.PlainText
                    color: Theme.color.textMuted
                    font.family: Theme.font.mono
                    font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                    font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                    font.features: ({ "tnum": 1 })
                    lineHeight: 1.0
                    renderType: Text.NativeRendering
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                Text {
                    elide: Text.ElideRight
                    text: root.dateText
                    textFormat: Text.PlainText
                    color: Theme.color.textMuted
                    font.family: Theme.font.mono
                    font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                    font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                    font.features: ({ "tnum": 1 })
                    lineHeight: 1.0
                    renderType: Text.NativeRendering
                }

                Rectangle {
                    implicitWidth: weekPill2.implicitWidth + 8
                    implicitHeight: weekPill2.implicitHeight + 4
                    radius: Theme.radius.keycap ?? 5
                    color: Theme.color.tile
                    border.width: Theme.hairlineWidth
                    border.color: Theme.color.hairline

                    Text {
                        id: weekPill2
                        anchors.centerIn: parent
                        text: root.weekText
                        textFormat: Text.PlainText
                        color: Theme.color.textSecondary
                        font.family: Theme.font.mono
                        font.pixelSize: Math.max(8, (Theme.fontSizes.mono.caption ?? 10) - 1)
                        font.features: ({ "tnum": 1 })
                        lineHeight: 1.0
                        renderType: Text.NativeRendering
                    }
                }

                Item { Layout.fillWidth: true }
            }
        }

        HDivider {
            Layout.topMargin: root.divGap
            Layout.bottomMargin: root.divGap
        }

        Repeater {
            model: root.worldRows

            ColumnLayout {
                required property var modelData
                required property int index
                Layout.fillWidth: true
                spacing: 0

                HDivider {
                    visible: index > 0
                    Layout.topMargin: root.divGap
                    Layout.bottomMargin: root.divGap
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: root.innerGap

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2

                        Text {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            maximumLineCount: 1
                            text: modelData.label
                            textFormat: Text.PlainText
                            color: Theme.color.text
                            font.family: Theme.font.ui
                            font.pixelSize: Theme.fontSizes.ui.body ?? 13
                            font.weight: Font.Medium
                            lineHeight: 1.15
                            renderType: Text.NativeRendering
                        }

                        RowLayout {
                            spacing: root.tightGap

                            Icon {
                                name: root._isDaytime(modelData.time) ? "wb_sunny" : "nights_stay"
                                size: 12
                                color: Theme.color.textMuted
                            }

                            Text {
                                text: root._formatOffset(modelData.offsetHours)
                                textFormat: Text.PlainText
                                color: Theme.color.textMuted
                                font.family: Theme.font.mono
                                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                                font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                                font.features: ({ "tnum": 1 })
                                lineHeight: 1.0
                                renderType: Text.NativeRendering
                            }
                        }
                    }

                    Text {
                        text: modelData.time
                        textFormat: Text.PlainText
                        color: Theme.color.text
                        font.family: Theme.font.mono
                        font.pixelSize: Theme.fontSizes.mono.body ?? 12
                        font.features: ({ "tnum": 1 })
                        lineHeight: 1.0
                        renderType: Text.NativeRendering
                    }
                }
            }
        }

        Item {
            visible: root.worldRows.length === 0
            Layout.fillWidth: true
            Layout.fillHeight: true

            Text {
                anchors.centerIn: parent
                text: "No world clocks"
                textFormat: Text.PlainText
                color: Theme.color.textMuted
                font.family: Theme.font.ui
                font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                renderType: Text.NativeRendering
            }
        }

        Item { Layout.fillHeight: true }
    }
}
