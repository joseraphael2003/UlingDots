import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules

// Shared Quiet weekly schedule editor (quiet hours and day chips) used by both
// Settings -> Notifications and Control Center -> Quiet.
// Writes directly to Settings "quiet.schedule" with 24-hour HH:MM validation.
ColumnLayout {
    id: root

    property bool compact: false
    property bool controlsEnabled: Settings.ready && !SettingsSystem.confirming
    property string errorText: ""
    property Item bounds: null // see TimeField

    readonly property var metrics: Theme.component.settings ?? ({})
    readonly property var dayFull: ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
    readonly property var dayAbbr: ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
    readonly property var schedule: Settings.quietSchedule
    readonly property bool overnight: String(schedule.end ?? "") < String(schedule.start ?? "")
    readonly property string summary: _nextScheduleText(schedule, ShellRegistry.now)
    readonly property string daysSummary: _daysSummaryText(schedule.days)

    spacing: compact ? (Theme.component.controlCenter?.listGap ?? 4) : 0

    function validTime(value) {
        return typeof value === "string" && /^([01][0-9]|2[0-3]):[0-5][0-9]$/.test(value);
    }

    function saveSchedule(patch) {
        const cur = Settings.quietSchedule;
        const next = {
            enabled: patch.enabled !== undefined ? !!patch.enabled : !!cur.enabled,
            start: patch.start !== undefined ? patch.start : cur.start,
            end: patch.end !== undefined ? patch.end : cur.end,
            days: patch.days !== undefined ? patch.days.slice() : cur.days.slice()
        };
        if (!validTime(next.start) || !validTime(next.end)) {
            errorText = "Use 24-hour HH:MM format (e.g. 22:00).";
            return false;
        }
        if (next.start === next.end) {
            errorText = "Start and end times must be different.";
            return false;
        }
        errorText = "";
        return Settings.set("quiet.schedule", next);
    }

    function toggleDay(index) {
        const days = Settings.quietSchedule.days.slice();
        days[index] = !days[index];
        saveSchedule({ days: days });
    }

    function _daysSummaryText(days) {
        if (!days || days.length < 7)
            return "No days selected";
        let count = 0;
        let weekdays = 0;
        let weekends = 0;
        const picked = [];
        for (let i = 0; i < 7; ++i) {
            if (days[i]) {
                count++;
                if (i < 5) weekdays++;
                else weekends++;
                picked.push(dayAbbr[i]);
            }
        }
        if (count === 0)
            return "No days selected";
        if (count === 7)
            return "Every day";
        if (weekdays === 5 && weekends === 0)
            return "Weekdays";
        if (weekdays === 0 && weekends === 2)
            return "Weekends";
        return picked.join(", ");
    }

    function _nextScheduleText(plan, now) {
        if (!plan || !plan.enabled)
            return "Off";
        const activeWindow = Quiet.scheduledWindow(now);
        const dismissedStart = Number(Quiet._dismissedStart) || 0;
        if (activeWindow && activeWindow.start !== dismissedStart) {
            const endTime = TimeFormat.time(new Date(activeWindow.end), false, false);
            return `Active until ${endTime}`;
        }
        const days = plan.days ?? [];
        if (!days.some(d => !!d))
            return "No days selected";
        const [startH, startM] = String(plan.start ?? "22:00").split(":").map(Number);
        for (let offset = 0; offset <= 7; ++offset) {
            const candidate = new Date(now.getFullYear(), now.getMonth(), now.getDate() + offset, startH, startM, 0, 0);
            if (candidate <= now)
                continue;
            const dayIdx = (candidate.getDay() + 6) % 7;
            if (!days[dayIdx])
                continue;
            const prefix = offset === 0 ? "Today" : offset === 1 ? "Tomorrow" : dayFull[dayIdx].slice(0, 3);
            return `Next: ${prefix} ${TimeFormat.time(candidate, false, false)}`;
        }
        return "Off";
    }

    // Full Settings layout (Quiet hours + Days inside a SettingsSection).
    Loader {
        Layout.fillWidth: true
        active: !root.compact
        visible: active
        sourceComponent: settingsLayout
    }

    // Compact Control Center layout (From / To row + shared day chips).
    Loader {
        Layout.fillWidth: true
        active: root.compact
        visible: active
        sourceComponent: compactLayout
    }

    Component {
        id: settingsLayout

        ColumnLayout {
            spacing: 0

            SettingsRow {
                label: "Quiet hours"

                RowLayout {
                    spacing: root.metrics.controlGap ?? 8

                    Text {
                        text: "From"
                        textFormat: Text.PlainText
                        color: Theme.color.textSecondary
                        font.family: Theme.font.ui
                        font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                    }

                    TimeField {
                        fieldName: "Quiet start time"
                        enabled: root.controlsEnabled
                        value: root.schedule.start
                        onTimeCommitted: next => root.saveSchedule({ start: next })
                        onInvalidInput: msg => { root.errorText = msg; }
                    }

                    Text {
                        text: "To"
                        textFormat: Text.PlainText
                        color: Theme.color.textSecondary
                        font.family: Theme.font.ui
                        font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                    }

                    TimeField {
                        fieldName: "Quiet end time"
                        enabled: root.controlsEnabled
                        value: root.schedule.end
                        onTimeCommitted: next => root.saveSchedule({ end: next })
                        onInvalidInput: msg => { root.errorText = msg; }
                    }

                    Text {
                        visible: root.overnight
                        text: "+1 day"
                        textFormat: Text.PlainText
                        color: Theme.color.textSecondary
                        font.family: Theme.font.mono
                        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                        font.features: ({ "tnum": 1 })
                    }
                }
            }

            SettingsError {
                Layout.fillWidth: true
                Layout.bottomMargin: root.errorText.length > 0 ? (root.metrics.rowPadY ?? 8) : 0
                message: root.errorText
            }

            SettingsRow {
                label: "Days"
                note: root.daysSummary

                QuietDayChips {
                    days: root.schedule.days
                    controlsEnabled: root.controlsEnabled
                    onToggled: index => root.toggleDay(index)
                }
            }
        }
    }

    Component {
        id: compactLayout

        ColumnLayout {
            spacing: Theme.component.controlCenter?.sectionGap ?? 8

            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.component.controlCenter?.sectionGap ?? 8

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Theme.component.controlCenter?.listGap ?? 4

                    Text {
                        text: "FROM"
                        textFormat: Text.PlainText
                        color: Theme.color.textMuted
                        font.family: Theme.font.mono
                        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                        font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                        lineHeight: 1.0
                        renderType: Text.NativeRendering
                    }

                    TimeField {
                        Layout.fillWidth: true
                        fieldName: "Schedule start time"
                        bounds: root.bounds
                        enabled: root.controlsEnabled
                        value: root.schedule.start
                        onTimeCommitted: next => root.saveSchedule({ start: next })
                        onInvalidInput: msg => { root.errorText = msg; }
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Theme.component.controlCenter?.listGap ?? 4

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: root.metrics.navGap ?? 4

                        Text {
                            text: "TO"
                            textFormat: Text.PlainText
                            color: Theme.color.textMuted
                            font.family: Theme.font.mono
                            font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                            font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                            lineHeight: 1.0
                            renderType: Text.NativeRendering
                        }

                        Text {
                            visible: root.overnight
                            text: "+1 day"
                            textFormat: Text.PlainText
                            color: Theme.color.textSecondary
                            font.family: Theme.font.mono
                            font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                            font.features: ({ "tnum": 1 })
                            lineHeight: 1.0
                            renderType: Text.NativeRendering
                        }
                    }

                    TimeField {
                        Layout.fillWidth: true
                        fieldName: "Schedule end time"
                        bounds: root.bounds
                        enabled: root.controlsEnabled
                        value: root.schedule.end
                        onTimeCommitted: next => root.saveSchedule({ end: next })
                        onInvalidInput: msg => { root.errorText = msg; }
                    }
                }
            }

            QuietDayChips {
                Layout.fillWidth: true
                fillWidth: true
                days: root.schedule.days
                controlsEnabled: root.controlsEnabled
                onToggled: index => root.toggleDay(index)
            }

            SettingsError {
                message: root.errorText
            }
        }
    }
}
