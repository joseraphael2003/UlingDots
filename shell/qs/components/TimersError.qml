import QtQuick
import QtQuick.Layouts
import qs.services

// Shown while the alarms file could not be read; alarms and the focus timer are off until it can.
ColumnLayout {
    id: root

    Layout.fillWidth: true
    visible: Timers.loadError.length > 0
    spacing: Theme.component.settings?.controlGap ?? 8

    SettingsError { message: Timers.loadError }

    RowLayout {
        spacing: root.spacing

        SettingsAction {
            text: "Open folder"
            onClicked: Timers.openFolder()
        }

        SettingsAction {
            text: "Try again"
            onClicked: Timers.retryLoad()
        }
    }
}
