import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules

ColumnLayout {
    id: root

    required property bool pickerRunning
    property bool perScreenMode: Wallpaper.hasScreenOverrides
    signal chooseImage(string screenName)
    spacing: Theme.component.settings?.sectionGap ?? 16

    Connections {
        target: Wallpaper
        function onScreensChanged() {
            root.perScreenMode = Wallpaper.hasScreenOverrides;
        }
    }

    SettingsError { message: ShellRegistry.settingsWindow?.pickerError ?? "" }

    SettingsSection {
        title: "Wallpaper"

        SettingsRow {
            label: "Same on all screens"
            note: "Use one image across every connected display"
            divider: false

            SettingsSwitch {
                label: "Same on all screens"
                checked: !root.perScreenMode
                onToggled: next => {
                    if (next) {
                        root.perScreenMode = false;
                        Wallpaper.clearScreenOverrides();
                    } else {
                        root.perScreenMode = true;
                    }
                }
            }
        }

        SettingsRow {
            visible: !root.perScreenMode
            label: "Desktop image"
            note: Wallpaper.image ? Wallpaper.image.split("/").filter(part => part.length > 0).pop() : "No image set"

            SettingsWallpaperPreview { path: Wallpaper.image }

            SettingsAction {
                text: "Choose image…"
                enabled: !root.pickerRunning
                onClicked: root.chooseImage("")
            }
        }

        Repeater {
            model: root.perScreenMode ? Quickshell.screens : []
            delegate: SettingsRow {
                required property ShellScreen modelData
                label: modelData.name
                note: Wallpaper.pathFor(modelData.name) ? Wallpaper.pathFor(modelData.name).split("/").filter(part => part.length > 0).pop() : "No image set"

                SettingsWallpaperPreview { path: Wallpaper.pathFor(modelData.name) }

                SettingsAction {
                    text: "Choose image…"
                    enabled: !root.pickerRunning
                    onClicked: root.chooseImage(modelData.name)
                }
            }
        }
    }
}
