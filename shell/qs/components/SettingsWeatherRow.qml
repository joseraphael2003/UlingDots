import QtQuick
import qs.services

SettingsRow {
    id: root

    required property string settingKey
    required property string value
    property bool numeric: false
    property bool bounded: false
    property real lowerBound: 0
    property real upperBound: 0
    property bool fieldEnabled: Settings.ready
    property string placeholderText: ""
    property string errorMessage: ""

    SettingsField {
        id: field
        fieldName: root.label
        enabled: root.fieldEnabled
        text: root.value
        placeholderText: root.placeholderText
        inputMethodHints: root.numeric ? Qt.ImhFormattedNumbersOnly : Qt.ImhNone

        onEditingFinished: {
            const draft = text.trim();
            const numericInput = /^[+-]?(?:\d+(?:\.\d*)?|\.\d+)$/.test(draft);
            const parsed = Number(draft);
            const outOfRange = root.numeric && root.bounded
                && (parsed < root.lowerBound || parsed > root.upperBound);
            if (root.numeric && (!numericInput || outOfRange)) {
                root.errorMessage = root.label + (root.bounded
                    ? (numericInput ? " must be between " : " must be a number between ")
                      + root.lowerBound + " and " + root.upperBound
                    : " must be a number");
            } else {
                root.errorMessage = "";
                if (draft !== root.value) {
                    if (!root.numeric)
                        Settings.set("weather." + root.settingKey, draft);
                    else
                        Settings.set("weather." + root.settingKey, parsed);
                }
            }
            // Restore the last valid value and keep following file edits and resets.
            text = Qt.binding(() => root.value);
        }
    }
}
