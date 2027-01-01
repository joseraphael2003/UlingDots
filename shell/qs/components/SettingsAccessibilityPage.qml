import QtQuick
import QtQuick.Layouts
import qs.services

ColumnLayout {
    id: root

    readonly property var metrics: Theme.component.settings ?? ({})
    readonly property bool canEdit: Settings.ready && !SettingsSystem.confirming
    readonly property var textScaleChoices: [
        { label: "Default", value: 1 },
        { label: "Large", value: 1.1 },
        { label: "Larger", value: 1.25 }
    ]
    readonly property var cursorSizeChoices: [
        { label: "24 px", value: 24 },
        { label: "32 px", value: 32 },
        { label: "48 px", value: 48 }
    ]

    spacing: metrics.sectionGap ?? 16

    SettingsError { message: SettingsSystem.accessibilityError }
    SettingsError { message: SettingsSystem.appearanceError }

    SettingsSection {
        title: "Accessibility"

        SettingsRow {
            label: "Text size"
            note: "Already open apps may need a restart to follow changes."
            divider: false

            SettingsChoice {
                label: "Text size"
                enabled: root.canEdit
                model: root.textScaleChoices
                selectedValue: Settings.textScale
                onSelected: next => SettingsSystem.applyAccessibility("textScale", next)
            }
        }

        SettingsRow {
            label: "Reduce motion"
            note: "Turn off animations across the desktop shell and compositor."

            SettingsSwitch {
                label: "Reduce motion"
                enabled: root.canEdit
                checked: Settings.reducedMotion
                onToggled: next => SettingsSystem.applyAccessibility("reducedMotion", next)
            }
        }

        SettingsRow {
            label: "Increase contrast"
            note: "Stronger secondary text and lines"

            SettingsSwitch {
                label: "Increase contrast"
                enabled: root.canEdit
                checked: Settings.contrast
                onToggled: next => SettingsSystem.applyLook({ contrast: next })
            }
        }

        SettingsRow {
            label: "Cursor size"
            note: !SettingsSystem.managed ? SettingsSystem.managedReason : "Already open apps may need a restart to follow changes."

            SettingsChoice {
                label: "Cursor size"
                enabled: root.canEdit && SettingsSystem.managed
                model: root.cursorSizeChoices
                selectedValue: Settings.cursorSize
                onSelected: next => SettingsSystem.applyAccessibility("cursorSize", next)
            }
        }
    }
}
