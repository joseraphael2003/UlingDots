import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules

// Desktop Clock & World widget (2x1, 2x2).
// Click opens ClockPopup on the current screen; right-click passes through.
Rectangle {
    id: root

    property string size: "2x1"
    property bool live: false

    readonly property bool isLarge: size === "2x2"
    readonly property var tok: Theme.component.desktopWidgets ?? ({})
    readonly property real pad: tok.pad ?? 14
    readonly property real innerGap: tok.innerGap ?? 8
    readonly property real tightGap: tok.tightGap ?? 4
    readonly property real worldRowHeight: Math.round((tok.clockWorldRowHeight ?? 40) * Theme.textScale)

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
    readonly property var worldRows: WorldClock.rows.slice(0, 3)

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

    radius: Theme.radius.outer ?? 20
    color: Theme.color.surface
    border.width: Theme.hairlineWidth
    border.color: Theme.color.hairline

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton
        cursorShape: Qt.PointingHandCursor
        onClicked: ShellRegistry.toggleFromIsland("clockPopup", root.Window.window?.screen ?? null)
    }

    ColumnLayout {
        anchors {
            fill: parent
            margins: root.pad
        }
        spacing: root.isLarge ? root.tightGap : root.innerGap

        // Hero time + date
        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: !root.isLarge
            spacing: root.tightGap

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: !root.isLarge
                visible: !root.isLarge
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: root.tightGap

                Text {
                    Layout.alignment: Qt.AlignBaseline
                    text: root.timeText
                    textFormat: Text.PlainText
                    color: Theme.color.text
                    font.family: Theme.font.display
                    font.pixelSize: root.isLarge
                        ? Math.round((Theme.fontSizes.display.hero ?? 56) * 0.86)
                        : (Theme.fontSizes.display.hero ?? 56)
                    font.letterSpacing: (Theme.fontSizes.display.hero ?? 56) * (Theme.tracking.tight ?? -0.02)
                    font.features: ({ "tnum": 1 })
                    lineHeight: 0.85
                    renderType: Text.NativeRendering
                }

                Text {
                    Layout.alignment: Qt.AlignBaseline
                    visible: root.ampmText.length > 0
                    text: root.ampmText
                    textFormat: Text.PlainText
                    color: Theme.color.textSecondary
                    font.family: Theme.font.mono
                    font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                    font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                    renderType: Text.NativeRendering
                }

                Item { Layout.fillWidth: true }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: root.innerGap

                Text {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: root.dateText
                    textFormat: Text.PlainText
                    color: Theme.color.textSecondary
                    font.family: Theme.font.mono
                    font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                    font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.date ?? 0.06)
                    font.features: ({ "tnum": 1 })
                    renderType: Text.NativeRendering
                }

                Text {
                    visible: root.isLarge && WorldClock.utcOffsetLabel.length > 0
                    text: WorldClock.utcOffsetLabel
                    textFormat: Text.PlainText
                    color: Theme.color.textMuted
                    font.family: Theme.font.mono
                    font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                    font.features: ({ "tnum": 1 })
                    renderType: Text.NativeRendering
                }
            }

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: !root.isLarge
                visible: !root.isLarge
            }
        }

        HDivider {
            visible: root.isLarge
        }

        // World clock rows (2x2)
        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: root.isLarge
            spacing: 0

            Repeater {
                model: root.worldRows

                Item {
                    id: worldRow
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.preferredHeight: root.worldRowHeight

                    RowLayout {
                        anchors.fill: parent
                        spacing: root.innerGap

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            spacing: 2

                            Text {
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                                text: worldRow.modelData.label ?? ""
                                textFormat: Text.PlainText
                                color: Theme.color.text
                                font.family: Theme.font.ui
                                font.pixelSize: Theme.fontSizes.ui.menu ?? 12
                                lineHeight: 1.05
                                renderType: Text.NativeRendering
                            }

                            Text {
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                                text: {
                                    const off = root._formatOffset(worldRow.modelData.offsetHours);
                                    const shift = worldRow.modelData.dayShift === 1 ? " · +1D"
                                        : worldRow.modelData.dayShift === -1 ? " · \u22121D" : "";
                                    return (off || worldRow.modelData.utcOffsetLabel || "–") + shift;
                                }
                                textFormat: Text.PlainText
                                color: Theme.color.textMuted
                                font.family: Theme.font.mono
                                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                                font.features: ({ "tnum": 1 })
                                lineHeight: 1.05
                                renderType: Text.NativeRendering
                            }
                        }

                        Text {
                            text: worldRow.modelData.time ?? "--:--"
                            textFormat: Text.PlainText
                            color: Theme.color.text
                            font.family: Theme.font.mono
                            font.pixelSize: Theme.fontSizes.mono.body ?? 12
                            font.features: ({ "tnum": 1 })
                            renderType: Text.NativeRendering
                        }
                    }
                }
            }

            Text {
                Layout.fillWidth: true
                Layout.fillHeight: true
                verticalAlignment: Text.AlignVCenter
                horizontalAlignment: Text.AlignHCenter
                visible: root.worldRows.length === 0
                text: "No world clocks"
                textFormat: Text.PlainText
                color: Theme.color.textMuted
                font.family: Theme.font.ui
                font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                renderType: Text.NativeRendering
            }

            Item {
                Layout.fillHeight: true
                visible: root.worldRows.length > 0 && root.worldRows.length < 3
            }
        }
    }
}
