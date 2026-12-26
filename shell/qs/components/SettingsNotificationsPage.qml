import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules

ColumnLayout {
    id: root

    readonly property var metrics: Theme.component.settings ?? ({})
    readonly property bool controlsEnabled: Settings.ready && !SettingsSystem.confirming

    property string expandedAppKey: ""
    property string filterText: ""
    property var _appOrderSnapshot: []

    readonly property var schedule: Settings.quietSchedule
    readonly property var displayedApps: {
        const query = filterText.trim().toLowerCase();
        const source = _appOrderSnapshot;
        if (!query)
            return source;
        return source.filter(app => {
            const hay = `${app.name ?? ""} ${app.desktopEntry ?? ""} ${app.key ?? ""}`.toLowerCase();
            return hay.includes(query);
        });
    }

    spacing: metrics.sectionGap ?? 16

    Component.onCompleted: _syncAppSnapshot()

    Connections {
        target: Notifications
        function onKnownAppsChanged() {
            root._syncAppSnapshot();
        }
    }

    onExpandedAppKeyChanged: {
        if (!expandedAppKey)
            _syncAppSnapshot();
    }

    // Freeze row order while an expander is open so incoming notifications do not jump rows.
    function _syncAppSnapshot() {
        const live = Notifications.knownApps ?? [];
        if (!expandedAppKey) {
            _appOrderSnapshot = live.slice();
            return;
        }
        const byKey = {};
        for (const app of live)
            byKey[app.key] = app;
        const kept = [];
        const seen = {};
        for (const old of _appOrderSnapshot) {
            if (byKey[old.key]) {
                kept.push(byKey[old.key]);
                seen[old.key] = true;
            }
        }
        for (const app of live) {
            if (!seen[app.key])
                kept.push(app);
        }
        _appOrderSnapshot = kept;
    }

    function _rulesFor(key) {
        const entry = Settings.notificationApps?.[key];
        if (!entry)
            return { enabled: true, banners: true, history: true, sound: false, critical: true };
        return {
            enabled: entry.enabled !== false,
            banners: entry.banners !== false,
            history: entry.history !== false,
            sound: entry.sound === true,
            critical: entry.critical !== false
        };
    }

    function _setAppRule(key, field, value) {
        const nextMap = {};
        const currentMap = Settings.notificationApps ?? ({});
        for (const k of Object.keys(currentMap)) {
            const entry = currentMap[k];
            nextMap[k] = {
                enabled: entry.enabled !== false,
                banners: entry.banners !== false,
                history: entry.history !== false,
                sound: entry.sound === true,
                critical: entry.critical !== false
            };
        }
        const updated = _rulesFor(key);
        updated[field] = !!value;
        nextMap[key] = updated;
        Settings.set("notifications.apps", nextMap);
    }

    SettingsError { message: Notifications.loadError }
    SettingsError { message: Quiet.loadError }
    SettingsError { message: scheduleEditor.errorText }

    SettingsSection {
        title: "Quiet"

        SettingsRow {
            label: "Quiet mode"
            note: Quiet.active ? Quiet.subtitle : "Off"
            divider: false

            SettingsSwitch {
                label: "Quiet mode"
                checked: Quiet.active
                enabled: !SettingsSystem.confirming
                onToggled: next => Quiet.setEnabled(next)
            }
        }

        SettingsRow {
            label: "Schedule Quiet"
            note: scheduleEditor.summary

            SettingsSwitch {
                label: "Schedule Quiet"
                checked: !!root.schedule.enabled
                enabled: root.controlsEnabled
                onToggled: next => scheduleEditor.saveSchedule({ enabled: next })
            }
        }

        QuietScheduleEditor {
            id: scheduleEditor
            Layout.fillWidth: true
            controlsEnabled: root.controlsEnabled
        }

        SettingsRow {
            label: "Allow critical alerts during Quiet"

            SettingsSwitch {
                label: "Allow critical alerts during Quiet"
                checked: Settings.quietAllowCritical
                enabled: root.controlsEnabled
                onToggled: next => Settings.set("quiet.allowCritical", next)
            }
        }
    }

    SettingsSection {
        title: "Apps"

        SettingsRow {
            label: "Filter apps"
            divider: false

            SettingsField {
                fieldName: "Filter apps"
                iconName: "search"
                placeholderText: "Search apps"
                clearable: true
                text: root.filterText
                onTextChanged: root.filterText = text
            }
        }

        SettingsRow {
            visible: root._appOrderSnapshot.length === 0
            label: "Apps appear here after their first notification"
        }

        SettingsRow {
            visible: root._appOrderSnapshot.length > 0 && root.displayedApps.length === 0
            label: "No matching apps"
        }

        Repeater {
            model: root.displayedApps

            delegate: SettingsAppRow {
                id: appRow
                required property var modelData
                required property int index

                app: modelData
                rules: root._rulesFor(modelData.key)
                expanded: root.expandedAppKey === modelData.key
                divider: true
                controlsEnabled: root.controlsEnabled
                onToggleExpanded: {
                    root.expandedAppKey = root.expandedAppKey === modelData.key ? "" : modelData.key;
                }
                onRuleChanged: (field, value) => root._setAppRule(modelData.key, field, value)
            }
        }
    }
}
