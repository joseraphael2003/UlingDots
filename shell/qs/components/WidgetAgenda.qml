import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules

// Desktop Agenda widget (2x1, 2x2).
// Computes visible row count from available height so no row is ever clipped.
WidgetCard {
    id: root

    property string size: "2x1"
    property bool live: false

    readonly property bool isLarge: size === "2x2"
    readonly property bool compact: Theme.textScale >= 1.2
    readonly property var tok: Theme.component.desktopWidgets ?? ({})
    readonly property real pad: tok.pad ?? 14
    readonly property real innerGap: tok.innerGap ?? 8
    readonly property real stripeWidth: tok.agendaStripeWidth ?? 2
    readonly property real daySize: isLarge
        ? (compact ? (tok.agendaDaySizeLargeCompact ?? 30) : (tok.agendaDaySizeLarge ?? 36))
        : (compact ? (tok.agendaDaySizeSmallCompact ?? 20) : (tok.agendaDaySizeSmall ?? 24))
    readonly property real divGap: isLarge
        ? (compact ? (tok.agendaLargeDividerGapCompact ?? 8) : (tok.agendaLargeDividerGap ?? 9))
        : (compact ? (tok.agendaDividerGapCompact ?? 4) : (tok.agendaDividerGap ?? 5))
    readonly property real rowSpacing: isLarge ? 2 : 1
    readonly property real rowHeight: Math.ceil(titleMetrics.height + metaMetrics.height + rowSpacing)
    readonly property real divBlock: divGap * 2 + (Theme.hairlineWidth ?? 1)
    readonly property real headerHeight: Math.max(Math.ceil(root.daySize * 0.85), Math.ceil(headerMetrics.height))
    readonly property real availHeight: Math.max(0, (root.height > 0 ? root.height : (isLarge ? 300 : 144)) - pad * 2 - headerHeight - divBlock)
    readonly property int fitRows: availHeight >= rowHeight ? (1 + Math.floor((availHeight - rowHeight) / (rowHeight + divBlock))) : 0
    readonly property int maxRows: Math.max(0, Math.min(isLarge ? 4 : 2, fitRows))

    readonly property date todayDate: ShellRegistry.now
    readonly property var allUpcoming: {
        CalendarEvents._byDay;
        root.todayDate;
        return CalendarEvents.upcoming(root.maxRows + 99);
    }
    readonly property var events: allUpcoming.slice(0, root.maxRows)
    readonly property int overflowCount: Math.max(0, allUpcoming.length - events.length)
    readonly property bool hasErrors: CalendarEvents.errors.length > 0 || CalendarEvents.error.length > 0
    readonly property bool isLoading: !CalendarEvents.ready

    TextMetrics {
        id: headerMetrics
        text: "WEDNESDAY · SEPTEMBER"
        font.family: Theme.font.mono
        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
    }

    TextMetrics {
        id: titleMetrics
        text: "Sample event"
        font.family: Theme.font.ui
        font.pixelSize: Theme.fontSizes.ui.body ?? 13
        font.weight: Font.Medium
    }

    TextMetrics {
        id: metaMetrics
        text: "TODAY · 09:30"
        font.family: Theme.font.mono
        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
    }

    function _whenLabel(ev) {
        if (!ev)
            return "";
        if (ev.isRange)
            return ev.dayDiff === 0 ? `D${ev.rangeDay}/${ev.rangeDays}` : (ev.dayLabel || "");
        if (ev.allDay)
            return ev.dayDiff === 0 ? "ALL DAY" : (ev.dayLabel || "ALL DAY");
        const t = ev.start ? TimeFormat.time(new Date(ev.start)) : "";
        if (ev.dayDiff === 0)
            return t;
        return [ev.dayLabel || "", t].filter(Boolean).join(" · ");
    }

    function _metaLine(ev) {
        const when = root._whenLabel(ev);
        const loc = ev && ev.location ? String(ev.location).trim() : "";
        if (when && loc)
            return when + " · " + loc;
        return when || loc;
    }

    onClicked: ShellRegistry.toggleFromIsland("calendarPopup", root.Window.window?.screen ?? null)

    ColumnLayout {
        anchors {
            fill: parent
            margins: root.pad
        }
        spacing: 0

        // Single-line header: day number + WEEKDAY · MONTH + optional count / warning icon
        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: root.headerHeight
            spacing: root.innerGap

            Text {
                Layout.alignment: Qt.AlignBaseline
                text: String(root.todayDate.getDate())
                textFormat: Text.PlainText
                color: Theme.color.text
                font.family: Theme.numeralFamily
                font.pixelSize: root.daySize
                font.weight: Theme.numeralWeight(root.daySize)
                font.letterSpacing: root.daySize * (Theme.tracking.tight ?? -0.02)
                font.features: ({ "tnum": 1 })
                lineHeight: 0.85
                renderType: Text.NativeRendering
            }

            Text {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignBaseline
                elide: Text.ElideRight
                maximumLineCount: 1
                text: Qt.formatDate(root.todayDate, "dddd · MMMM").toUpperCase()
                textFormat: Text.PlainText
                color: Theme.color.textMuted
                font.family: Theme.font.mono
                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                lineHeight: 1.0
                renderType: Text.NativeRendering
            }

            Icon {
                visible: root.hasErrors
                Layout.alignment: Qt.AlignVCenter
                name: "warning"
                size: root.tok.smallIconSize ?? 14
                color: Theme.color.warning
            }

            Text {
                visible: !root.hasErrors && ((root.isLarge && !root.compact && root.events.length > 0) || (!root.isLarge && root.overflowCount > 0))
                Layout.alignment: Qt.AlignBaseline
                text: root.isLarge ? `${root.events.length} EVENT${root.events.length === 1 ? "" : "S"}` : `+${root.overflowCount}`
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

        HDivider {
            Layout.topMargin: root.divGap
            Layout.bottomMargin: root.divGap
        }

        Repeater {
            model: root.events

            ColumnLayout {
                required property var modelData
                required property int index
                readonly property string metaStr: root._metaLine(modelData)

                Layout.fillWidth: true
                spacing: 0

                HDivider {
                    visible: index > 0
                    Layout.topMargin: root.divGap
                    Layout.bottomMargin: root.divGap
                }

                RowLayout {
                    Layout.fillWidth: true
                    Layout.preferredHeight: root.rowHeight
                    spacing: root.innerGap

                    Rectangle {
                        Layout.alignment: Qt.AlignVCenter
                        width: root.stripeWidth
                        height: Math.max(12, root.rowHeight - 4)
                        radius: 1
                        color: Theme.color.calendar[modelData.category] ?? Theme.color.textMuted
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignVCenter
                        spacing: root.rowSpacing

                        Text {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            maximumLineCount: 1
                            text: modelData.title || "Untitled"
                            textFormat: Text.PlainText
                            color: Theme.color.text
                            font.family: Theme.font.ui
                            font.pixelSize: Theme.fontSizes.ui.body ?? 13
                            font.weight: Font.Medium
                            lineHeight: 1.0
                            renderType: Text.NativeRendering
                        }

                        Text {
                            visible: metaStr.length > 0
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            maximumLineCount: 1
                            text: metaStr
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
            }
        }

        Item {
            visible: root.events.length === 0
            Layout.fillWidth: true
            Layout.fillHeight: true

            Text {
                anchors.centerIn: parent
                text: root.isLoading ? "Loading calendar"
                    : CalendarEvents.refreshing && root.hasErrors ? "Refreshing calendar"
                    : root.hasErrors ? "Calendar unavailable"
                    : "No upcoming events"
                textFormat: Text.PlainText
                color: root.hasErrors && !root.isLoading ? Theme.color.warningText : Theme.color.textMuted
                font.family: Theme.font.ui
                font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                renderType: Text.NativeRendering
            }
        }

        Item { Layout.fillHeight: true }
    }
}
