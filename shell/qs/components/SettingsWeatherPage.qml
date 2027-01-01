import QtQuick
import QtQuick.Layouts
import qs.services

ColumnLayout {
    id: root
    spacing: Theme.component.settings?.sectionGap ?? 16

    readonly property var metrics: Theme.component.settings ?? ({})
    readonly property bool hasInvalidSavedCoords: Settings.weatherCity.length > 0
        && (!Number.isFinite(Settings.weatherLat) || Math.abs(Settings.weatherLat) > 90
            || !Number.isFinite(Settings.weatherLon) || Math.abs(Settings.weatherLon) > 180)
    property bool advancedExpanded: false

    readonly property string locationSummary: {
        if (Settings.weatherCity.length > 0) {
            const place = Settings.weatherRegionLabel.length > 0
                ? Settings.weatherCity + " · " + Settings.weatherRegionLabel
                : Settings.weatherCity;
            return Weather.locationApproximate ? place + " (approximate)" : place;
        }
        return "Search for a city to set your location";
    }

    function _syncAdvancedForInvalidCoords() {
        if (hasInvalidSavedCoords)
            advancedExpanded = true;
    }

    Component.onCompleted: _syncAdvancedForInvalidCoords()
    onHasInvalidSavedCoordsChanged: _syncAdvancedForInvalidCoords()

    SettingsSection {
        title: "Location"

        SettingsWeatherSearch {
            label: "City"
            note: root.locationSummary
            savedText: Settings.weatherCity
            divider: false
            placeholderText: "Search city…"
            fieldEnabled: Settings.ready
            results: Weather.searchResults
            searchState: Weather.searchState
            statusError: Weather.searchError
            onSearchEdited: draft => Weather.search(draft)
            onResultChosen: result => Weather.choose(result)
            onSearchCancelled: Weather.cancelSearch()
        }

        SettingsRow {
            label: "Approximate location"
            note: "Sends your IP address to ipwho.is once when pressed"

            SettingsAction {
                text: Weather.locateBusy ? "Locating…" : "Use approximate location"
                enabled: Settings.ready && !Weather.locateBusy
                onClicked: Weather.locate()
            }
        }

        SettingsError {
            Layout.topMargin: root.metrics.navGap ?? 4
            Layout.bottomMargin: root.metrics.controlGap ?? 8
            message: Weather.locateError
        }

        SettingsDisclosure {
            label: "Advanced"
            expanded: root.advancedExpanded
            onToggled: root.advancedExpanded = !root.advancedExpanded
        }

        ColumnLayout {
            Layout.fillWidth: true
            visible: root.advancedExpanded
            spacing: 0

            SettingsWeatherRow {
                id: latitudeRow
                label: "Latitude"; note: "Decimal degrees, −90 to 90"
                settingKey: "lat"
                value: Number.isFinite(Settings.weatherLat) ? String(Settings.weatherLat) : ""
                numeric: true
                bounded: true; lowerBound: -90; upperBound: 90
            }
            SettingsError {
                Layout.topMargin: root.metrics.navGap ?? 4
                Layout.bottomMargin: root.metrics.controlGap ?? 8
                message: latitudeRow.errorMessage
            }
            SettingsWeatherRow {
                id: longitudeRow
                label: "Longitude"; note: "Decimal degrees, −180 to 180"
                settingKey: "lon"
                value: Number.isFinite(Settings.weatherLon) ? String(Settings.weatherLon) : ""
                numeric: true
                bounded: true; lowerBound: -180; upperBound: 180
            }
            SettingsError {
                Layout.topMargin: root.metrics.navGap ?? 4
                Layout.bottomMargin: root.metrics.controlGap ?? 8
                message: longitudeRow.errorMessage
            }
            SettingsWeatherRow {
                label: "Display label"; note: "Secondary location text"
                settingKey: "regionLabel"; value: Settings.weatherRegionLabel
            }
        }
    }

    SettingsSection {
        title: "Forecast"

        SettingsRow {
            label: "Weather data"
            note: !Weather.hasLocation
                ? "Set a location to fetch a forecast"
                : (Weather.loading ? "Updating forecast…" : "Fetch the latest forecast for this location")
            divider: false

            SettingsAction {
                text: "Refresh now"
                enabled: Settings.ready && Weather.hasLocation && !Weather.loading
                onClicked: Weather.refreshNow()
            }
        }

        SettingsError {
            Layout.topMargin: Theme.component.settings?.navGap ?? 4
            Layout.bottomMargin: Theme.component.settings?.controlGap ?? 8
            message: Weather.fetchError
        }
    }

    SettingsSection {
        title: "Attribution & privacy"

        SettingsRow {
            divider: false
            label: "Open-Meteo"
            note: "Your location is sent to Open-Meteo to fetch forecasts and look up cities."

            Row {
                spacing: 0

                LinkText {
                    prefix: "Weather data by "
                    text: "Open-Meteo.com"
                    url: "https://open-meteo.com/"
                }

                Text {
                    text: " · "
                    textFormat: Text.PlainText
                    color: Theme.color.textSecondary
                    font.family: Theme.font.ui
                    font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                    renderType: Text.NativeRendering
                }

                LinkText {
                    text: "CC BY 4.0"
                    url: "https://creativecommons.org/licenses/by/4.0/"
                }
            }
        }

        SettingsRow {
            label: "City lookup"
            note: "Geocoding results are provided by GeoNames."

            LinkText {
                text: "GeoNames"
                url: "https://www.geonames.org/"
            }
        }

        SettingsRow {
            label: "Approximate location"
            note: "Only contacted when you press Use approximate location."

            LinkText {
                text: "ipwho.is"
                url: "https://ipwho.is/"
            }
        }
    }
}
