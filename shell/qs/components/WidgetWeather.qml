import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules

// Desktop Weather widget (1x1, 2x1, 2x2).
// Click opens WeatherPopup, or Settings -> Weather when no location is configured.
WidgetCard {
    id: root

    property string size: "2x1"
    property bool live: false

    readonly property bool isSmall: size === "1x1"
    readonly property bool isLarge: size === "2x2"
    readonly property bool isWide: size === "2x1"
    readonly property bool compact: Theme.textScale >= 1.2
    readonly property var tok: Theme.component.desktopWidgets ?? ({})
    readonly property real pad: tok.pad ?? 14
    readonly property real innerGap: tok.innerGap ?? 8
    readonly property real tightGap: tok.tightGap ?? 4

    readonly property real glyphSize: isLarge
        ? (compact ? (tok.weatherGlyphSize2x2Compact ?? 54) : (tok.weatherGlyphSize2x2 ?? 62))
        : isWide ? (tok.weatherGlyphSize ?? 64)
        : (tok.weatherGlyphSizeTiny ?? 42)
    readonly property real heroSize: isLarge
        ? (compact ? (tok.weatherHeroLargeCompact ?? 34) : (tok.weatherHeroLarge ?? 38))
        : isWide ? (compact ? (tok.weatherHeroWideCompact ?? 32) : (tok.weatherHeroWide ?? 36))
        : (compact ? (tok.weatherHeroTinyCompact ?? 26) : (tok.weatherHeroTiny ?? 30))
    readonly property real divGap: compact ? (tok.wxDividerGapCompact ?? 10) : (tok.wxDividerGap ?? 12)
    readonly property real dayColWidth: compact ? (tok.wxDayColCompact ?? 36) : (tok.wxDayCol ?? 32)
    readonly property real tempColWidth: compact ? (tok.wxTempColCompact ?? 30) : (tok.wxTempCol ?? 26)

    readonly property string cityText: (Weather.city || "WEATHER").toUpperCase()
    readonly property string statusText: !Weather.hasLocation
        ? "NO LOCATION"
        : (Weather.loading && !Weather.hasData) ? "LOADING"
        : !Weather.hasData ? "UNAVAILABLE"
        : Weather.stale ? (Weather.updatedLabel || "STALE")
        : root.cityText
    readonly property var hourlyRows: Weather.hourly6.slice(0, 4)
    readonly property var dailyRows: Weather.daily.slice(0, compact ? 2 : 3)

    function openPopup() {
        if (!Weather.hasLocation && ShellRegistry.settingsWindow)
            ShellRegistry.settingsWindow.openPage("weather");
        else
            ShellRegistry.toggleFromIsland("weatherPopup", root.Window.window?.screen ?? null);
    }

    onClicked: root.openPopup()

    // Empty state: no location configured
    ColumnLayout {
        visible: !Weather.hasLocation
        anchors {
            fill: parent
            margins: root.pad
        }
        spacing: root.tightGap

        Item { Layout.fillHeight: true }

        Icon {
            Layout.alignment: Qt.AlignHCenter
            name: "location_on"
            size: Theme.iconSizes.page ?? 24
            color: Theme.color.textMuted
        }

        Text {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            text: "Set a location"
            textFormat: Text.PlainText
            color: Theme.color.textSecondary
            font.family: Theme.font.ui
            font.pixelSize: Theme.fontSizes.ui.caption ?? 11
            renderType: Text.NativeRendering
        }

        Text {
            visible: !root.isSmall
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            text: "Open Weather settings"
            textFormat: Text.PlainText
            color: Theme.color.textMuted
            font.family: Theme.font.mono
            font.pixelSize: Theme.fontSizes.mono.caption ?? 10
            renderType: Text.NativeRendering
        }

        Item { Layout.fillHeight: true }
    }

    // 1x1 Layout
    ColumnLayout {
        visible: Weather.hasLocation && root.isSmall
        anchors {
            fill: parent
            margins: root.pad
        }
        spacing: root.tightGap

        RowLayout {
            Layout.fillWidth: true
            spacing: root.tightGap

            Text {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
                text: Weather.hasData ? `${Weather.tempC}°` : "--°"
                textFormat: Text.PlainText
                color: Weather.stale ? Theme.color.textSecondary : Theme.color.text
                font.family: Theme.numeralFamily
                font.pixelSize: root.heroSize
                font.weight: Theme.numeralWeight(root.heroSize)
                font.letterSpacing: root.heroSize * (Theme.tracking.tight ?? -0.02)
                font.features: ({ "tnum": 1 })
                lineHeight: 0.95
                renderType: Text.NativeRendering
            }

            WeatherGlyph {
                Layout.alignment: Qt.AlignVCenter
                size: root.glyphSize
                iconName: Weather.iconName
                pattern: Weather.activeGlyphPattern
                cols: Theme.dots.grids?.tile ?? 13
                rows: Theme.dots.grids?.tile ?? 13
                pitch: Math.max(2, root.glyphSize / 16)
                dotSize: Math.max(1.5, root.glyphSize / 26)
                revision: (Weather.fetchedAtMs > 0 ? Math.round(Weather.fetchedAtMs / 1000) % 100000 : 1)
                    + (Weather.glyphKey.length * 7)
            }
        }

        Item { Layout.fillHeight: true }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2

            Text {
                Layout.fillWidth: true
                elide: Text.ElideRight
                maximumLineCount: 1
                text: Weather.hasData ? Weather.condition
                    : (Weather.loading ? "Loading" : "Unavailable")
                textFormat: Text.PlainText
                color: Weather.stale ? Theme.color.warningText : Theme.color.text
                font.family: Theme.font.ui
                font.pixelSize: Theme.fontSizes.ui.body ?? 13
                font.weight: Font.Medium
                lineHeight: 1.15
                renderType: Text.NativeRendering
            }

            Text {
                visible: Weather.hasData
                Layout.fillWidth: true
                elide: Text.ElideRight
                maximumLineCount: 1
                text: `H ${Weather.highC}° · L ${Weather.lowC}°`
                textFormat: Text.PlainText
                color: Theme.color.textSecondary
                font.family: Theme.font.mono
                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                font.features: ({ "tnum": 1 })
                lineHeight: 1.0
                renderType: Text.NativeRendering
            }
        }
    }

    // 2x1 Layout
    ColumnLayout {
        visible: Weather.hasLocation && root.isWide
        anchors {
            fill: parent
            margins: root.pad
        }
        spacing: root.tightGap

        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: Theme.space.scale?.[2] ?? 12

            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 0

                WidgetHeader {
                    title: root.statusText
                    titleColor: Weather.stale ? Theme.color.warningText : Theme.color.textMuted
                    statusIcon: Weather.stale ? "warning" : ""
                    statusColor: Theme.color.warning
                }

                Item { Layout.fillHeight: true }

                Text {
                    Layout.fillWidth: true
                    text: Weather.hasData ? `${Weather.tempC}°` : "--°"
                    textFormat: Text.PlainText
                    color: Weather.stale ? Theme.color.textSecondary : Theme.color.text
                    font.family: Theme.numeralFamily
                    font.pixelSize: root.heroSize
                    font.weight: Theme.numeralWeight(root.heroSize)
                    font.letterSpacing: root.heroSize * (Theme.tracking.tight ?? -0.02)
                    font.features: ({ "tnum": 1 })
                    lineHeight: 0.95
                    renderType: Text.NativeRendering
                }

                Item { Layout.fillHeight: true }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    Text {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        maximumLineCount: 1
                        text: Weather.hasData ? Weather.condition
                            : (Weather.loading ? "Loading weather" : "Weather unavailable")
                        textFormat: Text.PlainText
                        color: Theme.color.text
                        font.family: Theme.font.ui
                        font.pixelSize: Theme.fontSizes.ui.body ?? 13
                        lineHeight: 1.15
                        renderType: Text.NativeRendering
                    }

                    Text {
                        visible: Weather.hasData
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        maximumLineCount: 1
                        text: `H ${Weather.highC}° · L ${Weather.lowC}° · ${Weather.rainProb}% rain`
                        textFormat: Text.PlainText
                        color: Theme.color.textSecondary
                        font.family: Theme.font.mono
                        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                        font.features: ({ "tnum": 1 })
                        lineHeight: 1.0
                        renderType: Text.NativeRendering
                    }
                }
            }

            WeatherGlyph {
                Layout.alignment: Qt.AlignVCenter
                size: root.glyphSize
                iconName: Weather.iconName
                pattern: Weather.activeGlyphPattern
                cols: Theme.dots.grids?.tile ?? 13
                rows: Theme.dots.grids?.tile ?? 13
                pitch: root.tok.weatherGlyphPitch ?? 4
                dotSize: root.tok.weatherGlyphDot ?? 2.5
                revision: (Weather.fetchedAtMs > 0 ? Math.round(Weather.fetchedAtMs / 1000) % 100000 : 1)
                    + (Weather.glyphKey.length * 7)
            }
        }
    }

    // 2x2 Layout (New)
    ColumnLayout {
        visible: Weather.hasLocation && root.isLarge
        anchors {
            fill: parent
            margins: root.pad
        }
        spacing: 0

        RowLayout {
            Layout.fillWidth: true
            spacing: root.innerGap

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 3

                WidgetHeader {
                    title: root.statusText
                    titleColor: Weather.stale ? Theme.color.warningText : Theme.color.textMuted
                    statusIcon: Weather.stale ? "warning" : ""
                    statusColor: Theme.color.warning
                }

                Text {
                    Layout.fillWidth: true
                    text: Weather.hasData ? `${Weather.tempC}°` : "--°"
                    textFormat: Text.PlainText
                    color: Weather.stale ? Theme.color.textSecondary : Theme.color.text
                    font.family: Theme.numeralFamily
                    font.pixelSize: root.heroSize
                    font.weight: Theme.numeralWeight(root.heroSize)
                    font.letterSpacing: root.heroSize * (Theme.tracking.tight ?? -0.02)
                    font.features: ({ "tnum": 1 })
                    lineHeight: 0.95
                    renderType: Text.NativeRendering
                }

                Text {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    maximumLineCount: 1
                    text: Weather.hasData
                        ? `${Weather.condition} · H ${Weather.highC}° L ${Weather.lowC}°`
                        : (Weather.loading ? "Loading weather" : "Weather unavailable")
                    textFormat: Text.PlainText
                    color: Theme.color.textSecondary
                    font.family: Theme.font.ui
                    font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                    lineHeight: 1.15
                    renderType: Text.NativeRendering
                }
            }

            WeatherGlyph {
                Layout.alignment: Qt.AlignVCenter
                size: root.glyphSize
                iconName: Weather.iconName
                pattern: Weather.activeGlyphPattern
                cols: Theme.dots.grids?.tile ?? 13
                rows: Theme.dots.grids?.tile ?? 13
                pitch: Math.max(2.5, root.glyphSize / 16)
                dotSize: Math.max(2, root.glyphSize / 26)
                revision: (Weather.fetchedAtMs > 0 ? Math.round(Weather.fetchedAtMs / 1000) % 100000 : 1)
                    + (Weather.glyphKey.length * 7)
            }
        }

        HDivider {
            visible: root.hourlyRows.length > 0
            Layout.topMargin: root.divGap
            Layout.bottomMargin: root.divGap
        }

        RowLayout {
            visible: root.hourlyRows.length > 0
            Layout.fillWidth: true
            spacing: root.tightGap

            Repeater {
                model: root.hourlyRows

                ColumnLayout {
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.preferredWidth: 0
                    Layout.maximumWidth: Number.POSITIVE_INFINITY // a nested layout stops at its content's width otherwise
                    spacing: 3

                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: modelData.hourLabel
                        textFormat: Text.PlainText
                        color: Theme.color.textMuted
                        font.family: Theme.font.mono
                        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                        font.features: ({ "tnum": 1 })
                        lineHeight: 1.0
                        renderType: Text.NativeRendering
                    }

                    Icon {
                        Layout.alignment: Qt.AlignHCenter
                        name: (modelData.rainPct ?? 0) >= 40 ? "rainy" : Weather.iconName
                        size: Theme.iconSizes.menu ?? 16
                        color: Theme.color.textSecondary
                    }

                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: `${modelData.temp}°`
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

        HDivider {
            visible: root.dailyRows.length > 0
            Layout.topMargin: root.divGap
            Layout.bottomMargin: root.divGap
        }

        Repeater {
            model: root.dailyRows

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
                    spacing: 8

                    Text {
                        Layout.preferredWidth: root.dayColWidth
                        elide: Text.ElideRight
                        text: modelData.day
                        textFormat: Text.PlainText
                        color: Theme.color.textMuted
                        font.family: Theme.font.mono
                        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                        font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                        lineHeight: 1.0
                        renderType: Text.NativeRendering
                    }

                    Icon {
                        Layout.alignment: Qt.AlignVCenter
                        name: modelData.icon || "cloud"
                        size: root.tok.smallIconSize ?? 14
                        color: Theme.color.textSecondary
                    }

                    Text {
                        Layout.preferredWidth: root.tempColWidth
                        horizontalAlignment: Text.AlignRight
                        text: `${modelData.low}°`
                        textFormat: Text.PlainText
                        color: Theme.color.textSecondary
                        font.family: Theme.font.mono
                        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                        font.features: ({ "tnum": 1 })
                        lineHeight: 1.0
                        renderType: Text.NativeRendering
                    }

                    Meter {
                        Layout.fillWidth: true
                        Layout.preferredWidth: 0
                        implicitWidth: 0
                        rows: 1
                        range: true
                        tip: true
                        from: Math.max(0, Math.min(1, (modelData.startPct ?? 0) / 100))
                        to: Math.max(0, Math.min(1, (modelData.endPct ?? 100) / 100))
                        pitch: Theme.dots.specs?.bar?.pitch ?? 4
                        dotSize: Theme.dots.specs?.bar?.size ?? 2
                    }

                    Text {
                        Layout.preferredWidth: root.tempColWidth
                        horizontalAlignment: Text.AlignRight
                        text: `${modelData.high}°`
                        textFormat: Text.PlainText
                        color: Theme.color.text
                        font.family: Theme.font.mono
                        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                        font.features: ({ "tnum": 1 })
                        lineHeight: 1.0
                        renderType: Text.NativeRendering
                    }
                }
            }
        }

        Item { Layout.fillHeight: true }
    }
}
