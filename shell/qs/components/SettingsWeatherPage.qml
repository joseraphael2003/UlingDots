import QtQuick
import QtQuick.Layouts
import qs.services

ColumnLayout {
    id: root
    property bool _lookupErrorDismissed: false
    spacing: Theme.component.settings?.sectionGap ?? 16

    SettingsSection {
        title: "Location"

        SettingsWeatherRow {
            label: "City"
            note: Weather.lookupBusy ? "Looking up city…" : "Press Enter to look up coordinates"
            divider: false
            settingKey: "city"
            value: Settings.weatherCity
            customCommit: true
            placeholderText: "e.g. Lisbon"
            fieldEnabled: Settings.ready && !Weather.lookupBusy
            onSubmitted: draft => {
                root._lookupErrorDismissed = false;
                Weather.lookupCity(draft);
            }
            onEdited: root._lookupErrorDismissed = true
            onCleared: root._lookupErrorDismissed = true
        }
        SettingsError {
            Layout.topMargin: Theme.component.settings?.navGap ?? 4
            Layout.bottomMargin: Theme.component.settings?.controlGap ?? 8
            message: root._lookupErrorDismissed ? "" : Weather.lookupError
        }
        SettingsWeatherRow {
            id: latitudeRow
            label: "Latitude"; note: "Decimal degrees, −90 to 90"
            settingKey: "lat"
            value: Number.isFinite(Settings.weatherLat) ? String(Settings.weatherLat) : ""
            numeric: true
            bounded: true; lowerBound: -90; upperBound: 90
        }
        SettingsError {
            Layout.topMargin: Theme.component.settings?.navGap ?? 4
            Layout.bottomMargin: Theme.component.settings?.controlGap ?? 8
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
            Layout.topMargin: Theme.component.settings?.navGap ?? 4
            Layout.bottomMargin: Theme.component.settings?.controlGap ?? 8
            message: longitudeRow.errorMessage
        }
        SettingsWeatherRow {
            label: "Region label"; note: "Secondary location text"
            settingKey: "regionLabel"; value: Settings.weatherRegionLabel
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
    }
}
