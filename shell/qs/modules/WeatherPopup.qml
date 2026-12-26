import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.services
import qs.components

// Weather popup anchored centered below the centre top island, matching mockup 09-weather.html.
PanelWindow {
    id: root

    property bool shown: false

    readonly property real panelWidth: Theme.component.weather?.width ?? 360
    readonly property real panelPad: Theme.component.weather?.pad ?? 12
    readonly property real panelGap: Theme.component.weather?.gap ?? 12
    readonly property real circleSize: Theme.component.weather?.glyphCircleSize ?? 80
    readonly property int sparkCols: Theme.component.weather?.sparkCols ?? 83
    readonly property int sparkRows: Theme.component.weather?.sparkRows ?? 6
    readonly property int rangeCols: Theme.component.weather?.rangeCols ?? 34
    readonly property int statLabelSize: Theme.component.weather?.statLabelSize ?? 9
    readonly property real topOffset: (Theme.layout.island?.topGap ?? 6)
        + (Theme.layout.island?.height ?? 28)
        + (Theme.layout.popup?.gapBelowIsland ?? 8)
    readonly property int shadowBlur: Theme.elevation.popupShadow?.blur ?? 24
    readonly property int shadowOffsetY: Theme.elevation.popupShadow?.y ?? 8
    readonly property int topShadowPad: Math.min(shadowBlur, Math.round(topOffset))
    readonly property int bottomShadowPad: shadowBlur + shadowOffsetY

    function open() {
        Weather.refreshIfStale();
        shown = true;
    }

    function close() {
        shown = false;
    }

    function toggle() {
        if (shown)
            close();
        else
            open();
    }

    onShownChanged: {
        if (shown)
            Qt.callLater(() => keyScope.forceActiveFocus());
    }

    Component.onCompleted: ShellRegistry.weatherPopup = root
    Component.onDestruction: {
        if (ShellRegistry.weatherPopup === root)
            ShellRegistry.weatherPopup = null;
    }

    visible: shown
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "uling-dots-popup-weather"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: root.shown ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    anchors.top: true
    margins.top: Math.round(topOffset) - topShadowPad
    implicitWidth: Math.ceil(panelWidth + shadowBlur * 2)
    implicitHeight: Math.ceil(panel.height + topShadowPad + bottomShadowPad)

    Region { id: emptyMask }
    Region { id: panelMask; item: panel }
    mask: root.visible ? panelMask : emptyMask

    HyprlandFocusGrab {
        id: focusGrab
        active: root.visible && !Capture.active
        windows: [root]
        onCleared: {
            if (root.shown)
                root.close();
        }
    }

    Item {
        id: keyScope
        anchors.fill: parent
        focus: root.visible
        Keys.onEscapePressed: root.close()

        RectangularShadow {
            anchors.fill: panel
            offset: Qt.vector2d(0, root.shadowOffsetY)
            blur: root.shadowBlur
            radius: panel.radius
            color: Theme.popupShadowColor
        }

        Rectangle {
            id: panel
            x: root.shadowBlur
            y: root.topShadowPad
            width: root.panelWidth
            height: contentLoader.item ? Math.ceil(contentLoader.item.desiredHeight) : 1
            radius: Theme.radius.outer ?? 20
            color: Theme.color.surface
            border.width: Theme.hairlineWidth
            border.color: Theme.color.hairline
            clip: true

            Loader {
                id: contentLoader
                anchors.fill: parent
                active: root.shown
                sourceComponent: weatherContent
            }
        }
    }

    Component {
        id: weatherContent

        Item {
            readonly property real desiredHeight: mainCol.implicitHeight + root.panelPad * 2

            ColumnLayout {
                id: mainCol
                anchors {
                    fill: parent
                    margins: root.panelPad
                }
                spacing: root.panelGap

            // Header: city + region on left, update timestamp / stale indicator on right
            RowLayout {
                visible: Weather.hasLocation
                Layout.fillWidth: true
                Layout.leftMargin: 2
                Layout.rightMargin: 2
                spacing: 8

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    Text {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: Weather.city
                        textFormat: Text.PlainText
                        color: Theme.color.text
                        font.family: Theme.font.ui
                        font.pixelSize: Theme.fontSizes.ui.title ?? 15
                        lineHeight: 1.2
                        renderType: Text.NativeRendering
                    }

                    Text {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: Weather.regionLabel
                        textFormat: Text.PlainText
                        color: Theme.color.textMuted
                        font.family: Theme.font.mono
                        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                        font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                        lineHeight: 1.0
                        renderType: Text.NativeRendering
                    }
                }

                Text {
                    text: Weather.updatedLabel
                    textFormat: Text.PlainText
                    color: Weather.stale ? Theme.color.warning : Theme.color.textSecondary
                    font.family: Theme.font.mono
                    font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                    font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                    font.features: ({ "tnum": 1 })
                    lineHeight: 1.0
                    renderType: Text.NativeRendering

                    MouseArea {
                        anchors.fill: parent
                        anchors.margins: -6
                        cursorShape: Qt.PointingHandCursor
                        onClicked: Weather.fetch()
                    }
                }
            }

            HDivider {
                visible: Weather.hasLocation
            }

            // Empty state when no location is configured
            ColumnLayout {
                visible: !Weather.hasLocation
                Layout.fillWidth: true
                Layout.leftMargin: 2
                Layout.rightMargin: 2
                Layout.topMargin: 12
                Layout.bottomMargin: 12
                spacing: 10

                Icon {
                    Layout.alignment: Qt.AlignHCenter
                    name: "location_on"
                    size: Theme.iconSizes.control ?? 20
                    color: Theme.color.textMuted
                }

                Text {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    text: "Set a location"
                    textFormat: Text.PlainText
                    color: Theme.color.text
                    font.family: Theme.font.ui
                    font.pixelSize: Theme.fontSizes.ui.title ?? 15
                    renderType: Text.NativeRendering
                }

                Text {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    text: "Choose a city in Settings to see the current conditions and forecast."
                    textFormat: Text.PlainText
                    color: Theme.color.textSecondary
                    font.family: Theme.font.ui
                    font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                    lineHeight: 1.25
                    renderType: Text.NativeRendering
                }

                PillButton {
                    Layout.alignment: Qt.AlignHCenter
                    variant: "primary"
                    text: "Open Weather settings"
                    onClicked: {
                        root.close();
                        ShellRegistry.settingsWindow?.openPage("weather");
                    }
                }
            }

            // Hero: dot-font temperature + condition + H/L on left; 13x13 dot glyph circle on right
            ColumnLayout {
                visible: Weather.hasLocation
                Layout.fillWidth: true
                spacing: 10

                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 2
                    Layout.rightMargin: 2
                    spacing: 12

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Text {
                            Layout.fillWidth: true
                            text: Weather.hasData ? `${Weather.tempC}°` : "--°"
                            textFormat: Text.PlainText
                            color: Theme.color.text
                            font.family: Theme.font.display
                            font.pixelSize: Theme.fontSizes.display.hero ?? 56
                            font.letterSpacing: (Theme.fontSizes.display.hero ?? 56) * (Theme.tracking.tight ?? -0.02)
                            font.features: ({ "tnum": 1 })
                            lineHeight: 0.86
                            renderType: Text.NativeRendering
                        }

                        Text {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            text: Weather.condition
                            textFormat: Text.PlainText
                            color: Theme.color.text
                            font.family: Theme.font.ui
                            font.pixelSize: Theme.fontSizes.ui.body ?? 13
                            lineHeight: 1.25
                            renderType: Text.NativeRendering
                        }

                        Text {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            text: Weather.hasData ? `H ${Weather.highC}° · L ${Weather.lowC}°` : "H --° · L --°"
                            textFormat: Text.PlainText
                            color: Theme.color.textSecondary
                            font.family: Theme.font.mono
                            font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                            font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                            font.features: ({ "tnum": 1 })
                            lineHeight: 1.0
                            renderType: Text.NativeRendering
                        }
                    }

                    Rectangle {
                        width: root.circleSize
                        height: root.circleSize
                        radius: root.circleSize / 2
                        color: Theme.color.well
                        border.width: Theme.hairlineWidth
                        border.color: Theme.color.divider

                        DotGrid {
                            anchors.centerIn: parent
                            cols: Theme.dots.grids?.tile ?? 13
                            rows: Theme.dots.grids?.tile ?? 13
                            pitch: Theme.dots.specs?.osd?.pitch ?? 5
                            dotSize: Theme.dots.specs?.osd?.size ?? 3
                            circleMask: true
                            round: true
                            revision: Weather.fetchedAtMs > 0 ? Math.round(Weather.fetchedAtMs / 1000) % 100000 : 1
                            lit: (x, y) => {
                                const ch = Weather.activeGlyphPattern[y]?.[x] ?? ".";
                                if (ch === "@")
                                    return 1;
                                if (ch === "#")
                                    return 2;
                                if (ch === "+")
                                    return Theme.color.textSecondary;
                                return 0;
                            }
                        }
                    }
                }

                // 4-column Stats row
                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: 4
                    spacing: 8

                    Repeater {
                        model: [
                            { label: "FEELS", value: Weather.hasData ? `${Weather.feelsLikeC}°` : "--°" },
                            { label: "HUMID", value: Weather.hasData ? `${Weather.humidity}%` : "--%" },
                            { label: "WIND",  value: Weather.hasData ? `${Weather.windKmh}k` : "--k" },
                            { label: "RAIN",  value: Weather.hasData ? `${Weather.rainProb}%` : "--%" }
                        ]

                        ColumnLayout {
                            required property var modelData
                            Layout.fillWidth: true
                            Layout.preferredWidth: 0
                            spacing: 5

                            Text {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                text: modelData.label
                                textFormat: Text.PlainText
                                color: Theme.color.textMuted
                                font.family: Theme.font.mono
                                font.pixelSize: Math.round(root.statLabelSize * Theme.textScale)
                                font.letterSpacing: root.statLabelSize * (Theme.tracking.label ?? 0.08)
                                lineHeight: 1.0
                                renderType: Text.NativeRendering
                            }

                            Text {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                text: modelData.value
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
            }

            HDivider {
                visible: Weather.hasLocation
            }

            // Next 6 Hours dot sparkline + hour columns
            ColumnLayout {
                visible: Weather.hasLocation
                Layout.fillWidth: true
                spacing: 8

                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 2
                    Layout.rightMargin: 2

                    Text {
                        Layout.fillWidth: true
                        text: "NEXT 6 HOURS"
                        textFormat: Text.PlainText
                        color: Theme.color.textMuted
                        font.family: Theme.font.mono
                        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                        font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                        lineHeight: 1.0
                        renderType: Text.NativeRendering
                    }

                    Text {
                        text: "TEMP · RAIN %"
                        textFormat: Text.PlainText
                        color: Theme.color.textSecondary
                        font.family: Theme.font.mono
                        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                        font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                        lineHeight: 1.0
                        renderType: Text.NativeRendering
                    }
                }

                DotGrid {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.topMargin: 2
                    Layout.bottomMargin: 2
                    cols: root.sparkCols
                    rows: root.sparkRows
                    pitch: Theme.dots.specs?.bar?.pitch ?? 4
                    dotSize: Theme.dots.specs?.bar?.size ?? 2
                    round: false
                    revision: Weather.sparkValues.length + Math.round(Weather.fetchedAtMs / 1000) % 10000
                    lit: (x, y) => {
                        const h = Weather.sparkValues[x] ?? 0;
                        if (h <= 0)
                            return 0;
                        const thr = root.sparkRows - h;
                        if (y === thr)
                            return 2;
                        return y > thr ? 1 : 0;
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 4

                    Repeater {
                        model: Weather.hourly6

                        ColumnLayout {
                            required property var modelData
                            readonly property var rainPctVal: modelData.rainPct !== undefined
                                ? modelData.rainPct
                                : modelData.rain
                            Layout.fillWidth: true
                            Layout.preferredWidth: 0
                            spacing: 3

                            Text {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                text: `${modelData.temp}°`
                                textFormat: Text.PlainText
                                color: Theme.color.text
                                font.family: Theme.font.mono
                                font.pixelSize: Theme.fontSizes.mono.body ?? 12
                                font.features: ({ "tnum": 1 })
                                lineHeight: 1.0
                                renderType: Text.NativeRendering
                            }

                            Text {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                visible: parent.rainPctVal !== undefined && parent.rainPctVal !== null
                                text: visible ? `${parent.rainPctVal}%` : ""
                                textFormat: Text.PlainText
                                color: Number(parent.rainPctVal) > 0 ? Theme.color.textSecondary : Theme.color.textMuted
                                font.family: Theme.font.mono
                                font.pixelSize: Math.round(root.statLabelSize * Theme.textScale)
                                font.features: ({ "tnum": 1 })
                                lineHeight: 1.0
                                renderType: Text.NativeRendering
                            }

                            Text {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                text: modelData.hourLabel
                                textFormat: Text.PlainText
                                color: Theme.color.textMuted
                                font.family: Theme.font.mono
                                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                                font.features: ({ "tnum": 1 })
                                lineHeight: 1.0
                                renderType: Text.NativeRendering
                            }
                        }
                    }
                }
            }

            HDivider {
                visible: Weather.hasLocation
            }

            // 7-Day Forecast
            ColumnLayout {
                visible: Weather.hasLocation
                Layout.fillWidth: true
                spacing: 4

                Text {
                    Layout.leftMargin: 2
                    Layout.bottomMargin: 4
                    text: `${Weather.daily.length > 0 ? Weather.daily.length : 7}-DAY FORECAST`
                    textFormat: Text.PlainText
                    color: Theme.color.textMuted
                    font.family: Theme.font.mono
                    font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                    font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                    lineHeight: 1.0
                    renderType: Text.NativeRendering
                }

                Repeater {
                    model: Weather.daily

                    RowLayout {
                        id: dayRow
                        required property var modelData
                        required property int index
                        readonly property int startCol: Math.round((modelData.startPct / 100) * (root.rangeCols - 1))
                        readonly property int endCol: Math.round((modelData.endPct / 100) * (root.rangeCols - 1))

                        Layout.fillWidth: true
                        Layout.leftMargin: 2
                        Layout.rightMargin: 2
                        Layout.topMargin: 2
                        Layout.bottomMargin: 2
                        spacing: 8

                        Text {
                            Layout.preferredWidth: 44
                            text: dayRow.modelData.day
                            textFormat: Text.PlainText
                            color: dayRow.index === 0 ? Theme.color.text : Theme.color.textMuted
                            font.family: Theme.font.mono
                            font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                            font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                            lineHeight: 1.0
                            renderType: Text.NativeRendering
                        }

                        Icon {
                            name: dayRow.modelData.icon
                            size: Theme.iconSizes.bar ?? 18
                            color: Theme.color.textSecondary
                        }

                        Text {
                            Layout.preferredWidth: 28
                            horizontalAlignment: Text.AlignRight
                            text: `${dayRow.modelData.low}°`
                            textFormat: Text.PlainText
                            color: Theme.color.textMuted
                            font.family: Theme.font.mono
                            font.pixelSize: Theme.fontSizes.mono.body ?? 12
                            font.features: ({ "tnum": 1 })
                            lineHeight: 1.0
                            renderType: Text.NativeRendering
                        }

                        Item {
                            Layout.fillWidth: true
                            implicitHeight: rangeDots.implicitHeight

                            DotGrid {
                                id: rangeDots
                                anchors.centerIn: parent
                                cols: root.rangeCols
                                rows: 1
                                pitch: Theme.dots.specs?.bar?.pitch ?? 4
                                dotSize: Theme.dots.specs?.bar?.size ?? 2
                                round: false
                                revision: dayRow.startCol * 100 + dayRow.endCol
                                lit: (x, y) => {
                                    if (x === dayRow.endCol)
                                        return 2;
                                    if (x >= dayRow.startCol && x < dayRow.endCol)
                                        return 1;
                                    return 0;
                                }
                            }
                        }

                        Text {
                            Layout.preferredWidth: 28
                            horizontalAlignment: Text.AlignRight
                            text: `${dayRow.modelData.high}°`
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
                visible: Weather.hasLocation
            }

            LinkText {
                visible: Weather.hasLocation
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                prefix: "Weather data by "
                text: "Open-Meteo.com"
                url: "https://open-meteo.com/"
                fontFamily: Theme.font.mono
                fontSize: Theme.fontSizes.mono.caption ?? 10
            }
            }
        }
    }
}
