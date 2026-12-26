import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules

// Desktop Agenda widget (2x1, 2x2).
// Shows next 2 (2x1) or 4 (2x2) events from CalendarEvents.upcoming(limit).
// Click opens CalendarPopup on the current screen; right-click passes through.
Rectangle {
    id: root

    property string size: "2x1"
    property bool live: false

    readonly property bool isLarge: size === "2x2"
    readonly property var tok: Theme.component.desktopWidgets ?? ({})
    readonly property real pad: tok.pad ?? 14
    readonly property real innerGap: tok.innerGap ?? 8
    readonly property real tightGap: tok.tightGap ?? 4
    readonly property real rowHeight: isLarge
        ? Math.round((tok.agendaRowHeight ?? 28) * (Theme.textScale > 1 ? 1.15 : 1))
        : (tok.agendaRowHeightSmall ?? 24)
    readonly property real stripeWidth: tok.agendaStripeWidth ?? 2
    readonly property real stripeInset: tok.agendaStripeInset ?? 4
    readonly property real timeWidth: Math.round((tok.agendaTimeWidth ?? 54) * Theme.textScale)
    readonly property int maxRows: isLarge ? 4 : 2

    readonly property date todayDate: ShellRegistry.now
    readonly property var events: {
        CalendarEvents._byDay;
        root.todayDate;
        return CalendarEvents.upcoming(root.maxRows);
    }
    readonly property bool hasErrors: CalendarEvents.errors.length > 0 || CalendarEvents.error.length > 0

    radius: Theme.radius.outer ?? 20
    color: Theme.color.surface
    border.width: Theme.hairlineWidth
    border.color: Theme.color.hairline

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton
        cursorShape: Qt.PointingHandCursor
        onClicked: ShellRegistry.toggleFromIsland("calendarPopup", root.Window.window?.screen ?? null)
    }

    ColumnLayout {
        anchors {
            fill: parent
            margins: root.pad
        }
        spacing: root.isLarge ? root.innerGap : root.tightGap

        // Header: dot-font day number + mono weekday/month
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: false
            spacing: root.innerGap

            Text {
                Layout.alignment: Qt.AlignBaseline
                text: String(root.todayDate.getDate())
                textFormat: Text.PlainText
                color: Theme.color.text
                font.family: Theme.font.display
                font.pixelSize: Theme.fontSizes.display.tile ?? 32
                font.letterSpacing: (Theme.fontSizes.display.tile ?? 32) * (Theme.tracking.tight ?? -0.02)
                font.features: ({ "tnum": 1 })
                lineHeight: 0.9
                renderType: Text.NativeRendering
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
                spacing: 1

                Text {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: Qt.formatDate(root.todayDate, "dddd").toUpperCase()
                    textFormat: Text.PlainText
                    color: Theme.color.textSecondary
                    font.family: Theme.font.mono
                    font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                    font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                    renderType: Text.NativeRendering
                }

                Text {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: Qt.formatDate(root.todayDate, "MMMM").toUpperCase()
                    textFormat: Text.PlainText
                    color: Theme.color.textMuted
                    font.family: Theme.font.mono
                    font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                    font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                    renderType: Text.NativeRendering
                }
            }

            Icon {
                visible: root.hasErrors
                name: "warning"
                size: Theme.iconSizes.menu ?? 16
                color: Theme.color.warning
            }
        }

        HDivider {}

        // Events list
        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: root.tightGap

            Repeater {
                model: root.events

                RowLayout {
                    id: evRow
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.preferredHeight: root.rowHeight
                    spacing: root.innerGap

                    Rectangle {
                        Layout.preferredWidth: root.stripeWidth
                        Layout.preferredHeight: evRow.height - root.stripeInset * 2
                        Layout.alignment: Qt.AlignVCenter
                        color: Theme.color.calendar[evRow.modelData.category] ?? Theme.color.textMuted
                    }

                    ColumnLayout {
                        Layout.preferredWidth: root.timeWidth
                        Layout.minimumWidth: root.timeWidth
                        Layout.maximumWidth: root.timeWidth
                        Layout.fillWidth: false
                        Layout.alignment: Qt.AlignVCenter
                        spacing: 0

                        Text {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            text: {
                                const ev = evRow.modelData;
                                if (ev.isRange)
                                    return ev.dayDiff === 0 ? `D${ev.rangeDay}/${ev.rangeDays}` : ev.dayLabel;
                                if (ev.allDay)
                                    return ev.dayDiff === 0 ? "ALL DAY" : ev.dayLabel;
                                if (ev.dayDiff === 0)
                                    return TimeFormat.time(new Date(ev.start));
                                return ev.dayLabel;
                            }
                            textFormat: Text.PlainText
                            color: Theme.color.textSecondary
                            font.family: Theme.font.mono
                            font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                            font.features: ({ "tnum": 1 })
                            lineHeight: 1.05
                            renderType: Text.NativeRendering
                        }

                        Text {
                            Layout.fillWidth: true
                            visible: root.isLarge && !evRow.modelData.allDay && !evRow.modelData.isRange && evRow.modelData.dayDiff > 0
                            elide: Text.ElideRight
                            text: TimeFormat.time(new Date(evRow.modelData.start))
                            textFormat: Text.PlainText
                            color: Theme.color.textMuted
                            font.family: Theme.font.mono
                            font.pixelSize: Math.max(8, (Theme.fontSizes.mono.caption ?? 10) - 1)
                            font.features: ({ "tnum": 1 })
                            lineHeight: 1.0
                            renderType: Text.NativeRendering
                        }
                    }

                    Text {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        horizontalAlignment: Text.AlignLeft
                        elide: Text.ElideRight
                        maximumLineCount: 1
                        text: String(evRow.modelData.title ?? "").replace(/[\r\n]+/g, " ")
                        textFormat: Text.PlainText
                        color: Theme.color.text
                        font.family: Theme.font.ui
                        font.pixelSize: Theme.fontSizes.ui.menu ?? 12
                        renderType: Text.NativeRendering
                    }
                }
            }

            Text {
                Layout.fillWidth: true
                Layout.fillHeight: true
                visible: root.events.length === 0
                verticalAlignment: Text.AlignVCenter
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                maximumLineCount: 2
                elide: Text.ElideRight
                text: !CalendarEvents.ready ? "Loading..."
                    : (CalendarEvents.error.length > 0 ? CalendarEvents.error : "Nothing coming up")
                textFormat: Text.PlainText
                color: Theme.color.textMuted
                font.family: Theme.font.ui
                font.pixelSize: Theme.fontSizes.ui.menu ?? 12
                renderType: Text.NativeRendering
            }

            Text {
                Layout.fillWidth: true
                visible: root.events.length > 0 && CalendarEvents.error.length > 0
                elide: Text.ElideRight
                text: CalendarEvents.error
                textFormat: Text.PlainText
                color: Theme.color.textSecondary
                font.family: Theme.font.mono
                font.pixelSize: Math.max(8, (Theme.fontSizes.mono.caption ?? 10) - 1)
                renderType: Text.NativeRendering
            }

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
            }
        }
    }
}
