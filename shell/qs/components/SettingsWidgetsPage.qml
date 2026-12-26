import QtQuick
import QtQuick.Layouts
import qs.services

ColumnLayout {
    id: root
    spacing: Theme.component.settings?.sectionGap ?? 16

    // Per-screen confirmation and "No room" state, keyed by screen layoutKey.
    property var _confirmSuggested: ({})
    property var _confirmClear: ({})
    property var _rowErrors: ({})

    function _setFlag(map, key, value) {
        const next = Object.assign({}, map);
        if (value)
            next[key] = value;
        else
            delete next[key];
        return next;
    }

    function _clearError(screenKey, type) {
        const errorKey = screenKey + ":" + type;
        if (_rowErrors[errorKey])
            _rowErrors = _setFlag(_rowErrors, errorKey, "");
    }

    function _setError(screenKey, type, msg) {
        _rowErrors = _setFlag(_rowErrors, screenKey + ":" + type, msg);
    }

    function _screenTitle(screen) {
        const key = DesktopWidgets.layoutKey(screen);
        return key.endsWith("+solo") ? screen.name + " (laptop alone)" : screen.name;
    }

    function _entryFor(screen, type) {
        const entries = DesktopWidgets.layout(screen);
        return entries.find(item => item.type === type) ?? null;
    }

    SettingsSection {
        title: "Desktop widgets"

        SettingsRow {
            label: "Show desktop widgets"
            note: "Show placed widgets on the desktop"
            divider: false
            SettingsSwitch {
                label: "Show desktop widgets"
                checked: Settings.desktopWidgetsEnabled
                enabled: Settings.ready
                onToggled: next => Settings.set("desktopWidgets.enabled", next)
            }
        }

        SettingsRow {
            label: "Arrange widgets"
            note: "Drag, resize and add widgets directly on the desktop"
            SettingsAction {
                text: "Edit on desktop"
                enabled: Settings.ready
                onClicked: DesktopWidgets.startEdit("")
            }
        }
    }

    Repeater {
        model: DesktopWidgets.screens

        delegate: SettingsSection {
            id: screenSection
            required property var modelData
            readonly property var targetScreen: modelData
            readonly property string screenKey: DesktopWidgets.layoutKey(targetScreen)
            readonly property bool confirmingSuggested: !!root._confirmSuggested[screenKey]
            readonly property bool confirmingClear: !!root._confirmClear[screenKey]
            readonly property int widgetCount: DesktopWidgets.layout(targetScreen).length

            title: root._screenTitle(targetScreen)
            uppercaseTitle: false

            Repeater {
                model: DesktopWidgets.widgetTypes

                delegate: SettingsRow {
                    id: widgetRow
                    required property string modelData
                    required property int index
                    readonly property string widgetType: modelData
                    readonly property var entry: root._entryFor(screenSection.targetScreen, widgetType)
                    readonly property string currentSize: entry?.size ?? ""
                    readonly property string errorNote: root._rowErrors[screenSection.screenKey + ":" + widgetType] ?? ""
                    readonly property var sizeChoices: [
                        { label: "Off", value: "" },
                        ...(DesktopWidgets.sizes[widgetType] ?? []).map(s => ({ label: s.replace("x", "×"), value: s }))
                    ]

                    divider: index > 0
                    label: DesktopWidgets.widgetLabel(widgetType)
                    note: errorNote.length > 0 ? errorNote : ""

                    SettingsChoice {
                        label: DesktopWidgets.widgetLabel(widgetRow.widgetType)
                        enabled: Settings.ready
                        model: widgetRow.sizeChoices
                        selectedValue: widgetRow.currentSize
                        onSelected: next => {
                            const key = screenSection.screenKey;
                            if (next === widgetRow.currentSize) {
                                root._clearError(key, widgetRow.widgetType);
                                return;
                            }
                            if (next === "") {
                                root._clearError(key, widgetRow.widgetType);
                                DesktopWidgets.remove(screenSection.targetScreen, widgetRow.widgetType);
                                return;
                            }
                            const ok = widgetRow.currentSize === ""
                                ? DesktopWidgets.addWidget(screenSection.targetScreen, widgetRow.widgetType, next)
                                : DesktopWidgets.resize(screenSection.targetScreen, widgetRow.widgetType, next);
                            if (ok)
                                root._clearError(key, widgetRow.widgetType);
                            else
                                root._setError(key, widgetRow.widgetType, Settings.loadError ? "Not saved" : "No room on this screen");
                        }
                    }
                }
            }

            SettingsRow {
                label: "Layout"
                note: screenSection.confirmingSuggested
                    ? "Replace this screen’s widgets with the suggested layout?"
                    : (screenSection.confirmingClear
                        ? "Remove every widget from this screen?"
                        : "")

                SettingsAction {
                    text: "Cancel"
                    visible: screenSection.confirmingSuggested || screenSection.confirmingClear
                    onClicked: {
                        root._confirmSuggested = root._setFlag(root._confirmSuggested, screenSection.screenKey, false);
                        root._confirmClear = root._setFlag(root._confirmClear, screenSection.screenKey, false);
                    }
                }

                SettingsAction {
                    text: screenSection.confirmingSuggested ? "Confirm layout" : "Use suggested layout"
                    variant: screenSection.confirmingSuggested ? "primary" : "default"
                    enabled: Settings.ready && !screenSection.confirmingClear
                    onClicked: {
                        const key = screenSection.screenKey;
                        if (screenSection.confirmingSuggested) {
                            DesktopWidgets.applySuggestedLayout(screenSection.targetScreen);
                            root._confirmSuggested = root._setFlag(root._confirmSuggested, key, false);
                        } else {
                            root._confirmClear = root._setFlag(root._confirmClear, key, false);
                            root._confirmSuggested = root._setFlag(root._confirmSuggested, key, true);
                        }
                    }
                }

                SettingsAction {
                    text: screenSection.confirmingClear ? "Confirm remove" : "Remove all"
                    danger: true
                    enabled: Settings.ready && screenSection.widgetCount > 0 && !screenSection.confirmingSuggested
                    onClicked: {
                        const key = screenSection.screenKey;
                        if (screenSection.confirmingClear) {
                            DesktopWidgets.clearScreen(screenSection.targetScreen);
                            root._confirmClear = root._setFlag(root._confirmClear, key, false);
                        } else {
                            root._confirmSuggested = root._setFlag(root._confirmSuggested, key, false);
                            root._confirmClear = root._setFlag(root._confirmClear, key, true);
                        }
                    }
                }
            }
        }
    }
}
