import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules

// Desktop Weather widget (1x1, 2x1).
// Uses Weather.activeGlyphPattern (same day/night logic as WeatherPopup and TopIslands).
// Click opens WeatherPopup on the current screen; right-click passes through.
Rectangle {
    id: root

    property string size: "2x1"
    property bool live: false

    readonly property bool isWide: size === "2x1"
    readonly property var tok: Theme.component.desktopWidgets ?? ({})
    readonly property real pad: tok.pad ?? 14
    readonly property real innerGap: tok.innerGap ?? 8
    readonly property real tightGap: tok.tightGap ?? 4
    readonly property real glyphSize: tok.weatherGlyphSize ?? 64
    readonly property real smallGlyphSize: tok.weatherGlyphSizeSmall ?? 56
    readonly property real glyphPitch: tok.weatherGlyphPitch ?? 4
    readonly property real glyphDot: tok.weatherGlyphDot ?? 2.5
    readonly property real smallGlyphPitch: tok.weatherGlyphPitchSmall ?? 3.5
    readonly property real smallGlyphDot: tok.weatherGlyphDotSmall ?? 2.2
    readonly property real smallIconSize: tok.smallIconSize ?? 14

    readonly property string statusText: {
        if (!Weather.hasLocation)
            return "WEATHER";
        if (!Weather.hasData)
            return Weather.loading ? "UPDATING" : "NO DATA";
        if (Weather.stale)
            return "STALE";
        return Weather.city.toUpperCase();
    }

    radius: Theme.radius.outer ?? 20
    color: Theme.color.surface
    border.width: Theme.hairlineWidth
    border.color: Theme.color.hairline

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton
        cursorShape: Qt.PointingHandCursor
        onClicked: {
            if (!Weather.hasLocation)
                ShellRegistry.settingsWindow?.openPage("weather");
            else
                ShellRegistry.toggleFromIsland("weatherPopup", root.Window.window?.screen ?? null);
        }
    }

    // 1x1 compact layout
    ColumnLayout {
        anchors {
            fill: parent
            margins: root.pad
        }
        visible: !root.isWide
        spacing: root.tightGap

        Item {
            visible: Weather.hasLocation
            Layout.alignment: Qt.AlignHCenter
            width: root.smallGlyphSize
            height: root.smallGlyphSize

            Rectangle {
                anchors.fill: parent
                radius: width / 2
                color: Theme.color.well
                border.width: Theme.hairlineWidth
                border.color: Theme.color.divider

                DotGrid {
                    anchors.centerIn: parent
                    cols: Theme.dots.grids?.tile ?? 13
                    rows: Theme.dots.grids?.tile ?? 13
                    pitch: root.smallGlyphPitch
                    dotSize: root.smallGlyphDot
                    circleMask: true
                    round: true
                    revision: (Weather.fetchedAtMs > 0 ? Math.round(Weather.fetchedAtMs / 1000) % 100000 : 1)
                        + (Weather.glyphKey.length * 7)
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

        RowLayout {
            visible: Weather.hasLocation
            Layout.alignment: Qt.AlignHCenter
            spacing: root.tightGap

            Text {
                text: Weather.hasData ? `${Weather.tempC}°` : "--°"
                textFormat: Text.PlainText
                color: Weather.stale ? Theme.color.textSecondary : Theme.color.text
                font.family: Theme.font.display
                font.pixelSize: Theme.fontSizes.display.tile ?? 32
                font.letterSpacing: (Theme.fontSizes.display.tile ?? 32) * (Theme.tracking.tight ?? -0.02)
                font.features: ({ "tnum": 1 })
                lineHeight: 0.9
                renderType: Text.NativeRendering
            }

            Icon {
                visible: Weather.stale || (!Weather.hasData && !Weather.loading)
                name: Weather.stale ? "warning" : "cloud_off"
                size: Theme.iconSizes.menu ?? 16
                color: Weather.stale ? Theme.color.warning : Theme.color.textMuted
            }
        }

        ColumnLayout {
            visible: !Weather.hasLocation
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: root.tightGap

            Item { Layout.fillHeight: true }

            Icon {
                Layout.alignment: Qt.AlignHCenter
                name: "location_on"
                size: Theme.iconSizes.control ?? 20
                color: Theme.color.textMuted
            }

            Text {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                text: "Set a location"
                textFormat: Text.PlainText
                color: Theme.color.textSecondary
                font.family: Theme.font.ui
                font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                renderType: Text.NativeRendering
            }

            Item { Layout.fillHeight: true }
        }
    }

    // 2x1 wide layout (configured)
    ColumnLayout {
        anchors {
            fill: parent
            margins: root.pad
        }
        visible: root.isWide && Weather.hasLocation
        spacing: root.tightGap

        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: root.innerGap

            ColumnLayout {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                Layout.fillHeight: true
                spacing: root.tightGap

                RowLayout {
                    Layout.fillWidth: true
                    spacing: root.tightGap

                    Icon {
                        visible: Weather.hasLocation && Weather.stale
                        name: "warning"
                        size: root.smallIconSize
                        color: Theme.color.warning
                    }

                    Text {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: root.statusText
                        textFormat: Text.PlainText
                        color: Weather.hasLocation && Weather.stale ? Theme.color.warning : Theme.color.textMuted
                        font.family: Theme.font.mono
                        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                        font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                        renderType: Text.NativeRendering
                    }
                }

                Item { Layout.fillHeight: true }

                Text {
                    visible: Weather.hasLocation
                    Layout.fillWidth: true
                    text: Weather.hasData ? `${Weather.tempC}°` : "--°"
                    textFormat: Text.PlainText
                    color: Weather.stale ? Theme.color.textSecondary : Theme.color.text
                    font.family: Theme.font.display
                    font.pixelSize: Theme.fontSizes.display.tile ?? 32
                    font.letterSpacing: (Theme.fontSizes.display.tile ?? 32) * (Theme.tracking.tight ?? -0.02)
                    font.features: ({ "tnum": 1 })
                    lineHeight: 0.9
                    renderType: Text.NativeRendering
                }

                Text {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: !Weather.hasLocation
                        ? "Set a location"
                        : (Weather.hasData ? Weather.condition : (Weather.loading ? "Loading..." : "No data"))
                    textFormat: Text.PlainText
                    color: Theme.color.text
                    font.family: Theme.font.ui
                    font.pixelSize: Theme.fontSizes.ui.menu ?? 12
                    renderType: Text.NativeRendering
                }

                Text {
                    visible: Weather.hasLocation
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: Weather.hasData ? `H ${Weather.highC}° · L ${Weather.lowC}°` : "H --° · L --°"
                    textFormat: Text.PlainText
                    color: Theme.color.textSecondary
                    font.family: Theme.font.mono
                    font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                    font.features: ({ "tnum": 1 })
                    renderType: Text.NativeRendering
                }

                Text {
                    visible: !Weather.hasLocation
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: "Click to open Settings"
                    textFormat: Text.PlainText
                    color: Theme.color.textMuted
                    font.family: Theme.font.mono
                    font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                    renderType: Text.NativeRendering
                }
            }

            Rectangle {
                visible: Weather.hasLocation
                Layout.alignment: Qt.AlignVCenter
                width: root.glyphSize
                height: root.glyphSize
                radius: width / 2
                color: Theme.color.well
                border.width: Theme.hairlineWidth
                border.color: Theme.color.divider

                DotGrid {
                    anchors.centerIn: parent
                    cols: Theme.dots.grids?.tile ?? 13
                    rows: Theme.dots.grids?.tile ?? 13
                    pitch: root.glyphPitch
                    dotSize: root.glyphDot
                    circleMask: true
                    round: true
                    revision: (Weather.fetchedAtMs > 0 ? Math.round(Weather.fetchedAtMs / 1000) % 100000 : 1)
                        + (Weather.glyphKey.length * 7)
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

            Icon {
                visible: !Weather.hasLocation
                Layout.alignment: Qt.AlignVCenter
                name: "location_on"
                size: Theme.iconSizes.control ?? 20
                color: Theme.color.textMuted
            }
        }

        LinkText {
            visible: Weather.hasLocation
            Layout.fillWidth: true
            focusable: false
            prefix: "Weather data by "
            text: "Open-Meteo.com"
            url: "https://open-meteo.com/"
            fontFamily: Theme.font.mono
            fontSize: Theme.fontSizes.mono.caption ?? 10
        }
    }

    // 2x1 wide layout (no location set)
    ColumnLayout {
        anchors {
            fill: parent
            margins: root.pad
        }
        visible: root.isWide && !Weather.hasLocation
        spacing: root.tightGap

        Item { Layout.fillHeight: true }

        Icon {
            Layout.alignment: Qt.AlignHCenter
            name: "location_on"
            size: Theme.iconSizes.control ?? 20
            color: Theme.color.textSecondary
        }

        Text {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            text: "Set a location"
            textFormat: Text.PlainText
            color: Theme.color.text
            font.family: Theme.font.ui
            font.pixelSize: Theme.fontSizes.ui.menu ?? 12
            renderType: Text.NativeRendering
        }

        Text {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            text: "Click to open Settings"
            textFormat: Text.PlainText
            color: Theme.color.textSecondary
            font.family: Theme.font.mono
            font.pixelSize: Theme.fontSizes.mono.caption ?? 10
            renderType: Text.NativeRendering
        }

        Item { Layout.fillHeight: true }
    }
}
