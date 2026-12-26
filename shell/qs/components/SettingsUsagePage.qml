import QtQuick
import QtQuick.Layouts
import qs.services

ColumnLayout {
    id: root
    spacing: Theme.component.settings?.sectionGap ?? 16

    property string _warnReject: ""
    property string _critReject: ""

    function _commitWarn(next) {
        const wanted = Math.round(next);
        const clamped = Math.max(Settings.critLeftPct, Math.min(100, wanted));
        _warnReject = "";
        if (clamped !== wanted && clamped === Settings.warnLeftPct) {
            _warnReject = "clamped";
            Qt.callLater(() => { root._warnReject = ""; });
            return;
        }
        Settings.set("aiUsage.warnLeftPct", clamped);
    }

    function _commitCrit(next) {
        const wanted = Math.round(next);
        const clamped = Math.max(0, Math.min(Settings.warnLeftPct, wanted));
        _critReject = "";
        if (clamped !== wanted && clamped === Settings.critLeftPct) {
            _critReject = "clamped";
            Qt.callLater(() => { root._critReject = ""; });
            return;
        }
        Settings.set("aiUsage.critLeftPct", clamped);
    }

    SettingsSection {
        title: "Services"

        SettingsRow {
            visible: AiUsage.providers.length === 0
            divider: false
            label: "No AI tools found"
            note: "Install and sign in to Claude Code (claude), Codex (codex) or Antigravity (agy), then refresh."
        }

        Repeater {
            model: AiUsage.providers

            SettingsRow {
                id: provider
                required property var modelData
                required property int index
                readonly property bool shown: !Settings.usageHidden.includes(modelData.id)
                divider: index > 0
                label: modelData.name
                note: !shown ? "Hidden" : AiUsage.errors[modelData.id]
                    ?? (AiUsage.services.find(s => s.id === modelData.id)?.fresh ? "Connected" : "Not read yet")

                SettingsSwitch {
                    label: "Show " + provider.modelData.name
                    enabled: Settings.ready && !SettingsSystem.confirming
                    checked: provider.shown
                    onToggled: next => Settings.set("aiUsage.hidden", next
                        ? Settings.usageHidden.filter(id => id !== provider.modelData.id)
                        : [...Settings.usageHidden, provider.modelData.id])
                }
            }
        }

        SettingsRow {
            label: "Other services"
            note: "Add a small script to ~/.config/uling-dots/usage.d. The README has the format and an example."
        }
    }

    SettingsSection {
        title: "Refresh"

        SettingsRow {
            label: "Refresh every"
            note: "Only while usage is on screen"
            divider: false
            SettingsStepper {
                label: "Refresh interval"
                enabled: Settings.ready && !SettingsSystem.confirming
                value: Settings.usageRefreshMinutes
                minimum: 1; maximum: Settings.maxRefreshMinutes; suffix: " min"
                onChanged: next => Settings.set("aiUsage.refreshMinutes", next)
            }
        }

        SettingsRow {
            label: "Usage data"
            note: AiUsage.busy ? "Fetching usage data…" : "Look for new services and fetch the latest limits"
            SettingsAction {
                text: "Refresh now"
                enabled: Settings.ready && !AiUsage.busy && !SettingsSystem.confirming
                onClicked: AiUsage.refreshNow()
            }
        }
    }

    SettingsSection {
        title: "Remaining usage"

        SettingsRow {
            label: "Warn % left"
            note: "Warn at or below this percentage remaining"
            divider: false
            SettingsSlider {
                label: "Warning threshold"
                enabled: Settings.ready && !SettingsSystem.confirming
                value: Settings.warnLeftPct
                minimum: 0
                maximum: 100
                step: 1
                format: v => Math.round(v) + "%"
                error: Settings.saveError || root._warnReject
                onCommitted: next => root._commitWarn(next)
            }
        }

        SettingsRow {
            label: "Critical % left"
            note: "Mark as critical at or below this percentage remaining"
            SettingsSlider {
                label: "Critical threshold"
                enabled: Settings.ready && !SettingsSystem.confirming
                value: Settings.critLeftPct
                minimum: 0
                maximum: 100
                step: 1
                format: v => Math.round(v) + "%"
                error: Settings.saveError || root._critReject
                onCommitted: next => root._commitCrit(next)
            }
        }
    }
}
