import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules

// System monitor desktop widget:
// - 4x6: three separate cards, top-left in its cells (pixel-identical to original).
// - 2x2: compact flat surface card with CPU, GPU, RAM and battery meters.
// Only the active form is instantiated via Loader so 2x2 does not keep SysMonitorContent alive.
Item {
    id: root

    property string size: "4x6"
    property bool live: false

    readonly property bool isCompact: size === "2x2"
    readonly property var tok: Theme.component.desktopWidgets ?? ({})
    readonly property real pad: tok.pad ?? 14
    readonly property real innerGap: tok.innerGap ?? 8
    readonly property real tightGap: tok.tightGap ?? 4
    readonly property int meterRows: tok.sysMeterRows ?? 3

    // Clicks between the cards go through to the wallpaper in 4x6; whole card in 2x2.
    // Never null while loading: falls back to [root].
    readonly property var inputItems: {
        if (isCompact)
            return compactLoader.item ? [compactLoader.item] : [root];
        const c = fullLoader.item?.contentItem ?? null;
        return c ? [c.computeCard, c.memCard, c.procCard] : [root];
    }

    Loader {
        id: fullLoader
        active: !root.isCompact
        sourceComponent: fullComponent
    }

    Loader {
        id: compactLoader
        anchors.fill: parent
        active: root.isCompact
        sourceComponent: compactComponent
    }

    Component {
        id: fullComponent

        Item {
            readonly property alias contentItem: content
            width: Theme.component.sysMonitor?.width ?? 608
            height: Theme.component.sysMonitor?.heightDocked ?? 800

            SysMonitorContent {
                id: content
                anchors {
                    fill: parent
                    margins: Theme.component.sysMonitor?.outerPad ?? 12
                }
                framedCards: true
                compact: true
            }
        }
    }

    Component {
        id: compactComponent

        Rectangle {
            id: compactCard
            radius: Theme.radius.outer ?? 20
            color: Theme.color.surface
            border.width: Theme.hairlineWidth
            border.color: Theme.color.hairline

            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton
                cursorShape: Qt.PointingHandCursor
                onClicked: ShellRegistry.toggleFromIsland("sysMonitorPopup", root.Window.window?.screen ?? null)
            }

            ColumnLayout {
                anchors {
                    fill: parent
                    margins: root.pad
                }
                spacing: root.innerGap

                RowLayout {
                    Layout.fillWidth: true
                    spacing: root.tightGap

                    Text {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: "SYSTEM"
                        textFormat: Text.PlainText
                        color: Theme.color.textMuted
                        font.family: Theme.font.mono
                        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                        font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                        renderType: Text.NativeRendering
                    }

                    Text {
                        text: SysStats.cpuTempReady ? `${SysStats.cpuTempC}°` : ""
                        textFormat: Text.PlainText
                        color: Theme.color.textSecondary
                        font.family: Theme.font.mono
                        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                        font.features: ({ "tnum": 1 })
                        renderType: Text.NativeRendering
                    }
                }

                // Meters spread across the free height: label + value above each 3-row dot meter.
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: root.innerGap

                    Item { Layout.fillHeight: true }

                    // CPU
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: root.tightGap

                        RowLayout {
                            Layout.fillWidth: true

                            Text {
                                Layout.fillWidth: true
                                text: "CPU"
                                textFormat: Text.PlainText
                                color: Theme.color.textSecondary
                                font.family: Theme.font.mono
                                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                                font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                                renderType: Text.NativeRendering
                            }

                            Text {
                                text: `${SysStats.cpuPct}%`
                                textFormat: Text.PlainText
                                color: Theme.color.text
                                font.family: Theme.font.mono
                                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                                font.features: ({ "tnum": 1 })
                                renderType: Text.NativeRendering
                            }
                        }

                        DotGrid {
                            Layout.fillWidth: true
                            Layout.preferredWidth: 0
                            implicitWidth: 0
                            cols: Math.max(1, Math.floor(width / pitch))
                            rows: root.meterRows
                            pitch: Theme.dots.specs?.bar?.pitch ?? 4
                            dotSize: Theme.dots.specs?.bar?.size ?? 2
                            round: false
                            accentColor: Theme.color.accent
                            revision: Math.round(SysStats.cpuPct * cols / 100)
                            lit: (x, y) => x < revision ? 1 : 0
                        }
                    }

                    Item {
                        visible: SysStats.gpuName.length > 0
                        Layout.fillHeight: true
                    }

                    // GPU
                    ColumnLayout {
                        visible: SysStats.gpuName.length > 0
                        Layout.fillWidth: true
                        spacing: root.tightGap

                        RowLayout {
                            Layout.fillWidth: true

                            Text {
                                Layout.fillWidth: true
                                text: "GPU"
                                textFormat: Text.PlainText
                                color: Theme.color.textSecondary
                                font.family: Theme.font.mono
                                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                                font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                                renderType: Text.NativeRendering
                            }

                            Text {
                                text: SysStats.gpuReady ? `${SysStats.gpuPct}%` : (SysStats.gpuAsleep ? "SLP" : "–")
                                textFormat: Text.PlainText
                                color: SysStats.gpuReady ? Theme.color.text : Theme.color.textMuted
                                font.family: Theme.font.mono
                                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                                font.features: ({ "tnum": 1 })
                                renderType: Text.NativeRendering
                            }
                        }

                        DotGrid {
                            Layout.fillWidth: true
                            Layout.preferredWidth: 0
                            implicitWidth: 0
                            cols: Math.max(1, Math.floor(width / pitch))
                            rows: root.meterRows
                            pitch: Theme.dots.specs?.bar?.pitch ?? 4
                            dotSize: Theme.dots.specs?.bar?.size ?? 2
                            round: false
                            accentColor: Theme.color.accent
                            revision: SysStats.gpuReady ? Math.round(SysStats.gpuPct * cols / 100) : 0
                            lit: (x, y) => x < revision ? 1 : 0
                        }
                    }

                    Item { Layout.fillHeight: true }

                    // RAM
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: root.tightGap

                        RowLayout {
                            Layout.fillWidth: true

                            Text {
                                Layout.fillWidth: true
                                text: "RAM"
                                textFormat: Text.PlainText
                                color: Theme.color.textSecondary
                                font.family: Theme.font.mono
                                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                                font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                                renderType: Text.NativeRendering
                            }

                            Text {
                                text: `${SysStats.ramPct}%`
                                textFormat: Text.PlainText
                                color: Theme.color.text
                                font.family: Theme.font.mono
                                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                                font.features: ({ "tnum": 1 })
                                renderType: Text.NativeRendering
                            }
                        }

                        DotGrid {
                            Layout.fillWidth: true
                            Layout.preferredWidth: 0
                            implicitWidth: 0
                            cols: Math.max(1, Math.floor(width / pitch))
                            rows: root.meterRows
                            pitch: Theme.dots.specs?.bar?.pitch ?? 4
                            dotSize: Theme.dots.specs?.bar?.size ?? 2
                            round: false
                            accentColor: Theme.color.accent
                            revision: Math.round(SysStats.ramPct * cols / 100)
                            lit: (x, y) => x < revision ? 1 : 0
                        }
                    }

                    Item { Layout.fillHeight: true }
                }

                HDivider {
                    visible: Power.ready
                }

                // Battery row
                RowLayout {
                    visible: Power.ready
                    Layout.fillWidth: true
                    spacing: root.innerGap

                    BatteryChargeMeter {
                        id: chargeMeter
                        Layout.alignment: Qt.AlignVCenter
                    }

                    Item { Layout.fillWidth: true }

                    ColumnLayout {
                        Layout.alignment: Qt.AlignVCenter
                        spacing: 1

                        Text {
                            Layout.alignment: Qt.AlignRight
                            text: Power.ready ? `${Power.percentage}%` : "AC"
                            textFormat: Text.PlainText
                            color: Theme.color.text
                            font.family: Theme.font.display
                            font.pixelSize: Theme.fontSizes.display.bar ?? 15
                            font.bold: true
                            font.features: ({ "tnum": 1 })
                            renderType: Text.NativeRendering
                        }

                        RowLayout {
                            Layout.alignment: Qt.AlignRight
                            spacing: root.tightGap

                            Icon {
                                visible: chargeMeter.statusIcon.length > 0
                                name: chargeMeter.statusIcon
                                size: root.tok.smallIconSize ?? 14
                                color: chargeMeter.statusColor
                            }

                            Text {
                                elide: Text.ElideRight
                                text: Power.shortTimeLabel
                                textFormat: Text.PlainText
                                color: Theme.color.textMuted
                                font.family: Theme.font.mono
                                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                                font.features: ({ "tnum": 1 })
                                renderType: Text.NativeRendering
                            }
                        }
                    }
                }
            }
        }
    }
}
