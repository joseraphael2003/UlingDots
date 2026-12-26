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

    readonly property bool hasOmp: AiUsage.ompBin.length > 0
    readonly property bool hasAgy: AiUsage.agyBin.length > 0
    readonly property string toolsLabel: {
        if (hasOmp && hasAgy)
            return "Reading usage from omp and agy";
        if (hasOmp)
            return "Reading usage from omp";
        if (hasAgy)
            return "Reading usage from agy";
        return "Optional CLI tools not found";
    }
    readonly property string toolsNote: AiUsage.available
        ? "Looks for omp (Claude & Codex) and agy (Gemini & Antigravity) in PATH or ~/.local/bin."
        : "Install omp (for Claude & Codex) or agy (for Gemini & Antigravity) in PATH or ~/.local/bin."

    SettingsSection {
        title: "Tools"

        SettingsRow {
            divider: false
            label: root.toolsLabel
            note: root.toolsNote
        }
    }

    SettingsSection {
        title: "Refresh intervals"

        SettingsRow {
            label: "Claude & Codex"
            note: "Refresh interval"
            divider: false
            SettingsStepper {
                label: "Claude & Codex refresh interval"
                enabled: Settings.ready && !SettingsSystem.confirming
                value: Settings.ompRefreshMinutes
                minimum: 1; maximum: Settings.maxRefreshMinutes; suffix: " min"
                onChanged: next => Settings.set("aiUsage.ompRefreshMinutes", next)
            }
        }

        SettingsRow {
            label: "Gemini & Antigravity"
            note: "Refresh interval"
            SettingsStepper {
                label: "Gemini & Antigravity refresh interval"
                enabled: Settings.ready && !SettingsSystem.confirming
                value: Settings.agyRefreshMinutes
                minimum: 1; maximum: Settings.maxRefreshMinutes; suffix: " min"
                onChanged: next => Settings.set("aiUsage.agyRefreshMinutes", next)
            }
        }

        SettingsRow {
            label: "Provider data"
            note: AiUsage.busy ? "Fetching usage data…" : "Fetch the latest limits from both sources"
            SettingsAction {
                text: "Refresh now"
                enabled: Settings.ready && AiUsage.available && !AiUsage.busy && !SettingsSystem.confirming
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
