import QtQuick
import QtQuick.Layouts
import qs.services

ColumnLayout {
    id: root

    readonly property var sm: Theme.component.settings ?? ({})
    readonly property bool canEdit: SettingsSystem.managed && Settings.ready && !SettingsSystem.busy && !SettingsSystem.confirming

    property string draftClass: ""
    property int draftWorkspace: 1
    property bool draftFollow: true

    readonly property var workspaceChoices: {
        const list = [];
        for (let i = 1; i <= 10; ++i)
            list.push({ label: "Workspace " + i, value: i });
        return list;
    }

    // Open window initial classes, excluding our own shell/Settings windows.
    readonly property var openWindowClasses: {
        const seen = Object.create(null);
        const list = [];
        const wins = Windows.windows;
        for (let i = 0; i < wins.length; ++i) {
            const w = wins[i];
            const cls = String(w?.initialClass || "").trim();
            if (!cls)
                continue;
            const lower = cls.toLowerCase();
            if (lower === "org.quickshell" || lower === "uling-dots-settings" || w.appKey === "uling-dots-settings")
                continue;
            if (seen[cls])
                continue;
            seen[cls] = true;
            list.push({ label: cls + " (" + Windows.appDisplayName(w) + ")", value: cls });
        }
        return list;
    }

    spacing: sm.sectionGap ?? 16

    function addOrReplaceRule(appClass, ws, follow) {
        const cls = String(appClass ?? "").trim();
        if (!cls || cls.length > 128)
            return;
        const filtered = Settings.workspaceRules.filter(r => r.app !== cls);
        if (filtered.length >= Settings.maxWorkspaceRules)
            return;
        const next = filtered.concat([{ app: cls, workspace: Number(ws), follow: !!follow }]);
        SettingsSystem.applyWorkspaces({ rules: next });
        classField.text = "";
    }

    function updateRule(index, patch) {
        const next = Settings.workspaceRules.slice();
        if (index < 0 || index >= next.length)
            return;
        next[index] = Object.assign({}, next[index], patch);
        SettingsSystem.applyWorkspaces({ rules: next });
    }

    function removeRule(index) {
        const next = Settings.workspaceRules.filter((_, i) => i !== index);
        SettingsSystem.applyWorkspaces({ rules: next });
    }

    SettingsWarning {
        message: !SettingsSystem.managed ? SettingsSystem.managedReason : ""
    }

    SettingsError {
        message: SettingsSystem.workspacesError
    }

    SettingsSection {
        title: "Workspaces"

        SettingsRow {
            label: "Enable workspaces"
            note: "When off, workspace shortcuts, scroll and swipe do nothing, hidden windows move to the visible workspace, and rules pause."
            divider: false

            SettingsSwitch {
                label: "Enable workspaces"
                checked: Settings.workspacesEnabled
                enabled: root.canEdit
                onToggled: next => SettingsSystem.applyWorkspaces({ enabled: next })
            }
        }

        SettingsRow {
            label: "Workspace indicator"
            note: Settings.workspacesEnabled ? "Shown in the top bar. Move it in Panels & dock."
                : "Needs workspaces"

            SettingsSwitch {
                label: "Workspace indicator"
                checked: Settings.itemShown("workspaces")
                enabled: Settings.ready && Settings.workspacesEnabled
                onToggled: next => Settings.setItemShown("workspaces", next)
            }
        }
    }

    SettingsSection {
        title: "App rules"

        SettingsRow {
            label: "No app rules"
            note: "Add a rule below to open new windows of an app on a chosen workspace."
            divider: false
            visible: Settings.workspaceRules.length === 0
        }

        Repeater {
            model: Settings.workspaceRules
            delegate: SettingsRow {
                required property var modelData
                required property int index

                label: modelData.app
                note: modelData.follow ? "Goes there when it opens" : "Opens there in the background"
                divider: index > 0
                opacity: Settings.workspacesEnabled ? 1.0 : 0.55

                RowLayout {
                    spacing: root.sm.controlGap ?? 8

                    SettingsChoice {
                        label: "Workspace for " + modelData.app
                        model: root.workspaceChoices
                        selectedValue: modelData.workspace
                        enabled: root.canEdit && Settings.workspacesEnabled
                        onSelected: value => root.updateRule(index, { workspace: Number(value) })
                    }

                    SettingsSwitch {
                        label: "Go there when " + modelData.app + " opens"
                        checked: !!modelData.follow
                        enabled: root.canEdit && Settings.workspacesEnabled
                        onToggled: next => root.updateRule(index, { follow: next })
                    }

                    SettingsAction {
                        text: "Remove"
                        variant: "ghost"
                        enabled: root.canEdit && Settings.workspacesEnabled
                        onClicked: root.removeRule(index)
                    }
                }
            }
        }

        SettingsRow {
            label: "Add rule"
            note: "A second rule for the same window class replaces the first."
            divider: true

            ColumnLayout {
                Layout.fillWidth: true
                spacing: root.sm.controlGap ?? 8

                RowLayout {
                    Layout.fillWidth: true
                    spacing: root.sm.controlGap ?? 8

                    SettingsChoice {
                        visible: root.openWindowClasses.length > 0
                        label: "Pick from open windows"
                        model: root.openWindowClasses
                        selectedValue: root.draftClass
                        enabled: root.canEdit && Settings.workspacesEnabled
                        onSelected: value => { classField.text = String(value); }
                    }

                    SettingsField {
                        id: classField
                        Layout.fillWidth: true
                        fieldName: "Window class"
                        placeholderText: "Window class (e.g. firefox)"
                        enabled: root.canEdit && Settings.workspacesEnabled
                        font.family: Theme.font.mono
                        onTextChanged: root.draftClass = text
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: root.sm.controlGap ?? 8

                    SettingsChoice {
                        label: "Target workspace"
                        model: root.workspaceChoices
                        selectedValue: root.draftWorkspace
                        enabled: root.canEdit && Settings.workspacesEnabled
                        onSelected: value => { root.draftWorkspace = Number(value); }
                    }

                    Text {
                        Layout.fillWidth: true
                        text: "Go there when it opens"
                        textFormat: Text.PlainText
                        color: Theme.color.textSecondary
                        font.family: Theme.font.ui
                        font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                        elide: Text.ElideRight
                    }

                    SettingsSwitch {
                        label: "Go there when it opens"
                        checked: root.draftFollow
                        enabled: root.canEdit && Settings.workspacesEnabled
                        onToggled: next => { root.draftFollow = next; }
                    }

                    SettingsAction {
                        text: "Add"
                        variant: "primary"
                        enabled: root.canEdit && Settings.workspacesEnabled && root.draftClass.trim().length > 0
                        onClicked: root.addOrReplaceRule(root.draftClass, root.draftWorkspace, root.draftFollow)
                    }
                }
            }
        }
    }
}
