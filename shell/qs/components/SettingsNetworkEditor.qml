import QtQuick
import QtQuick.Layouts
import qs.services

// One saved profile. The fields are the draft: they start from `profile`, a snapshot taken on
// opening, so a refreshed list never overwrites typing.
ColumnLayout {
    id: root

    required property var profile
    required property bool active
    required property var pane // the window's scrolling area, for the pinned buttons
    signal backRequested()
    signal cancelRequested()
    signal done(string message) // this editor's own save or forget succeeded

    readonly property var metrics: Theme.component.settings ?? ({})
    readonly property bool wifi: profile.type === "wifi"
    readonly property bool hasPassword: profile.security === "wpa-psk" || profile.security === "sae"
    readonly property bool trialRunning: NetworkProfiles.ticket.length > 0
    // The action this editor asked for and has no reply to yet; it may still wait in the service.
    property string sent: ""
    readonly property bool canWrite: !sent && !trialRunning
        && !["activate", "save", "forget", "add-wifi"].includes(NetworkProfiles.request)

    property bool autoconnect: profile.autoconnect
    property int priority: profile.priority
    property bool replacing: !profile.hasSecret
    property bool confirmingForget: false

    property bool dns4Left: false
    property bool dns6Left: false
    property bool passwordLeft: false
    readonly property string dns4Error: servers(dns4.text).every(s => ip4.isAddress(s))
        ? "" : "IPv4 DNS servers are IPv4 addresses, separated by commas."
    readonly property string dns6Error: ip6.method === "disabled" || servers(dns6.text).every(s => ip6.isAddress(s))
        ? "" : "IPv6 DNS servers are IPv6 addresses, separated by commas."
    readonly property string passwordError: !password.text || (password.text.length >= 8 && password.text.length <= 63)
        ? "" : "A Wi-Fi password has 8 to 63 characters."
    readonly property bool dns4Dirty: servers(dns4.text).join() !== profile.ipv4.dns.join()
    readonly property bool dns6Dirty: ip6.method !== "disabled" && servers(dns6.text).join() !== profile.ipv6.dns.join()
    readonly property bool valid: ip4.valid && ip6.valid && !dns4Error && !dns6Error && !passwordError
    readonly property bool dirty: autoconnect !== profile.autoconnect || priority !== profile.priority
        || ip4.dirty || ip6.dirty || dns4Dirty || dns6Dirty || password.text.length > 0

    function servers(text) {
        return text.split(/[\s,]+/).filter(s => s);
    }

    function save() {
        if (!canWrite || !dirty)
            return;
        ip4.revealErrors();
        ip6.revealErrors();
        dns4Left = dns6Left = passwordLeft = true;
        if (!valid)
            return;
        const settings = { general: {} };
        if (autoconnect !== profile.autoconnect)
            settings.general.autoconnect = autoconnect;
        if (priority !== profile.priority)
            settings.general.priority = priority;
        const four = ip4.changes();
        if (four || dns4Dirty)
            settings.ipv4 = Object.assign({}, four, dns4Dirty ? { dns: servers(dns4.text) } : {});
        const six = ip6.changes();
        // Turning IPv6 off also drops its servers; NetworkManager rejects them otherwise.
        const dropDns = ip6.dirty && ip6.method === "disabled";
        if (six || dns6Dirty)
            settings.ipv6 = Object.assign({}, six, dns6Dirty || dropDns ? { dns: dropDns ? [] : servers(dns6.text) } : {});
        if (password.text)
            settings.security = { type: profile.security, password: password.text };
        password.text = "";
        sent = "save";
        NetworkProfiles.save(profile.uuid, settings);
    }

    spacing: metrics.sectionGap ?? 16

    Connections {
        target: NetworkProfiles
        function onFinished(action, result) {
            if (action !== root.sent)
                return;
            root.sent = "";
            if (result.error)
                return;
            if (action === "activate")
                header.forceActiveFocus(Qt.TabFocusReason); // the Connect button is gone
            else
                root.done(action === "save" && !result.ticket ? "Changes saved." : "");
        }
    }

    Component.onCompleted: Qt.callLater(() => header.forceActiveFocus(Qt.TabFocusReason))
    Component.onDestruction: password.text = ""

    SettingsNetworkHeader {
        id: header
        Layout.fillWidth: true
        title: root.profile.name
        onBackRequested: root.backRequested()
    }

    SettingsSection {
        title: "Connection"

        SettingsRow {
            divider: false
            label: root.active ? "Connected" : root.sent === "activate" ? "Connecting…" : "Not connected"
            SettingsAction {
                visible: !root.active
                text: "Connect"
                Accessible.name: "Connect to " + root.profile.name
                enabled: root.canWrite
                onClicked: {
                    root.sent = "activate";
                    NetworkProfiles.activate(root.profile.uuid);
                }
            }
        }
    }

    SettingsSection {
        title: "General"
        SettingsRow {
            label: "Connect automatically"
            divider: false
            SettingsSwitch {
                label: "Connect automatically"
                checked: root.autoconnect
                onToggled: next => root.autoconnect = next
            }
        }
        SettingsRow {
            label: "Priority"
            note: "Higher numbers connect first"
            SettingsStepper {
                label: "Priority"
                value: root.priority
                minimum: -999
                maximum: 999
                onChanged: next => root.priority = next
            }
        }
    }

    SettingsNetworkIp {
        id: ip4
        version: 4
        initial: root.profile.ipv4
    }
    SettingsError { message: ip4.error }

    SettingsNetworkIp {
        id: ip6
        version: 6
        initial: root.profile.ipv6
    }
    SettingsError { message: ip6.error }

    SettingsSection {
        title: "DNS"
        SettingsRow {
            label: "IPv4 servers"
            divider: false
            SettingsField {
                id: dns4
                fieldName: "IPv4 DNS servers"
                placeholderText: "Automatic"
                text: root.profile.ipv4.dns.join(", ")
                onActiveFocusChanged: if (!activeFocus) root.dns4Left = true
            }
        }
        SettingsRow {
            label: "IPv6 servers"
            SettingsField {
                id: dns6
                fieldName: "IPv6 DNS servers"
                enabled: ip6.method !== "disabled"
                placeholderText: ip6.method === "disabled" ? "IPv6 is off" : "Automatic"
                text: root.profile.ipv6.dns.join(", ")
                onActiveFocusChanged: if (!activeFocus) root.dns6Left = true
            }
        }
    }
    SettingsError { message: (root.dns4Left && root.dns4Error) || (root.dns6Left && root.dns6Error) || "" }

    SettingsSection {
        title: "Security"
        visible: root.wifi || root.profile.security === "enterprise"

        SettingsRow {
            visible: !root.hasPassword
            divider: false
            label: root.profile.security === "none" ? "Open network" : "Managed outside Settings"
            note: root.profile.security === "enterprise" ? "802.1X security is read-only here" : ""
        }

        SettingsRow {
            visible: root.hasPassword
            divider: false
            label: "Password"
            note: root.profile.security === "sae" ? "WPA3 Personal" : "WPA Personal"
            SettingsValue {
                visible: !root.replacing
                text: "Saved"
            }
            SettingsAction {
                visible: !root.replacing
                text: "Replace"
                Accessible.name: "Replace password"
                onClicked: {
                    root.replacing = true;
                    password.forceActiveFocus(Qt.TabFocusReason);
                }
            }
            SettingsField {
                id: password
                visible: root.replacing
                fieldName: "New password"
                placeholderText: root.profile.hasSecret ? "Leave empty to keep" : "Not saved here"
                echoMode: TextInput.Password
                inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText
                onActiveFocusChanged: if (!activeFocus) root.passwordLeft = true
                onAccepted: root.save()
            }
        }
    }
    SettingsError { message: root.passwordLeft ? root.passwordError : "" }

    SettingsSection {
        title: "Remove"

        SettingsRow {
            divider: false
            label: root.confirmingForget ? `Forget ${root.profile.name}?`
                : root.wifi ? "Forget network" : "Forget connection"
            note: root.active ? "Disconnect before forgetting this profile"
                : root.confirmingForget ? "The profile and its saved password are deleted" : ""
            SettingsAction {
                id: forget
                visible: !root.confirmingForget
                text: "Forget"
                danger: true
                enabled: root.canWrite && !root.active
                onClicked: {
                    root.confirmingForget = true;
                    keepProfile.forceActiveFocus(Qt.TabFocusReason);
                }
            }
            SettingsAction {
                id: keepProfile
                visible: root.confirmingForget
                text: "Cancel"
                Accessible.name: "Cancel forgetting"
                onClicked: {
                    root.confirmingForget = false;
                    forget.forceActiveFocus(Qt.TabFocusReason);
                }
            }
            SettingsAction {
                visible: root.confirmingForget
                text: "Forget"
                danger: true
                enabled: root.canWrite && !root.active
                Accessible.name: "Confirm forget"
                onClicked: {
                    root.sent = "forget";
                    NetworkProfiles.forget(root.profile.uuid);
                }
            }
        }
    }

    // Stays at the bottom of the visible area while the form scrolls behind it. The opaque strip
    // around the bar keeps scrolled rows from showing past its edges and rounded corners.
    Rectangle {
        id: footer
        readonly property bool pinned: true
        Layout.fillWidth: true
        z: 1
        implicitHeight: bar.height + 2 * (root.metrics.rowPadY ?? 8)
        color: Qt.alpha(Theme.color.surface, 1)
        transform: Translate {
            y: {
                const pane = root.pane;
                // The heights are read so the position follows the form growing or shrinking.
                if (!pane || pane.contentHeight <= 0 || root.height <= 0)
                    return 0;
                const top = root.mapToItem(pane.contentItem, 0, footer.y).y;
                return Math.min(0, pane.contentY + pane.height - footer.height - top);
            }
        }

        // Clicks on the strip must not reach the form behind it.
        MouseArea { anchors.fill: parent }

        Rectangle {
            id: bar
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            height: actions.implicitHeight + 2 * (root.metrics.rowPadY ?? 8)
            radius: Theme.radius.tile ?? 12
            color: Theme.color.tile
            border.width: Theme.hairlineWidth
            border.color: Theme.color.hairlineFocus

            RowLayout {
                id: actions
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: root.metrics.rowPadX ?? 12
                anchors.rightMargin: anchors.leftMargin
                spacing: root.metrics.controlGap ?? 8

                Text {
                    Layout.fillWidth: true
                    text: root.sent ? "Working…"
                        : root.trialRunning ? "Finish the running network trial first"
                        : root.active ? "This will briefly disconnect you" : ""
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    color: Theme.color.textSecondary
                    font.family: Theme.font.ui
                    font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                }

                SettingsAction {
                    text: "Cancel"
                    variant: "ghost"
                    onClicked: root.cancelRequested()
                }

                SettingsAction {
                    text: "Save"
                    variant: "primary"
                    enabled: root.canWrite && root.dirty
                    onClicked: root.save()
                }
            }
        }
    }
}
