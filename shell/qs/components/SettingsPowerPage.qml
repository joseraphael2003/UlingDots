import QtQuick
import QtQuick.Layouts
import qs.services

ColumnLayout {
    id: root
    spacing: Theme.component.settings?.sectionGap ?? 16

    readonly property var metrics: Theme.component.settings ?? ({})
    readonly property bool canEdit: Settings.ready && !SettingsSystem.confirming
    readonly property bool canEditIdle: SettingsSystem.managed && root.canEdit
    readonly property var idleStops: [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 15, 20, 25, 30, 45, 60, 90, 120, 150, 180]
    readonly property var lidOptions: [
        { label: "Suspend", value: "suspend" },
        { label: "Do nothing", value: "nothing" }
    ]
    readonly property var profileOptions: Power.hasPerformance ? [
        { label: "Unchanged", value: "unchanged" },
        { label: "Power saver", value: "power-saver" },
        { label: "Balanced", value: "balanced" },
        { label: "Performance", value: "performance" }
    ] : [
        { label: "Unchanged", value: "unchanged" },
        { label: "Power saver", value: "power-saver" },
        { label: "Balanced", value: "balanced" }
    ]

    property string source: "ac"
    readonly property bool isBattery: Power.ready && source === "battery"

    readonly property var idleRows: isBattery ? [
        { key: "dimBattery", label: "Dim after", note: "Reduce screen brightness" },
        { key: "lockBattery", label: "Lock after", note: "Lock the session" },
        { key: "offBattery", label: "Screen off after", note: "Turn off displays until the next input" },
        { key: "suspend", label: "Suspend after", note: "Only while the battery is discharging" }
    ] : [
        { key: "dim", label: "Dim after", note: "Reduce screen brightness" },
        { key: "lock", label: "Lock after", note: "Lock the session" },
        { key: "off", label: "Screen off after", note: "Turn off displays until the next input" },
        { key: "suspendAc", label: "Suspend after", note: "While plugged in" }
    ]

    readonly property string lidValue: isBattery ? Settings.lidBattery : Settings.lidAc
    readonly property string profileValue: isBattery ? Settings.profileBattery : Settings.profileAc

    function formatMinutes(v) {
        const rounded = Math.round(Number(v));
        return rounded <= 0 ? "Never" : rounded + " min";
    }

    function setLid(next) {
        Settings.set(isBattery ? "power.lidBattery" : "power.lidAc", next);
    }

    function setProfileChoice(next) {
        Settings.set(isBattery ? "power.profileBattery" : "power.profileAc", next);
    }

    SegmentedControl {
        visible: Power.ready
        Layout.fillWidth: true
        model: [
            { id: "ac", label: "Plugged in" },
            { id: "battery", label: "On battery" }
        ]
        activeId: root.source
        onSelected: id => root.source = id
    }

    SettingsWarning {
        message: Power.keepAwake ? "Keep Awake is on and pauses these inactivity timers." : ""
    }

    SettingsWarning {
        message: !SettingsSystem.managed ? "Inactivity timers need the full UlingDots desktop (install.sh)." : ""
    }

    SettingsSection {
        title: "Inactivity"

        Repeater {
            model: root.idleRows
            delegate: SettingsRow {
                id: timeoutRow
                required property var modelData
                required property int index
                label: modelData.label
                note: modelData.note
                divider: index > 0

                SettingsSlider {
                    label: (root.isBattery ? "On battery: " : "Plugged in: ") + timeoutRow.label
                    enabled: root.canEditIdle
                    value: Number(SettingsSystem.idleValue(timeoutRow.modelData.key) ?? 0)
                    minimum: 0
                    maximum: 180
                    step: 1
                    stops: root.idleStops
                    format: root.formatMinutes
                    error: SettingsSystem.idleError
                    onCommitted: v => SettingsSystem.applyIdle(timeoutRow.modelData.key, Math.round(v))
                }
            }
        }
    }

    SettingsSection {
        title: "Hardware & profile"

        SettingsRow {
            visible: Power.ready
            label: "When lid closes"
            note: "With an external display connected, closing the lid never suspends"
            divider: false

            SettingsChoice {
                label: (root.isBattery ? "On battery" : "Plugged in") + " lid close action"
                enabled: root.canEdit
                model: root.lidOptions
                selectedValue: root.lidValue
                onSelected: next => root.setLid(next)
            }
        }

        SettingsRow {
            label: "Power profile"
            note: Power.ready
                ? "Applied automatically when the power source changes"
                : "Default power profile for this PC"
            divider: Power.ready

            SettingsChoice {
                label: (root.isBattery ? "On battery" : "Plugged in") + " power profile"
                enabled: root.canEdit
                model: root.profileOptions
                selectedValue: root.profileValue
                onSelected: next => root.setProfileChoice(next)
            }
        }
    }

    SettingsError { message: SettingsSystem.idleError || Settings.saveError }
}
