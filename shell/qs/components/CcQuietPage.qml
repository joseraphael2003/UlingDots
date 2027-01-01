import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules

// Quiet (Do Not Disturb) drill-in page inside Control Center:
// quick durations, For / Until / Range custom controls, weekly schedule editor,
// and Notification Center shortcut.
ColumnLayout {
    id: root

    signal back()
    signal openNotifications()

    property string tab: "for" // "for" | "until" | "range"
    property int forHours: 1
    property int forMinutes: 30
    property string untilText: ""
    property string rangeFromText: ""
    property string rangeToText: ""
    property string actionError: ""

    readonly property var cc: Theme.component.controlCenter ?? ({})
    readonly property var sm: Theme.component.settings ?? ({})
    readonly property date nowDate: ShellRegistry.now

    readonly property int forTotalMs: (forHours * 60 + forMinutes) * 60 * 1000
    readonly property bool forValid: forTotalMs > 0

    readonly property bool untilValid: _validTime(untilText.trim())
    readonly property var untilTarget: untilValid ? _resolveUntil(untilText.trim(), nowDate) : null

    readonly property bool rangeFromValid: _validTime(rangeFromText.trim())
    readonly property bool rangeToValid: _validTime(rangeToText.trim())
    readonly property var rangeResolved: (rangeFromValid && rangeToValid)
        ? _resolveRange(rangeFromText.trim(), rangeToText.trim(), nowDate)
        : null

    readonly property string stateText: Quiet.subtitle
    readonly property string scheduleSummary: scheduleEditor.summary
    readonly property bool scheduleEnabled: !!Settings.quietSchedule.enabled
    readonly property string rangeStatusText: {
        if (!Quiet.hasRange) {
            if (!rangeResolved)
                return "Use 24-hour HH:MM";
            const r = rangeResolved;
            const s = TimeFormat.time(r.start);
            const e = TimeFormat.time(r.end);
            return r.endNextDay
                ? (r.startDayLabel + " " + s + " - NEXT DAY " + e)
                : (r.startDayLabel + " " + s + "-" + e);
        }
        const startDate = new Date(Quiet.rangeStartMs);
        const endDate = new Date(Quiet.rangeEndMs);
        const s = TimeFormat.time(startDate);
        const e = TimeFormat.time(endDate);
        if (Quiet.rangeStartMs > nowDate.getTime()) {
            const startDay = new Date(startDate.getFullYear(), startDate.getMonth(), startDate.getDate());
            const today = new Date(nowDate.getFullYear(), nowDate.getMonth(), nowDate.getDate());
            const dayDiff = Math.round((startDay.getTime() - today.getTime()) / 86400000);
            const weekdayNames = ["SUN", "MON", "TUE", "WED", "THU", "FRI", "SAT"];
            const dayLabel = dayDiff === 0
                ? "TODAY"
                : (dayDiff === 1 ? "TOMORROW" : weekdayNames[startDate.getDay()]);
            const endNextDay = endDate.getFullYear() !== startDate.getFullYear()
                || endDate.getMonth() !== startDate.getMonth()
                || endDate.getDate() !== startDate.getDate();
            return dayLabel + " · " + s + "-" + e + (endNextDay ? " (+1D)" : "");
        }
        return "ACTIVE · ENDS " + e;
    }

    function _pad2(n) {
        return String(n).padStart(2, "0");
    }

    function _hhmm(d) {
        return _pad2(d.getHours()) + ":" + _pad2(d.getMinutes());
    }

    function _validTime(value) {
        return typeof value === "string" && /^([01][0-9]|2[0-3]):[0-5][0-9]$/.test(value);
    }

    function _defaultUntilDate(now) {
        const d = new Date(now.getFullYear(), now.getMonth(), now.getDate(), now.getHours() + 1, 0, 0, 0);
        if (d.getTime() - now.getTime() < 30 * 60 * 1000)
            d.setHours(d.getHours() + 1);
        return d;
    }

    function _defaultRangeStartDate(now) {
        const d = new Date(now.getFullYear(), now.getMonth(), now.getDate(), now.getHours(), now.getMinutes(), 0, 0);
        const rem = d.getMinutes() % 30;
        d.setMinutes(d.getMinutes() + (rem === 0 ? 30 : 30 - rem));
        return d;
    }

    function _resolveUntil(hhmm, now) {
        const parts = hhmm.split(":").map(Number);
        const d = new Date(now.getFullYear(), now.getMonth(), now.getDate(), parts[0], parts[1], 0, 0);
        let dayLabel = "TODAY";
        if (d.getTime() <= now.getTime()) {
            d.setDate(d.getDate() + 1);
            dayLabel = "TOMORROW";
        }
        return { date: d, dayLabel: dayLabel };
    }

    function _resolveRange(fromStr, toStr, now) {
        const fromParts = fromStr.split(":").map(Number);
        const toParts = toStr.split(":").map(Number);
        const start = new Date(now.getFullYear(), now.getMonth(), now.getDate(), fromParts[0], fromParts[1], 0, 0);
        let startDayLabel = "TODAY";
        if (start.getTime() <= now.getTime()) {
            start.setDate(start.getDate() + 1);
            startDayLabel = "TOMORROW";
        }
        const end = new Date(start.getFullYear(), start.getMonth(), start.getDate(), toParts[0], toParts[1], 0, 0);
        let endNextDay = false;
        if (end.getTime() <= start.getTime()) {
            end.setDate(end.getDate() + 1);
            endNextDay = true;
        }
        return { start: start, end: end, startDayLabel: startDayLabel, endNextDay: endNextDay };
    }

    function _syncRangeFields() {
        if (Quiet.hasRange && Quiet.rangeStartMs > 0 && Quiet.rangeEndMs > Quiet.rangeStartMs) {
            rangeFromText = _hhmm(new Date(Quiet.rangeStartMs));
            rangeToText = _hhmm(new Date(Quiet.rangeEndMs));
            return;
        }
        const now = new Date();
        const rStart = _defaultRangeStartDate(now);
        const rEnd = new Date(rStart.getTime() + 60 * 60 * 1000);
        rangeFromText = _hhmm(rStart);
        rangeToText = _hhmm(rEnd);
    }

    function _seedDefaults() {
        const now = new Date();
        untilText = _hhmm(_defaultUntilDate(now));
        _syncRangeFields();
        actionError = "";
    }

    function _applyFor() {
        if (!forValid)
            return;
        const ok = Quiet.setUntil(Date.now() + forTotalMs);
        actionError = ok ? "" : "Choose a future duration.";
    }

    function _applyUntil() {
        if (!untilTarget)
            return;
        const resolved = _resolveUntil(untilText.trim(), new Date());
        const ok = Quiet.setUntil(resolved.date.getTime());
        actionError = ok ? "" : "Enter a valid 24-hour time.";
    }

    function _applyOrClearRange() {
        if (Quiet.hasRange) {
            Quiet.clearRange();
            actionError = "";
            return;
        }
        if (!rangeResolved)
            return;
        const resolved = _resolveRange(rangeFromText.trim(), rangeToText.trim(), new Date());
        const ok = Quiet.setRange(resolved.start.getTime(), resolved.end.getTime());
        actionError = ok ? "" : "Enter a valid range.";
    }

    Component.onCompleted: _seedDefaults()

    Connections {
        target: Quiet
        function onHasRangeChanged() { Qt.callLater(() => root._syncRangeFields()); }
        function onRangeStartMsChanged() { if (Quiet.hasRange) Qt.callLater(() => root._syncRangeFields()); }
        function onRangeEndMsChanged() { if (Quiet.hasRange) Qt.callLater(() => root._syncRangeFields()); }
    }

    spacing: cc.gap ?? 12

    PageHeader {
        Layout.fillWidth: true
        title: "Quiet"
        onBackClicked: root.back()

        SettingsSwitch {
            label: "Quiet mode"
            checked: Quiet.active
            onToggled: next => Quiet.setEnabled(next)
        }
    }

    HDivider {}

    // Quick durations row
    ColumnLayout {
        Layout.fillWidth: true
        spacing: cc.sectionGap ?? 8

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: sm.navItemGap ?? 2
            Layout.rightMargin: sm.navItemGap ?? 2

            Text {
                Layout.fillWidth: true
                text: "QUICK"
                textFormat: Text.PlainText
                color: Theme.color.textMuted
                font.family: Theme.font.mono
                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                lineHeight: 1.0
                renderType: Text.NativeRendering
            }

            Text {
                text: root.stateText.toUpperCase()
                textFormat: Text.PlainText
                color: Quiet.active ? Theme.color.text : Theme.color.textSecondary
                font.family: Theme.font.mono
                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                font.features: ({ "tnum": 1 })
                lineHeight: 1.0
                renderType: Text.NativeRendering
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: cc.listGap ?? 4

            Repeater {
                model: [
                    { id: "30m", label: "30m" },
                    { id: "1h", label: "1h" },
                    { id: "tomorrow", label: "Until " + TimeFormat.time(new Date(2026, 0, 1, 7, 0, 0), false, false) },
                    { id: "indefinite", label: "Until off" }
                ]

                delegate: SettingsAction {
                    required property var modelData
                    readonly property bool isActive: Quiet.active && Quiet.mode === modelData.id

                    Layout.fillWidth: true
                    text: modelData.label
                    active: isActive
                    onClicked: {
                        if (isActive)
                            Quiet.setEnabled(false);
                        else
                            Quiet.setMode(modelData.id);
                    }
                }
            }
        }
    }

    HDivider {}

    // Custom timing: For | Until | Range
    ColumnLayout {
        Layout.fillWidth: true
        spacing: cc.sectionGap ?? 8

        SegmentedControl {
            Layout.fillWidth: true
            activeId: root.tab
            model: [
                { id: "for", label: "For" },
                { id: "until", label: "Until" },
                { id: "range", label: "Range" }
            ]
            onSelected: id => {
                root.tab = id;
                root.actionError = "";
            }
        }

        // FOR segment
        ColumnLayout {
            visible: root.tab === "for"
            Layout.fillWidth: true
            spacing: cc.sectionGap ?? 8

            RowLayout {
                Layout.fillWidth: true
                spacing: cc.sectionGap ?? 8

                Text {
                    Layout.fillWidth: true
                    text: "HOURS"
                    textFormat: Text.PlainText
                    color: Theme.color.textMuted
                    font.family: Theme.font.mono
                    font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                    font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                    lineHeight: 1.0
                    renderType: Text.NativeRendering
                }

                SettingsStepper {
                    id: hoursStepper
                    label: "Hours"
                    value: root.forHours
                    minimum: 0
                    maximum: 23
                    step: 1
                    suffix: "h"
                    onChanged: nextValue => root.forHours = nextValue
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: cc.sectionGap ?? 8

                Text {
                    Layout.fillWidth: true
                    text: "MINUTES"
                    textFormat: Text.PlainText
                    color: Theme.color.textMuted
                    font.family: Theme.font.mono
                    font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                    font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                    lineHeight: 1.0
                    renderType: Text.NativeRendering
                }

                SettingsStepper {
                    id: minutesStepper
                    label: "Minutes"
                    value: root.forMinutes
                    minimum: 0
                    maximum: 55
                    step: 5
                    suffix: "m"
                    onChanged: nextValue => root.forMinutes = nextValue
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: cc.sectionGap ?? 8

                Text {
                    Layout.fillWidth: true
                    text: root.forValid
                        ? ("ENDS " + TimeFormat.time(new Date(root.nowDate.getTime() + root.forTotalMs)))
                        : "Pick a duration"
                    textFormat: Text.PlainText
                    color: Theme.color.textSecondary
                    font.family: Theme.font.mono
                    font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                    font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                    font.features: ({ "tnum": 1 })
                    lineHeight: 1.0
                    renderType: Text.NativeRendering
                }

                SettingsAction {
                    variant: "primary"
                    text: "Start"
                    enabled: root.forValid || hoursStepper.edited || minutesStepper.edited
                    onClicked: root._applyFor()
                }
            }
        }

        // UNTIL segment
        ColumnLayout {
            visible: root.tab === "until"
            Layout.fillWidth: true
            spacing: cc.sectionGap ?? 8

            RowLayout {
                Layout.fillWidth: true
                spacing: cc.sectionGap ?? 8

                TimeField {
                    Layout.fillWidth: true
                    fieldName: "Quiet until time"
                    bounds: root
                    value: root.untilText
                    onTimeCommitted: next => {
                        root.untilText = next;
                        root.actionError = "";
                    }
                    onInvalidInput: msg => { root.actionError = msg; }
                }

                SettingsAction {
                    variant: "primary"
                    text: "Start"
                    enabled: root.untilValid
                    onClicked: root._applyUntil()
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: cc.listGap ?? 4

                Icon {
                    visible: !root.untilTarget
                    name: "error"
                    size: Theme.iconSizes.menu ?? 16
                    color: Theme.color.error
                }

                Text {
                    Layout.fillWidth: true
                    text: root.untilTarget
                        ? (root.untilTarget.dayLabel + " · " + TimeFormat.time(root.untilTarget.date))
                        : "Use 24-hour HH:MM"
                    textFormat: Text.PlainText
                    color: root.untilTarget ? Theme.color.textSecondary : Theme.color.errorText
                    font.family: Theme.font.mono
                    font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                    font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                    font.features: ({ "tnum": 1 })
                    lineHeight: 1.0
                    renderType: Text.NativeRendering
                }
            }
        }

        // RANGE segment
        ColumnLayout {
            visible: root.tab === "range"
            Layout.fillWidth: true
            spacing: cc.sectionGap ?? 8

            RowLayout {
                Layout.fillWidth: true
                spacing: cc.sectionGap ?? 8

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: cc.listGap ?? 4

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
                        fieldName: "Quiet range start time"
                        bounds: root
                        enabled: !Quiet.hasRange
                        value: root.rangeFromText
                        onTimeCommitted: next => {
                            root.rangeFromText = next;
                            root.actionError = "";
                        }
                        onInvalidInput: msg => { root.actionError = msg; }
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: cc.listGap ?? 4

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

                    TimeField {
                        Layout.fillWidth: true
                        fieldName: "Quiet range end time"
                        bounds: root
                        enabled: !Quiet.hasRange
                        value: root.rangeToText
                        onTimeCommitted: next => {
                            root.rangeToText = next;
                            root.actionError = "";
                        }
                        onInvalidInput: msg => { root.actionError = msg; }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: cc.sectionGap ?? 8

                RowLayout {
                    Layout.fillWidth: true
                    spacing: cc.listGap ?? 4

                    Icon {
                        visible: !Quiet.hasRange && !root.rangeResolved
                        name: "error"
                        size: Theme.iconSizes.menu ?? 16
                        color: Theme.color.error
                    }

                    Text {
                        Layout.fillWidth: true
                        text: root.rangeStatusText
                        textFormat: Text.PlainText
                        color: (!Quiet.hasRange && !root.rangeResolved)
                            ? Theme.color.errorText
                            : Theme.color.textSecondary
                        font.family: Theme.font.mono
                        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                        font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                        font.features: ({ "tnum": 1 })
                        elide: Text.ElideRight
                        lineHeight: 1.0
                        renderType: Text.NativeRendering
                    }
                }

                SettingsAction {
                    variant: Quiet.hasRange ? "default" : "primary"
                    text: Quiet.hasRange ? "Clear" : "Set"
                    enabled: Quiet.hasRange || !!root.rangeResolved
                    onClicked: root._applyOrClearRange()
                }
            }
        }

        SettingsError {
            message: root.actionError
        }
    }

    HDivider {}

    // Weekly schedule (shared QuietScheduleEditor)
    ColumnLayout {
        Layout.fillWidth: true
        spacing: cc.sectionGap ?? 8

        RowLayout {
            Layout.fillWidth: true
            spacing: cc.sectionGap ?? 8

            ColumnLayout {
                Layout.fillWidth: true
                spacing: sm.navItemGap ?? 2

                Text {
                    text: "SCHEDULE"
                    textFormat: Text.PlainText
                    color: Theme.color.textMuted
                    font.family: Theme.font.mono
                    font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                    font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                    lineHeight: 1.0
                    renderType: Text.NativeRendering
                }

                Text {
                    Layout.fillWidth: true
                    text: root.scheduleSummary
                    textFormat: Text.PlainText
                    color: Theme.color.textSecondary
                    font.family: Theme.font.ui
                    font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                    elide: Text.ElideRight
                    lineHeight: 1.2
                    renderType: Text.NativeRendering
                }
            }

            SettingsSwitch {
                label: "Schedule Quiet"
                checked: root.scheduleEnabled
                enabled: Settings.ready && !SettingsSystem.confirming
                onToggled: next => scheduleEditor.saveSchedule({ enabled: next })
            }
        }

        QuietScheduleEditor {
            bounds: root
            id: scheduleEditor
            Layout.fillWidth: true
            compact: true
            visible: root.scheduleEnabled
        }
    }

    HDivider {}

    // Notification Center quick jump
    Rectangle {
        id: notifJump
        readonly property bool hovered: notifJumpMouse.containsMouse

        Layout.fillWidth: true
        implicitHeight: cc.rowHeight ?? 36
        radius: Theme.radius.control ?? 8
        color: hovered ? Theme.color.hover : "transparent"
        activeFocusOnTab: true
        border.width: activeFocus ? Theme.hairlineWidth : 0
        border.color: Theme.color.text

        Accessible.role: Accessible.Button
        Accessible.name: "Notification Center"
        Accessible.onPressAction: root.openNotifications()

        Keys.onSpacePressed: event => {
            if (!event.isAutoRepeat) {
                event.accepted = true;
                root.openNotifications();
            }
        }
        Keys.onReturnPressed: event => {
            if (!event.isAutoRepeat) {
                event.accepted = true;
                root.openNotifications();
            }
        }
        Keys.onEnterPressed: event => {
            if (!event.isAutoRepeat) {
                event.accepted = true;
                root.openNotifications();
            }
        }

        Behavior on color {
            ColorAnimation {
                duration: Theme.motion.instant ?? 80
            }
        }

        RowLayout {
            anchors {
                fill: parent
                leftMargin: cc.rowPadX ?? 8
                rightMargin: cc.rowPadX ?? 8
            }
            spacing: cc.gap ?? 12

            Icon {
                name: "notifications"
                size: Theme.iconSizes.bar ?? 18
                color: Theme.color.textSecondary
            }

            Text {
                Layout.fillWidth: true
                text: "Notification Center"
                textFormat: Text.PlainText
                color: Theme.color.text
                font.family: Theme.font.ui
                font.pixelSize: Theme.fontSizes.ui.body ?? 13
                lineHeight: 1.2
                renderType: Text.NativeRendering
            }

            Text {
                text: String(Notifications.count)
                textFormat: Text.PlainText
                color: Theme.color.textSecondary
                font.family: Theme.font.mono
                font.pixelSize: Theme.fontSizes.mono.body ?? 12
                font.features: ({ "tnum": 1 })
                lineHeight: 1.0
                renderType: Text.NativeRendering
            }

            Icon {
                name: "chevron_right"
                size: Theme.iconSizes.bar ?? 18
                color: Theme.color.textMuted
            }
        }

        MouseArea {
            id: notifJumpMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.openNotifications()
        }
    }
}
