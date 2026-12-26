import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules

// Shared Quiet weekly schedule editor (start time, end time, day chips) used by both
// Settings -> Notifications and Control Center -> Quiet.
// Writes directly to Settings "quiet.schedule" with 24-hour HH:MM validation.
ColumnLayout {
    id: root

    property bool compact: false
    property bool controlsEnabled: Settings.ready && !SettingsSystem.confirming
    property string errorText: ""

    readonly property var metrics: Theme.component.settings ?? ({})
    readonly property var dayShort: ["M", "T", "W", "T", "F", "S", "S"]
    readonly property var dayFull: ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
    readonly property var schedule: Settings.quietSchedule
    readonly property string summary: _nextScheduleText(schedule, ShellRegistry.now)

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

    // Full Settings layout (3 SettingsRow items inside a SettingsSection).
    Loader {
        Layout.fillWidth: true
        active: !root.compact
        visible: active
        sourceComponent: settingsLayout
    }

    // Compact Control Center layout (Start / End row + 7 day chips).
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
                label: "Start time"

                SettingsField {
                    fieldName: "Quiet start time"
                    implicitWidth: root.metrics.customLabelFieldWidth ?? 120
                    enabled: root.controlsEnabled
                    text: root.schedule.start
                    placeholderText: "22:00"
                    function _rebind() { text = Qt.binding(() => root.schedule.start); }
                    Keys.onEscapePressed: {
                        _rebind();
                        root.errorText = "";
                        focus = false;
                    }
                    onEditingFinished: {
                        const trimmed = text.trim();
                        if (trimmed !== root.schedule.start)
                            root.saveSchedule({ start: trimmed });
                        _rebind();
                    }
                    onActiveFocusChanged: {
                        if (!activeFocus)
                            _rebind();
                    }
                }
            }

            SettingsRow {
                label: "End time"

                SettingsField {
                    fieldName: "Quiet end time"
                    implicitWidth: root.metrics.customLabelFieldWidth ?? 120
                    enabled: root.controlsEnabled
                    text: root.schedule.end
                    placeholderText: "07:00"
                    function _rebind() { text = Qt.binding(() => root.schedule.end); }
                    Keys.onEscapePressed: {
                        _rebind();
                        root.errorText = "";
                        focus = false;
                    }
                    onEditingFinished: {
                        const trimmed = text.trim();
                        if (trimmed !== root.schedule.end)
                            root.saveSchedule({ end: trimmed });
                        _rebind();
                    }
                    onActiveFocusChanged: {
                        if (!activeFocus)
                            _rebind();
                    }
                }
            }

            SettingsRow {
                label: "Days"

                RowLayout {
                    spacing: root.metrics.navGap ?? 4

                    Repeater {
                        model: 7

                        delegate: Rectangle {
                            id: dayChip
                            required property int index
                            readonly property bool active: !!root.schedule.days?.[index]

                            implicitWidth: root.metrics.controlHeight ?? 28
                            implicitHeight: root.metrics.controlHeight ?? 28
                            radius: Theme.radius.control ?? 8
                            color: active ? Theme.color.accent : (dayMouse.containsMouse ? Theme.color.hover : Theme.color.well)
                            border.width: activeFocus || !active ? Theme.hairlineWidth : 0
                            border.color: activeFocus ? Theme.color.text : Theme.color.hairline
                            opacity: root.controlsEnabled ? 1.0 : 0.45
                            activeFocusOnTab: root.controlsEnabled

                            Accessible.role: Accessible.CheckBox
                            Accessible.name: root.dayFull[index]
                            Accessible.checked: active
                            Accessible.onPressAction: if (root.controlsEnabled) root.toggleDay(dayChip.index)

                            Keys.onSpacePressed: if (root.controlsEnabled && !event.isAutoRepeat) root.toggleDay(dayChip.index)
                            Keys.onReturnPressed: if (root.controlsEnabled && !event.isAutoRepeat) root.toggleDay(dayChip.index)
                            Keys.onEnterPressed: if (root.controlsEnabled && !event.isAutoRepeat) root.toggleDay(dayChip.index)

                            Text {
                                anchors.centerIn: parent
                                text: root.dayShort[dayChip.index]
                                textFormat: Text.PlainText
                                color: dayChip.active ? Theme.color.textOnAccent : Theme.color.textSecondary
                                font.family: Theme.font.mono
                                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                            }

                            MouseArea {
                                id: dayMouse
                                anchors.fill: parent
                                enabled: root.controlsEnabled
                                hoverEnabled: true
                                cursorShape: root.controlsEnabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onClicked: root.toggleDay(dayChip.index)
                            }
                        }
                    }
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

                    SettingsField {
                        Layout.fillWidth: true
                        fieldName: "Schedule start time"
                        enabled: root.controlsEnabled
                        text: root.schedule.start
                        placeholderText: "22:00"
                        font.family: Theme.font.mono
                        font.pixelSize: Theme.fontSizes.mono.body ?? 12
                        font.features: ({ "tnum": 1 })
                        function _rebind() { text = Qt.binding(() => root.schedule.start); }
                        Keys.onEscapePressed: event => {
                            event.accepted = true;
                            _rebind();
                            root.errorText = "";
                            focus = false;
                        }
                        onEditingFinished: {
                            const trimmed = text.trim();
                            if (trimmed !== root.schedule.start)
                                root.saveSchedule({ start: trimmed });
                            _rebind();
                        }
                        onActiveFocusChanged: {
                            if (!activeFocus)
                                _rebind();
                        }
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Theme.component.controlCenter?.listGap ?? 4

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

                    SettingsField {
                        Layout.fillWidth: true
                        fieldName: "Schedule end time"
                        enabled: root.controlsEnabled
                        text: root.schedule.end
                        placeholderText: "07:00"
                        font.family: Theme.font.mono
                        font.pixelSize: Theme.fontSizes.mono.body ?? 12
                        font.features: ({ "tnum": 1 })
                        function _rebind() { text = Qt.binding(() => root.schedule.end); }
                        Keys.onEscapePressed: event => {
                            event.accepted = true;
                            _rebind();
                            root.errorText = "";
                            focus = false;
                        }
                        onEditingFinished: {
                            const trimmed = text.trim();
                            if (trimmed !== root.schedule.end)
                                root.saveSchedule({ end: trimmed });
                            _rebind();
                        }
                        onActiveFocusChanged: {
                            if (!activeFocus)
                                _rebind();
                        }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: root.metrics.navGap ?? 4

                Repeater {
                    model: 7

                    delegate: Rectangle {
                        id: compactDayChip
                        required property int index
                        readonly property bool active: !!root.schedule.days?.[index]

                        Layout.fillWidth: true
                        implicitHeight: root.metrics.controlHeight ?? 28
                        radius: Theme.radius.control ?? 8
                        color: active ? Theme.color.accent : (compactDayMouse.containsMouse ? Theme.color.hover : Theme.color.well)
                        border.width: activeFocus || !active ? Theme.hairlineWidth : 0
                        border.color: activeFocus ? Theme.color.text : Theme.color.hairline
                        opacity: root.controlsEnabled ? 1.0 : 0.45
                        activeFocusOnTab: root.controlsEnabled

                        Accessible.role: Accessible.CheckBox
                        Accessible.name: root.dayFull[index]
                        Accessible.checked: active
                        Accessible.onPressAction: if (root.controlsEnabled) root.toggleDay(compactDayChip.index)

                        Keys.onSpacePressed: if (root.controlsEnabled && !event.isAutoRepeat) root.toggleDay(compactDayChip.index)
                        Keys.onReturnPressed: if (root.controlsEnabled && !event.isAutoRepeat) root.toggleDay(compactDayChip.index)
                        Keys.onEnterPressed: if (root.controlsEnabled && !event.isAutoRepeat) root.toggleDay(compactDayChip.index)

                        Text {
                            anchors.centerIn: parent
                            text: root.dayShort[compactDayChip.index]
                            textFormat: Text.PlainText
                            color: compactDayChip.active ? Theme.color.textOnAccent : Theme.color.textSecondary
                            font.family: Theme.font.mono
                            font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                        }

                        MouseArea {
                            id: compactDayMouse
                            anchors.fill: parent
                            enabled: root.controlsEnabled
                            hoverEnabled: true
                            cursorShape: root.controlsEnabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: root.toggleDay(compactDayChip.index)
                        }
                    }
                }
            }

            SettingsError {
                message: root.errorText
            }
        }
    }
}
