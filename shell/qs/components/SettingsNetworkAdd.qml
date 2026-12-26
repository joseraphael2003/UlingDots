import QtQuick
import QtQuick.Layouts
import qs.services

// Adds a hidden Wi-Fi network: open, WPA2 or WPA3 Personal.
ColumnLayout {
    id: root

    signal backRequested()
    signal cancelRequested()
    signal done(string message) // this form's own network was added

    readonly property var metrics: Theme.component.settings ?? ({})
    property string security: "wpa-psk"
    property bool nameLeft: false
    property bool passwordLeft: false

    // The limit is 32 bytes of UTF-8, not 32 characters.
    readonly property string nameError: {
        const bytes = encodeURIComponent(name.text).replace(/%[0-9A-F]{2}/g, "x").length;
        return bytes >= 1 && bytes <= 32 ? "" : "A network name has 1 to 32 characters.";
    }
    readonly property string passwordError: security === "none" || (password.text.length >= 8 && password.text.length <= 63)
        ? "" : "A Wi-Fi password has 8 to 63 characters."
    readonly property bool dirty: name.text.length > 0 || password.text.length > 0
    property bool sent: false // the request may still be waiting in the service
    readonly property bool canAdd: !sent && NetworkProfiles.ticket.length === 0
        && !["activate", "save", "forget", "add-wifi"].includes(NetworkProfiles.request)

    function add() {
        if (!canAdd)
            return;
        nameLeft = passwordLeft = true;
        if (nameError || passwordError)
            return;
        const secret = security === "none" ? "" : password.text;
        password.text = "";
        sent = true;
        NetworkProfiles.addWifi(name.text, security, secret);
    }

    spacing: metrics.sectionGap ?? 16

    Connections {
        target: NetworkProfiles
        function onFinished(action, result) {
            if (action !== "add-wifi" || !root.sent)
                return;
            root.sent = false;
            if (!result.error)
                root.done("Network added.");
        }
    }

    Component.onCompleted: Qt.callLater(() => name.forceActiveFocus(Qt.TabFocusReason))
    Component.onDestruction: password.text = ""

    SettingsNetworkHeader {
        id: header
        Layout.fillWidth: true
        title: "Add hidden network"
        onBackRequested: root.backRequested()
    }

    SettingsSection {
        title: "Network"
        SettingsRow {
            label: "Network name"
            divider: false
            SettingsField {
                id: name
                fieldName: "Network name"
                onActiveFocusChanged: if (!activeFocus) root.nameLeft = true
                onAccepted: root.add()
            }
        }
        SettingsRow {
            label: "Security"
            SettingsChoice {
                label: "Security"
                model: [
                    { label: "WPA2", value: "wpa-psk" },
                    { label: "WPA3", value: "sae" },
                    { label: "None", value: "none" }
                ]
                selectedValue: root.security
                onSelected: next => root.security = next
            }
        }
        SettingsRow {
            label: "Password"
            visible: root.security !== "none"
            SettingsField {
                id: password
                fieldName: "Password"
                echoMode: TextInput.Password
                inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText
                onActiveFocusChanged: if (!activeFocus) root.passwordLeft = true
                onAccepted: root.add()
            }
        }
    }
    SettingsError { message: (root.nameLeft && root.nameError) || (root.passwordLeft && root.passwordError) || "" }

    RowLayout {
        Layout.alignment: Qt.AlignRight
        spacing: root.metrics.controlGap ?? 8

        SettingsAction {
            text: "Cancel"
            variant: "ghost"
            onClicked: root.cancelRequested()
        }
        SettingsAction {
            text: "Add network"
            variant: "primary"
            enabled: root.canAdd && root.dirty
            onClicked: root.add()
        }
    }
}
