import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import qs.services

// Saved Wi-Fi and Ethernet profiles: the list, one profile's editor, or the hidden-network form.
ColumnLayout {
    id: root

    property var guard: null // the window's leave-page guard
    readonly property var metrics: Theme.component.settings ?? ({})
    // The scrolling area the window put this page in.
    readonly property var pane: {
        let item = parent;
        while (item && item.contentY === undefined)
            item = item.parent;
        return item;
    }

    property var openProfile: null // snapshot of the profile being edited
    property bool adding: false
    property string returnTo: "" // uuid of the row to focus again
    property string actionError: ""
    property string listError: ""
    property string notice: ""
    property bool listed: NetworkProfiles.profiles.length > 0
    property bool wantRefresh: false // the service drops a list request while it is busy
    property string lastPhase: NetworkProfiles.trialState

    readonly property var sorted: NetworkProfiles.profiles.slice().sort((a, b) => a.name.localeCompare(b.name))
    readonly property var activeProfiles: sorted.filter(p => p.active)
    readonly property var savedProfiles: sorted.filter(p => !p.active)
    readonly property bool dirty: view.item?.dirty ?? false

    function refresh() {
        wantRefresh = true;
        flush();
    }

    function flush() {
        if (!wantRefresh || NetworkProfiles.busy)
            return;
        wantRefresh = false;
        NetworkProfiles.refresh();
    }

    function scrollToTop() {
        if (pane)
            pane.contentY = pane.originY;
    }

    function show(profile, add) {
        actionError = "";
        notice = "";
        openProfile = profile;
        adding = add;
        scrollToTop();
    }

    function closeView() {
        returnTo = openProfile?.uuid ?? "";
        show(null, false);
    }

    // The editor or form that sent a request succeeded; others that are open by now stay.
    function finishView(message) {
        closeView();
        notice = message;
    }

    // Back asks before dropping edits; Cancel is that decision already.
    function goBack() {
        if (dirty && guard)
            guard.requestLeave("editor");
        else
            closeView();
    }

    function statusOf(profile) {
        const security = { "wpa-psk": "WPA2", sae: "WPA3", wep: "WEP", enterprise: "802.1X" }[profile.security];
        const open = profile.type === "wifi" && profile.security === "none" ? "Open" : "";
        return [profile.active ? "Connected" : "", security ?? open].filter(s => s).join(" · ");
    }

    spacing: metrics.sectionGap ?? 16

    Component.onCompleted: refresh()
    Component.onDestruction: guard?.clearDirtyDraft(root)
    onDirtyChanged: dirty ? guard?.registerDirtyDraft(root, closeView) : guard?.clearDirtyDraft(root)

    // Keeps the keyboard focus on screen, above the editor's pinned buttons.
    readonly property var focused: Window.activeFocusItem
    onFocusedChanged: {
        let item = focused;
        while (item && item !== root && !item.pinned) // the pinned buttons are always in view
            item = item.parent;
        if (item?.pinned)
            return;
        if (!item || !pane)
            return;
        const top = focused.mapToItem(pane.contentItem, 0, 0).y;
        const margin = metrics.rowHeight ?? 44;
        const low = top + focused.height + 2 * margin - pane.height;
        const high = top - margin;
        const end = Math.max(pane.originY, pane.originY + pane.contentHeight - pane.height);
        pane.contentY = Math.max(pane.originY, Math.min(end, Math.max(low, Math.min(high, pane.contentY))));
    }

    Connections {
        target: NetworkProfiles
        function onBusyChanged() {
            // Deferred: the service is still handling the reply when busy drops.
            Qt.callLater(root.flush);
        }
        function onFinished(action, result) {
            const error = result.error ?? "";
            if (action === "trial" && !error)
                return; // the 1 s poll must not wipe the message of a failed request
            if (action === "list") {
                root.listed = true;
                root.listError = error;
                if (!error && root.openProfile && !result.profiles.some(p => p.uuid === root.openProfile.uuid))
                    root.closeView();
                return;
            }
            root.actionError = error;
            if (error)
                root.scrollToTop();
        }
        function onTrialStateChanged() {
            const phase = NetworkProfiles.trialState;
            if (phase === "none" && ["activating", "trial", "restoring", "restore-failed"].includes(root.lastPhase))
                root.notice = "The previous network settings were restored.";
            else if (phase === "restore-failed")
                root.notice = "";
            root.lastPhase = phase;
        }
        function onTicketChanged() {
            if (NetworkProfiles.ticket) {
                root.notice = "";
                root.scrollToTop();
            }
        }
    }

    SettingsNetworkTrial {}

    SettingsError { message: root.actionError }

    Loader {
        id: view
        Layout.fillWidth: true
        sourceComponent: root.openProfile ? editorView : root.adding ? addView : listView
    }

    Component {
        id: editorView
        SettingsNetworkEditor {
            profile: root.openProfile
            active: NetworkProfiles.profiles.find(p => p.uuid === root.openProfile?.uuid)?.active ?? false
            pane: root.pane
            onBackRequested: root.goBack()
            onCancelRequested: root.closeView()
            onDone: message => root.finishView(message)
        }
    }

    Component {
        id: addView
        SettingsNetworkAdd {
            onBackRequested: root.goBack()
            onCancelRequested: root.closeView()
            onDone: message => root.finishView(message)
        }
    }

    Component {
        id: listView
        ColumnLayout {
            spacing: root.metrics.sectionGap ?? 16

            Text {
                Layout.fillWidth: true
                visible: root.notice.length > 0
                text: root.notice
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                color: Theme.color.textSecondary
                font.family: Theme.font.ui
                font.pixelSize: Theme.fontSizes.ui.body ?? 13
                Accessible.role: Accessible.StaticText
            }

            SettingsError { message: root.listError }
            SettingsAction {
                text: "Retry"
                iconName: "refresh"
                visible: root.listError.length > 0
                onClicked: root.refresh()
            }

            SettingsSection {
                title: "Active"
                SettingsRow {
                    visible: root.activeProfiles.length === 0
                    divider: false
                    label: !root.listed ? "Loading networks…" : "Not connected"
                }
                Repeater {
                    // A count, not the list: rows and keyboard focus survive a refresh.
                    model: root.activeProfiles.length
                    delegate: SettingsNetworkRow {
                        required property int index
                        readonly property var profile: root.activeProfiles[index] ?? null
                        iconName: profile?.type === "ethernet" ? "lan" : "wifi"
                        label: profile?.name ?? ""
                        status: profile ? root.statusOf(profile) : ""
                        divider: index > 0
                        onClicked: root.show(profile, false)
                        Component.onCompleted: if (profile?.uuid === root.returnTo) forceActiveFocus(Qt.TabFocusReason)
                    }
                }
            }

            SettingsSection {
                title: "Saved"
                Repeater {
                    model: root.savedProfiles.length
                    delegate: SettingsNetworkRow {
                        required property int index
                        readonly property var profile: root.savedProfiles[index] ?? null
                        iconName: profile?.type === "ethernet" ? "lan" : "wifi"
                        label: profile?.name ?? ""
                        status: profile ? root.statusOf(profile) : ""
                        divider: index > 0
                        onClicked: root.show(profile, false)
                        Component.onCompleted: if (profile?.uuid === root.returnTo) forceActiveFocus(Qt.TabFocusReason)
                    }
                }
                SettingsNetworkRow {
                    visible: NetworkService.wifiDevice !== null
                    iconName: "add"
                    label: "Add hidden network"
                    divider: root.savedProfiles.length > 0
                    onClicked: root.show(null, true)
                }
            }
        }
    }
}
