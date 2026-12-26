import QtQuick
import qs.services

SettingsRow {
    id: root
    required property string widget
    property var screenChoices: []

    Loader {
        active: root.screenChoices.length > 0
        visible: active
        focus: true
        sourceComponent: SettingsChoice {
            label: root.label + " screen"
            enabled: Settings.ready
            selectedValue: Settings.widgetScreen(root.widget)
            model: root.screenChoices
            onSelected: next => Settings.set(`widgets.${root.widget}.screen`, next)
        }
    }

    SettingsSwitch {
        label: root.label
        description: root.note
        checked: Settings.widgetEnabled(root.widget)
        enabled: Settings.ready
        onToggled: next => Settings.set(`widgets.${root.widget}.enabled`, next)
    }
}
