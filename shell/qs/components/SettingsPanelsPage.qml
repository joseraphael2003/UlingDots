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
    readonly property var islandScreenChoices: [primaryChoice, { label: "Both", value: "both" }, ...connectedOutputs]
    readonly property var orderLabels: ({ left: "Left", stats: "Stats", ai: "AI usage" })

    SettingsSection {
        title: "Top islands"

        SettingsToggleRow { label: "Left"; note: "Launcher and active app"; widget: "leftIsland"; screenChoices: root.islandScreenChoices; divider: false }
        SettingsToggleRow { label: "Stats"; note: "CPU, GPU, memory and network"; widget: "statsIsland"; screenChoices: root.islandScreenChoices }
        SettingsToggleRow { label: "AI usage"; note: "Usage limits for AI providers"; widget: "aiUsageIsland"; screenChoices: root.islandScreenChoices }
        SettingsToggleRow { label: "Centre"; note: "Clock, date and weather"; widget: "centreIsland"; screenChoices: root.islandScreenChoices }
        SettingsToggleRow { label: "Right"; note: "Status, tray and notifications"; widget: "rightIsland"; screenChoices: root.islandScreenChoices }

        SettingsRow {
            label: "Left-side order"
            SettingsChoice {
                label: "Left-side order"
                enabled: Settings.ready
                model: Settings.leftSideOrders.map(order => ({
                    label: order.split("-").map(id => root.orderLabels[id]).join(" → "),
                    value: order
                }))
                selectedValue: Settings.leftSideOrder
                onSelected: next => Settings.set("widgets.leftSideOrder", next)
            }
        }
    }

    SettingsSection {
        title: "Dock & media"

        SettingsToggleRow { label: "Dock"; note: "Pinned and running apps"; widget: "dock"; screenChoices: root.singleScreenChoices; divider: false }
        SettingsToggleRow { label: "Media pill"; note: "Now playing and playback controls on the dock’s screen"; widget: "mediaPill" }
    }
}
