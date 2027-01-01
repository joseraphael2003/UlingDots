import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.services
import qs.modules

ColumnLayout {
    id: root

    property string customError: ""
    property string timeError: ""
    property string manualError: ""
    property bool timeLoading: true
    property bool timeReady: false
    property bool timeBusy: false
    property bool ntpEnabled: true
    property bool canNtp: true
    property string systemTimezone: ""
    property var allTimezones: []
    property bool zonesLoading: true
    property bool tzMismatch: false
    property string _targetTz: ""
    property var _showExit: null
    property var _showOut: null
    property var _zonesExit: null
    property var _zonesOut: null
    property string _actionKind: ""
    property var _actionExit: null
    property var _actionErr: null
    property var _offsetExit: null
    property var _offsetOut: null

    readonly property var metrics: Theme.component.settings ?? ({})
    readonly property bool controlsEnabled: !SettingsSystem.confirming
    readonly property bool atCap: Settings.worldZones.length >= Settings.maxWorldZones
    readonly property var filteredCities: {
        const query = citySearch.text.trim().toLowerCase();
        const existing = new Set(Settings.worldZones.map(z => z.tz));
        return WorldClock.cities.filter(city => {
            if (existing.has(city.tz))
                return false;
            if (!query)
                return true;
            return city.label.toLowerCase().includes(query) || city.tz.toLowerCase().includes(query);
        });
    }
    readonly property bool tzPickerOpen: tzSearch.activeFocus || tzSearch.text.trim().length > 0
    readonly property var filteredTimezones: {
        const query = tzSearch.text.trim().toLowerCase();
        return root.allTimezones.filter(tz => {
            if (!query)
                return true;
            return tz.toLowerCase().includes(query);
        });
    }

    spacing: metrics.sectionGap ?? 16

    Component.onCompleted: {
        refreshTimeState();
        loadTimezones();
    }

    function refreshTimeState() {
        if (showProc.running)
            return;
        _showExit = null;
        _showOut = null;
        showProc.running = true;
    }

    function loadTimezones() {
        if (listZonesProc.running)
            return;
        zonesLoading = true;
        _zonesExit = null;
        _zonesOut = null;
        listZonesProc.running = true;
    }

    function _finishShow() {
        if (_showExit === null || _showOut === null)
            return;
        const code = _showExit;
        const out = _showOut;
        _showExit = null;
        _showOut = null;
        timeLoading = false;
        if (code !== 0) {
            if (!timeReady)
                timeError = "Could not read system time settings.";
            return;
        }
        const lines = String(out).split(/\r?\n/);
        let nextNtp = ntpEnabled;
        let nextCanNtp = canNtp;
        let nextTz = systemTimezone;
        for (const line of lines) {
            const eq = line.indexOf("=");
            if (eq < 0)
                continue;
            const k = line.slice(0, eq).trim();
            const v = line.slice(eq + 1).trim();
            if (k === "NTP")
                nextNtp = v === "yes";
            else if (k === "CanNTP")
                nextCanNtp = v === "yes";
            else if (k === "Timezone")
                nextTz = v;
        }
        ntpEnabled = nextNtp;
        canNtp = nextCanNtp;
        systemTimezone = nextTz;
        timeReady = true;
    }

    function _finishListZones() {
        if (_zonesExit === null || _zonesOut === null)
            return;
        const code = _zonesExit;
        const out = _zonesOut;
        _zonesExit = null;
        _zonesOut = null;
        zonesLoading = false;
        if (code !== 0)
            return;
        allTimezones = String(out)
            .split(/\r?\n/)
            .map(s => s.trim())
            .filter(s => s.length > 0);
    }

    function _finishAction() {
        if (_actionExit === null || _actionErr === null)
            return;
        const code = _actionExit;
        const err = _actionErr;
        const kind = _actionKind;
        _actionExit = null;
        _actionErr = null;
        _actionKind = "";
        timeBusy = false;
        if (code !== 0) {
            const fallback = kind === "ntp" ? "Could not update automatic time."
                : kind === "timezone" ? "Could not change time zone."
                : "Could not set date and time.";
            timeError = _formatAuthError(err, fallback);
            refreshTimeState();
            return;
        }
        timeError = "";
        refreshTimeState();
        if (kind === "timezone")
            _checkOffsetMismatch(_targetTz);
    }

    function _finishOffset() {
        if (_offsetExit === null || _offsetOut === null)
            return;
        const code = _offsetExit;
        const out = _offsetOut;
        _offsetExit = null;
        _offsetOut = null;
        if (code !== 0) {
            tzMismatch = false;
            return;
        }
        const parsed = Number(String(out).trim());
        const currentShellOffset = -new Date().getTimezoneOffset() * 60;
        tzMismatch = Number.isFinite(parsed) && parsed !== currentShellOffset;
    }

    function _formatAuthError(stderrText, fallback) {
        const raw = String(stderrText ?? "").trim();
        if (/cancel|dismiss|authoriz|polkit|not authorized|authentication|access denied/i.test(raw))
            return "Authentication was cancelled. No change was made.";
        return raw.length > 0 ? raw : fallback;
    }

    function _runTimeAction(kind, args) {
        if (timeBusy || actionProc.running || SettingsSystem.confirming)
            return false;
        timeError = "";
        manualError = "";
        _actionKind = kind;
        _actionExit = null;
        _actionErr = null;
        timeBusy = true;
        actionProc.command = args;
        actionProc.running = true;
        return true;
    }

    function setNtp(enabled) {
        _runTimeAction("ntp", ["timedatectl", "set-ntp", enabled ? "true" : "false"]);
    }

    function setTimezone(tz) {
        if (!tz || tz === systemTimezone)
            return;
        _targetTz = tz;
        tzSearch.text = "";
        _runTimeAction("timezone", ["timedatectl", "set-timezone", tz]);
    }

    function validateManualDateTime(dateText, timeText) {
        const d = String(dateText ?? "").trim();
        const t = String(timeText ?? "").trim();
        if (!/^\d{4}-\d{2}-\d{2}$/.test(d))
            return { ok: false, error: "Enter date as YYYY-MM-DD." };
        const [year, month, day] = d.split("-").map(Number);
        const probe = new Date(Date.UTC(year, month - 1, day));
        if (probe.getUTCFullYear() !== year || probe.getUTCMonth() !== month - 1 || probe.getUTCDate() !== day)
            return { ok: false, error: "Enter a valid calendar date." };
        const tm = t.match(/^([01][0-9]|2[0-3]):([0-5][0-9])(?::([0-5][0-9]))?$/);
        if (!tm)
            return { ok: false, error: "Enter time as 24-hour HH:MM or HH:MM:SS." };
        const seconds = tm[3] ?? "00";
        return { ok: true, value: `${d} ${tm[1]}:${tm[2]}:${seconds}` };
    }

    function applyManualTime() {
        if (ntpEnabled)
            return;
        const checked = validateManualDateTime(manualDateField.text, manualTimeField.text);
        if (!checked.ok) {
            manualError = checked.error;
            return;
        }
        manualError = "";
        _runTimeAction("time", ["timedatectl", "set-time", checked.value]);
    }

    function _checkOffsetMismatch(tz) {
        if (!tz || offsetProc.running)
            return;
        _offsetExit = null;
        _offsetOut = null;
        offsetProc.command = ["python3", "-c", "import datetime,sys,zoneinfo; print(int(datetime.datetime.now(zoneinfo.ZoneInfo(sys.argv[1])).utcoffset().total_seconds()))", tz];
        offsetProc.running = true;
    }

    function addCustomZone() {
        const tz = customTz.text.trim();
        const label = customLabel.text.trim();
        if (!tz) {
            customError = "Enter an IANA timezone such as America/Detroit.";
            return;
        }
        if (atCap) {
            customError = `Maximum of ${Settings.maxWorldZones} world clocks reached.`;
            return;
        }
        if (Settings.worldZones.some(z => z.tz === tz)) {
            customError = `${tz} is already in your world clocks.`;
            return;
        }
        if (label.length > 32) {
            customError = "Label must be 32 characters or fewer.";
            return;
        }
        customError = "";
        WorldClock.validateZone(tz, ok => {
            if (!ok) {
                customError = `Unknown time zone: ${tz}`;
                return;
            }
            if (atCap) {
                customError = `Maximum of ${Settings.maxWorldZones} world clocks reached.`;
                return;
            }
            if (Settings.worldZones.some(z => z.tz === tz)) {
                customError = `${tz} is already in your world clocks.`;
                return;
            }
            if (!Settings.addZone(tz, label)) {
                customError = "Invalid IANA timezone. Use Area/Location (e.g. Europe/Paris or UTC).";
                return;
            }
            customTz.text = "";
            customLabel.text = "";
        });
    }

    Process {
        id: showProc
        command: ["timedatectl", "show", "--property=NTP", "--property=CanNTP", "--property=Timezone"]
        stdout: StdioCollector {
            onStreamFinished: {
                root._showOut = text;
                root._finishShow();
            }
        }
        onExited: code => {
            root._showExit = code;
            root._finishShow();
        }
    }

    Process {
        id: listZonesProc
        command: ["timedatectl", "list-timezones"]
        stdout: StdioCollector {
            onStreamFinished: {
                root._zonesOut = text;
                root._finishListZones();
            }
        }
        onExited: code => {
            root._zonesExit = code;
            root._finishListZones();
        }
    }

    Process {
        id: actionProc
        stdout: StdioCollector {}
        stderr: StdioCollector {
            onStreamFinished: {
                root._actionErr = text;
                root._finishAction();
            }
        }
        onExited: code => {
            root._actionExit = code;
            root._finishAction();
        }
    }

    Process {
        id: offsetProc
        stdout: StdioCollector {
            onStreamFinished: {
                root._offsetOut = text;
                root._finishOffset();
            }
        }
        onExited: code => {
            root._offsetExit = code;
            root._finishOffset();
        }
    }

    SettingsError { message: root.timeError }

    SettingsSection {
        title: "Date & time"

        SettingsRow {
            label: "Automatic time"
            note: !root.timeReady ? "Reading system time settings…"
                : !root.canNtp ? "Automatic network time is unavailable"
                : "Synchronize clock automatically with NTP"
            divider: false

            SettingsSwitch {
                label: "Automatic time"
                checked: root.ntpEnabled
                enabled: root.controlsEnabled && root.timeReady && root.canNtp && !root.timeBusy
                onToggled: next => root.setNtp(next)
            }
        }

        SettingsRow {
            label: "Time zone"
            note: root.systemTimezone || "Unknown"

            SettingsField {
                id: tzSearch
                fieldName: "Search time zones"
                iconName: "search"
                placeholderText: "Search time zones…"
                clearable: true
                enabled: root.controlsEnabled && root.timeReady && !root.timeBusy
            }
        }

        ListView {
            id: tzPicker
            Layout.fillWidth: true
            Layout.preferredHeight: Math.min(contentHeight, root.metrics.pickerMaxHeight ?? 192)
            Layout.topMargin: root.metrics.navGap ?? 4
            Layout.bottomMargin: root.metrics.navGap ?? 4
            visible: root.tzPickerOpen && root.filteredTimezones.length > 0
            model: root.filteredTimezones
            spacing: root.metrics.pickerListGap ?? 2
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Controls.ScrollBar.vertical: Controls.ScrollBar {
                id: tzBar
                policy: Controls.ScrollBar.AsNeeded
                visible: size < 0.999
                hoverEnabled: true
                contentItem: Rectangle {
                    implicitWidth: root.metrics.scrollBarWidth ?? 4
                    radius: Theme.radius.pill ?? 999
                    color: Theme.color.textMuted
                    opacity: tzBar.active || tzBar.hovered ? (root.metrics.scrollBarOpacity ?? 0.55) : 0
                    Behavior on opacity { NumberAnimation { duration: Theme.motion.quick ?? 140 } }
                }
                background: null
            }

            delegate: RowLayout {
                id: tzRow
                required property string modelData
                width: tzPicker.width - (tzBar.visible ? tzBar.width + (root.metrics.navGap ?? 4) : 0)
                height: root.metrics.pickerRowHeight ?? 32
                spacing: root.metrics.controlGap ?? 8

                Text {
                    Layout.fillWidth: true
                    text: tzRow.modelData
                    textFormat: Text.PlainText
                    color: tzRow.modelData === root.systemTimezone ? Theme.color.accentText : Theme.color.text
                    font.family: Theme.font.mono
                    font.pixelSize: Theme.fontSizes.mono.body ?? 12
                    elide: Text.ElideRight
                }

                SettingsAction {
                    text: tzRow.modelData === root.systemTimezone ? "Current" : "Use"
                    enabled: root.controlsEnabled && !root.timeBusy && tzRow.modelData !== root.systemTimezone
                    Accessible.name: "Use time zone " + tzRow.modelData
                    onClicked: root.setTimezone(tzRow.modelData)
                }
            }
        }

        SettingsRow {
            visible: root.tzPickerOpen && (root.zonesLoading || root.filteredTimezones.length === 0)
            label: root.zonesLoading ? "Loading time zones…" : "No matching time zones"
        }

        SettingsRow {
            visible: root.tzMismatch
            label: "Reload shell"
            note: "The shell is still using the previous time zone offset."

            SettingsAction {
                text: "Reload shell"
                enabled: Settings.ready && !Settings.saving && !SettingsSystem.busy && !SettingsSystem.confirming
                onClicked: Quickshell.reload(true)
            }
        }

        SettingsRow {
            visible: root.timeReady && !root.ntpEnabled
            label: "Manual date & time"
            note: "Use YYYY-MM-DD and 24-hour HH:MM[:SS]"

            SettingsField {
                id: manualDateField
                Layout.preferredWidth: root.metrics.customLabelFieldWidth ?? 120
                fieldName: "Manual date"
                placeholderText: "YYYY-MM-DD"
                enabled: root.controlsEnabled && !root.timeBusy
                onAccepted: root.applyManualTime()
            }

            SettingsField {
                id: manualTimeField
                Layout.preferredWidth: root.metrics.customLabelFieldWidth ?? 120
                fieldName: "Manual time"
                placeholderText: "HH:MM:SS"
                enabled: root.controlsEnabled && !root.timeBusy
                onAccepted: root.applyManualTime()
            }

            SettingsAction {
                text: "Set"
                enabled: root.controlsEnabled && !root.timeBusy
                onClicked: root.applyManualTime()
            }
        }

        SettingsError {
            visible: root.manualError.length > 0 && root.timeReady && !root.ntpEnabled
            message: root.manualError
        }

        SettingsRow {
            label: "Use 12-hour clock"
            note: "Preview: " + TimeFormat.time(ShellRegistry.now, Settings.showSeconds, false)

            SettingsSwitch {
                label: "Use 12-hour clock"
                checked: Settings.use12Hour
                enabled: Settings.ready && root.controlsEnabled
                onToggled: next => Settings.set("time.use12Hour", next)
            }
        }

        SettingsRow {
            label: "Show seconds"
            note: "Show seconds on the top-bar clock"

            SettingsSwitch {
                label: "Show seconds"
                checked: Settings.showSeconds
                enabled: Settings.ready && root.controlsEnabled
                onToggled: next => Settings.set("time.showSeconds", next)
            }
        }
    }

    SettingsSection {
        title: "World clocks"

        SettingsRow {
            visible: Settings.worldZones.length === 0
            divider: false
            label: "No world clocks"
            note: `Add up to ${Settings.maxWorldZones} zones below to show in the Clock popup`
        }

        Repeater {
            model: WorldClock.rows
            delegate: SettingsRow {
                id: zoneRow
                required property var modelData
                required property int index
                divider: index > 0
                label: modelData.label
                note: modelData.tz

                SettingsValue {
                    text: zoneRow.modelData.utcOffsetLabel
                        ? `${zoneRow.modelData.time} · ${zoneRow.modelData.utcOffsetLabel}`
                        : zoneRow.modelData.time
                }

                SettingsAction {
                    iconName: "close"
                    variant: "ghost"
                    danger: true
                    enabled: Settings.ready
                    Accessible.name: "Remove " + zoneRow.modelData.label
                    onClicked: Settings.removeZone(zoneRow.modelData.tz)
                }
            }
        }

        SettingsRow {
            visible: Settings.worldZones.length > 0
            label: "Saved zones"
            note: root.atCap
                ? "Maximum reached — remove a zone to add another"
                : "Sorted automatically by time zone (West to East)"

            SettingsValue {
                text: `${Settings.worldZones.length} / ${Settings.maxWorldZones}`
            }
        }
    }

    SettingsSection {
        title: "Add world clock"

        SettingsRow {
            label: "Search cities"
            note: "Pick from curated cities"
            divider: false

            SettingsField {
                id: citySearch
                fieldName: "Search cities"
                iconName: "search"
                placeholderText: "City or IANA zone"
                clearable: true
            }
        }

        Flickable {
            id: pickerScroll
            Layout.fillWidth: true
            Layout.preferredHeight: Math.min(pickerList.implicitHeight, Math.round((root.metrics.pickerMaxHeight ?? 202) * Theme.textScale))
            Layout.topMargin: root.metrics.navGap ?? 4
            Layout.bottomMargin: root.metrics.navGap ?? 4
            visible: root.filteredCities.length > 0
            contentWidth: width
            contentHeight: pickerList.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            clip: true

            Controls.ScrollBar.vertical: Controls.ScrollBar {
                id: pickerBar
                policy: Controls.ScrollBar.AsNeeded
                visible: size < 0.999
                hoverEnabled: true
                contentItem: Rectangle {
                    implicitWidth: root.metrics.scrollBarWidth ?? 4
                    radius: Theme.radius.pill ?? 999
                    color: Theme.color.textMuted
                    opacity: pickerBar.active || pickerBar.hovered ? (root.metrics.scrollBarOpacity ?? 0.55) : 0
                    Behavior on opacity { NumberAnimation { duration: Theme.motion.quick ?? 140 } }
                }
                background: null
            }

            ColumnLayout {
                id: pickerList
                width: pickerScroll.width - (pickerBar.visible ? pickerBar.width + (root.metrics.navGap ?? 4) : 0)
                spacing: root.metrics.pickerListGap ?? 2

                Repeater {
                    model: root.filteredCities
                    delegate: RowLayout {
                        id: cityRow
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.minimumHeight: root.metrics.pickerRowHeight ?? 32
                        spacing: root.metrics.controlGap ?? 8

                        Text {
                            text: cityRow.modelData.label
                            textFormat: Text.PlainText
                            color: Theme.color.text
                            font.family: Theme.font.ui
                            font.pixelSize: Theme.fontSizes.ui.body ?? 13
                            elide: Text.ElideRight
                        }

                        Text {
                            Layout.fillWidth: true
                            text: cityRow.modelData.tz
                            textFormat: Text.PlainText
                            color: Theme.color.textMuted
                            font.family: Theme.font.mono
                            font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                            elide: Text.ElideRight
                        }

                        SettingsAction {
                            text: "Add"
                            enabled: Settings.ready && !root.atCap
                            onClicked: {
                                root.customError = "";
                                Settings.addZone(cityRow.modelData.tz, cityRow.modelData.label);
                            }
                        }
                    }
                }
            }
        }

        SettingsRow {
            visible: root.filteredCities.length === 0
            label: "No matching cities"
            note: "Use Custom IANA timezone below for any other zone"
        }

        SettingsRow {
            label: "Custom IANA timezone"
            note: "e.g. America/Detroit or Pacific/Fiji"

            SettingsField {
                id: customTz
                Layout.preferredWidth: root.metrics.customTzFieldWidth ?? 160
                fieldName: "IANA timezone"
                placeholderText: "Area/Location"
                enabled: Settings.ready && !root.atCap
                onAccepted: root.addCustomZone()
            }

            SettingsField {
                id: customLabel
                Layout.preferredWidth: Math.round((root.metrics.customLabelFieldWidth ?? 120) * Theme.textScale)
                fieldName: "Custom label"
                placeholderText: "Label (optional)"
                enabled: Settings.ready && !root.atCap
                onAccepted: root.addCustomZone()
            }

            SettingsAction {
                text: "Add"
                enabled: Settings.ready && !root.atCap && customTz.text.trim().length > 0
                onClicked: root.addCustomZone()
            }
        }

        SettingsError {
            Layout.topMargin: root.metrics.navGap ?? 4
            Layout.bottomMargin: root.metrics.controlGap ?? 8
            message: root.customError
        }
    }

    SettingsSection {
        title: "Focus timer"

        TimersError {}

        SettingsRow {
            label: "Work length"
            note: Timers.active ? "Stop the active focus timer to change defaults" : "Default focus round length"
            divider: false

            SettingsStepper {
                label: "Work length"
                enabled: Timers.ready && !Timers.active
                value: Timers.workMinutes
                minimum: 1
                maximum: Timers.maxMinutes
                suffix: " min"
                onChanged: next => Timers.setLength(true, next)
            }
        }

        SettingsRow {
            label: "Break length"
            note: "Short break between focus rounds"

            SettingsStepper {
                label: "Break length"
                enabled: Timers.ready && !Timers.active
                value: Timers.breakMinutes
                minimum: 1
                maximum: Timers.maxMinutes
                suffix: " min"
                onChanged: next => Timers.setLength(false, next)
            }
        }

        SettingsRow {
            label: "Island countdown shimmer"
            note: "Subtle light sweep across the top-bar countdown while running"

            SettingsSwitch {
                label: "Island countdown shimmer"
                enabled: Timers.ready
                checked: Timers.shimmer
                onToggled: next => Timers.setShimmer(next)
            }
        }
    }
}
