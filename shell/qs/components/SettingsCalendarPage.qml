import QtQuick
import QtQuick.Layouts
import qs.services

ColumnLayout {
    id: root

    spacing: Theme.component.settings?.sectionGap ?? 16
    readonly property var categories: ["class", "school", "holiday", "personal", "due"]

    SettingsSection {
        title: "Sources"
        SettingsRow {
            visible: CalendarEvents.sources.length === 0
            label: CalendarEvents.ready ? "No calendars configured" : "Loading calendar sources…"
            note: CalendarEvents.error || "Add iCal or Google feeds in ~/.config/uling-dots/calendars.json."
            divider: false
        }
        SettingsRow {
            visible: CalendarEvents.sources.length > 0 && CalendarEvents.error.length > 0
            label: CalendarEvents.error
            divider: false
        }
        Repeater {
            model: CalendarEvents.sources
            delegate: SettingsRow {
                id: sourceRow
                required property var modelData
                required property int index
                label: modelData.name
                divider: index > 0 || CalendarEvents.error.length > 0
                SettingsSwitch {
                    label: sourceRow.label
                    checked: Settings.calendarSourceShown(sourceRow.modelData.id, sourceRow.modelData.legacyId)
                    enabled: Settings.ready && !SettingsSystem.confirming
                    onToggled: shown => Settings.setCalendarSourceShown(sourceRow.modelData.id, shown, sourceRow.modelData.legacyId)
                }
            }
        }
    }

    SettingsSection {
        title: "Category colours"
        Repeater {
            model: root.categories
            delegate: SettingsRow {
                id: category
                required property string modelData
                required property int index
                label: modelData.charAt(0).toUpperCase() + modelData.slice(1)
                divider: index > 0
                Rectangle {
                    Layout.preferredWidth: Theme.component.settings?.accentSampleSize ?? 20
                    Layout.preferredHeight: Layout.preferredWidth
                    radius: Theme.radius.pill ?? 999
                    color: CalendarEvents.categoryColors[category.modelData]
                }
            }
        }
    }

    SettingsSection {
        title: "Refresh"
        SettingsRow {
            label: "Refresh interval"
            divider: false
            SettingsSlider {
                label: "Refresh interval"
                enabled: Settings.ready && !SettingsSystem.confirming
                value: Settings.calendarRefreshMinutes
                minimum: 1
                maximum: 120
                step: 1
                format: v => Math.round(v) + " min"
                error: Settings.saveError
                onCommitted: value => Settings.set("calendar.refreshMinutes", Math.round(value))
            }
        }
        SettingsRow {
            label: "Calendar data"
            note: CalendarEvents.refreshing ? "Fetching calendar data…" : "Fetch the latest events"
            SettingsAction {
                text: "Refresh now"
                enabled: !CalendarEvents.refreshing && !SettingsSystem.confirming
                onClicked: CalendarEvents.refresh()
            }
        }
    }
}
