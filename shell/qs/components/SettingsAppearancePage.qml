import QtQuick
import QtQuick.Layouts
import qs.services

ColumnLayout {
    id: root
    readonly property var metrics: Theme.component.settings ?? ({})
    readonly property bool canEdit: Settings.ready && !SettingsSystem.busy && !SettingsSystem.confirming
    spacing: metrics.sectionGap ?? 16

    SettingsSection {
        title: "Theme"

        SettingsRow {
            label: "Colour scheme"
            note: "Applies to the shell, panels and menus"
            divider: false
            SettingsValue { text: "Dark" }
        }

        SettingsRow {
            label: "Accent colour"
            note: "Selected items and active controls · " + (Theme.activeAccentPreset?.name ?? "")

            RowLayout {
                spacing: root.metrics.accentSwatchGap ?? 8

                Repeater {
                    model: Theme.accentPresets
                    delegate: SettingsAccentSwatch {
                        required property var modelData
                        presetName: modelData.name
                        swatchColor: Theme.c(modelData.accent)
                        checkColor: Theme.c(modelData.onAccent)
                        selected: Theme.activeAccentPreset?.id === modelData.id
                        enabled: root.canEdit
                        onClicked: SettingsSystem.applyAccent(modelData.id)
                    }
                }
            }

            SettingsValue { text: Theme.accentHex.toUpperCase() }
        }
    }

    SettingsError { message: SettingsSystem.appearanceError }

    SettingsSection {
        title: "Windows"

        SettingsRow {
            label: "Title bar"
            note: "Centred title and three window controls"
            divider: false
            SettingsValue { text: `Hyprbars · ${root.metrics.titleBarHeight ?? 30} px` }
        }
    }

    SettingsSection {
        title: "Typography"

        SettingsRow {
            label: "Interface"
            note: "Titles, labels and menus"
            divider: false
            SettingsValue {
                text: Theme.font.ui
                color: Theme.color.text
                font.family: Theme.font.ui
                font.pixelSize: root.metrics.interfaceSampleSize ?? 20
            }
        }

        SettingsRow {
            label: "Small text"
            note: Theme.font.mono
            SettingsValue { text: "Mon 21 · 48%" }
        }

        SettingsRow {
            label: "Display numerals"
            note: Theme.font.display
            SettingsValue {
                text: "09:41"
                color: Theme.color.text
                font.family: Theme.font.display
                font.pixelSize: Theme.fontSizes.display.tile ?? 32
            }
        }
    }
}
