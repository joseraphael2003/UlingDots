import QtQuick
import QtQuick.Layouts
import qs.services

RowLayout {
    id: root

    required property string label
    required property int value
    required property int minimum
    required property int maximum
    property string suffix: ""
    property int step: 1
    property string displayValue: value + suffix
    readonly property alias edited: field.edited // typed but not stored yet
    signal changed(int nextValue)

    spacing: Theme.component.settings?.navGap ?? 4

    SettingsAction {
        iconName: "remove"
        enabled: Settings.ready && root.value > root.minimum
        Accessible.name: "Decrease " + root.label
        onClicked: {
            root.changed(Math.max(root.minimum, root.value - root.step));
            field.sync();
        }
    }

    // Typed entry. Unfocused it shows displayValue; focused it holds the plain number.
    SettingsField {
        id: field

        property bool edited: false

        function sync() {
            text = activeFocus ? String(root.value) : root.displayValue;
            edited = false;
        }

        // Clamps a number into range; anything else is dropped and the value restored.
        function commitTyped() {
            if (!edited)
                return;
            edited = false;
            let typed = text.trim();
            const unit = root.suffix.trim();
            if (unit && typed.endsWith(unit))
                typed = typed.slice(0, -unit.length).trim();
            const number = Number(typed);
            if (typed && Number.isFinite(number)) {
                const next = Math.max(root.minimum, Math.min(root.maximum, Math.round(number)));
                if (next !== root.value)
                    root.changed(next);
            }
        }

        fieldName: root.label
        enabled: Settings.ready
        implicitWidth: Math.max(Theme.component.settings?.stepValueWidth ?? 56,
            Math.ceil(contentWidth) + leftPadding + rightPadding)
        leftPadding: Theme.component.settings?.navGap ?? 4
        rightPadding: leftPadding
        horizontalAlignment: TextInput.AlignHCenter
        color: activeFocus ? Theme.color.text : Theme.color.textSecondary
        font.family: Theme.font.mono
        font.pixelSize: Theme.fontSizes.mono.body ?? 12
        font.features: ({ "tnum": 1 })

        onTextEdited: edited = true
        onAccepted: {
            commitTyped();
            sync();
        }
        onActiveFocusChanged: {
            if (activeFocus) {
                sync();
                selectAll();
            } else {
                commitTyped();
                sync();
            }
        }
        Keys.onEscapePressed: event => {
            event.accepted = edited;
            if (edited)
                sync();
        }
        Component.onCompleted: sync()
        Component.onDestruction: commitTyped()

        Connections {
            target: root
            function onDisplayValueChanged() {
                if (!field.edited)
                    field.sync();
            }
        }
    }

    SettingsAction {
        iconName: "add"
        enabled: Settings.ready && root.value < root.maximum
        Accessible.name: "Increase " + root.label
        onClicked: {
            root.changed(Math.min(root.maximum, root.value + root.step));
            field.sync();
        }
    }
}
