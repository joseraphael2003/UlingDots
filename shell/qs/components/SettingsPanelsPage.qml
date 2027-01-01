import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.services

ColumnLayout {
    id: root
    spacing: Theme.component.settings?.sectionGap ?? 16

    readonly property var connectedOutputs: Quickshell.screens.map(screen => ({ label: screen.name, value: screen.name }))
    readonly property var primaryChoice: ({ label: "Primary", value: "primary" })
    readonly property var singleScreenChoices: [primaryChoice, ...connectedOutputs]

    SettingsIslandsEditor {
        Layout.fillWidth: true
    }

    SettingsSection {
        title: "Dock & media"

        SettingsToggleRow { label: "Dock"; note: "Pinned and running apps"; widget: "dock"; screenChoices: root.singleScreenChoices; divider: false }
        SettingsToggleRow { label: "Media pill"; note: "Now playing and playback controls on the dock’s screen"; widget: "mediaPill" }
    }
}
