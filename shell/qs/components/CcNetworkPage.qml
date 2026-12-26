import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import qs.services

// Network drill-in page matching 05-network.html (hero IP/speed/sparklines, NordVPN, Wi-Fi + inline password).
ColumnLayout {
    id: root

    property string expandedSsid: ""
    property bool showPassword: false
    property string passwordError: ""
    property string networkError: ""
    readonly property string activeNetworkError: {
        if (networkError.length > 0)
            return networkError;
        const svcErr = (typeof NetworkService.lastError === "string") ? NetworkService.lastError : "";
        return svcErr;
    }

    signal back()
    signal releaseFocus()

    function closePassword() {
        expandedSsid = "";
        showPassword = false;
        passwordError = "";
        root.releaseFocus();
    }

    function isPskSupported(net) {
        if (!net)
            return false;
        if (typeof NetworkService.pskSupported === "function")
            return !!NetworkService.pskSupported(net);
        const sec = NetworkService.securityLabel(net);
        return sec === "WPA3" || sec === "WPA2" || sec === "WPA";
    }

    function _onConnectFailed(ssid, reason) {
        if (!root.visible)
            return;
        if (reason === "NoSecrets") {
            root.networkError = "";
            root.passwordError = "Wrong password";
            root.showPassword = false;
            root.expandedSsid = "";
            root.expandedSsid = ssid;
        } else {
            const svcErr = (typeof NetworkService.lastError === "string") ? NetworkService.lastError : "";
            root.networkError = svcErr.length > 0
                ? svcErr
                : (reason ? `Connection failed (${reason})` : "Connection failed");
        }
    }

    onVisibleChanged: {
        if (!visible) {
            closePassword();
            networkError = "";
        }
    }

    Component.onCompleted: {
        if (typeof NetworkService.connectFailed === "function")
            NetworkService.connectFailed.connect(root._onConnectFailed);
    }

    Component.onDestruction: {
        if (typeof NetworkService.connectFailed === "function")
            NetworkService.connectFailed.disconnect(root._onConnectFailed);
    }

    spacing: Theme.component.controlCenter?.gap ?? 12

    PageHeader {
        Layout.fillWidth: true
        title: "Network"
        onBackClicked: {
            root.closePassword();
            root.back();
        }

        ToggleSwitch {
            visible: NetworkService.wifiDevice !== null
            checked: NetworkService.wifiEnabled
            enabled: NetworkService.wifiHardwareEnabled
            onToggled: next => {
                root.closePassword();
                NetworkService.setWifiEnabled(next);
            }
        }
    }

    HDivider {}

    // Active Connection Hero + Live Throughput Sparklines
    ColumnLayout {
        Layout.fillWidth: true
        spacing: 10

        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            Icon {
                name: NetworkService.primaryIcon
                size: Theme.iconSizes.control ?? 20
                fill: NetworkService.connected ? 1 : 0
                color: NetworkService.connected ? Theme.color.text : Theme.color.textMuted
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 3

                Text {
                    Layout.fillWidth: true
                    text: NetworkService.primaryTitle
                    textFormat: Text.PlainText
                    color: Theme.color.text
                    font.family: Theme.font.ui
                    font.pixelSize: Theme.fontSizes.ui.body ?? 13
                    elide: Text.ElideRight
                    lineHeight: 1.2
                    renderType: Text.NativeRendering
                }

                Text {
                    Layout.fillWidth: true
                    text: {
                        if (NetworkService.wifiConnected) {
                            const parts = [];
                            if (NetworkService.wifiIp)
                                parts.push(NetworkService.wifiIp);
                            if (NetworkService.wifiRate)
                                parts.push(NetworkService.wifiRate);
                            if (NetworkService.wifiBand)
                                parts.push(NetworkService.wifiBand);
                            return parts.length ? parts.join(" · ") : "CONNECTED";
                        }
                        if (NetworkService.wiredConnected) {
                            const parts = [];
                            if (NetworkService.wiredIp)
                                parts.push(NetworkService.wiredIp);
                            const spd = NetworkService.wiredDevice?.linkSpeed ?? 0;
                            if (spd > 0)
                                parts.push(`${spd} MBPS`);
                            return parts.length ? parts.join(" · ") : "ETHERNET CONNECTED";
                        }
                        if (!NetworkService.wifiDevice)
                            return "NOT CONNECTED";
                        return NetworkService.wifiEnabled ? "NO ACTIVE CONNECTION" : "WI-FI OFF";
                    }
                    textFormat: Text.PlainText
                    color: Theme.color.textSecondary
                    font.family: Theme.font.mono
                    font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                    font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                    font.features: ({ "tnum": 1 })
                    elide: Text.ElideRight
                    lineHeight: 1.0
                    renderType: Text.NativeRendering
                }
            }

            LedDot {
                active: NetworkService.connected
            }
        }

        // Secondary wired line when both Wi-Fi and Ethernet are up
        RowLayout {
            visible: NetworkService.wifiConnected && NetworkService.wiredConnected
            Layout.fillWidth: true
            spacing: 8

            Icon {
                name: "lan"
                size: Theme.iconSizes.menu ?? 16
                color: Theme.color.textSecondary
            }

            Text {
                Layout.fillWidth: true
                text: {
                    const parts = [NetworkService.wiredDevice?.network?.name || "Wired"];
                    if (NetworkService.wiredIp)
                        parts.push(NetworkService.wiredIp);
                    const spd = NetworkService.wiredDevice?.linkSpeed ?? 0;
                    if (spd > 0)
                        parts.push(`${spd} MBPS`);
                    return parts.join(" · ").toUpperCase();
                }
                textFormat: Text.PlainText
                color: Theme.color.textSecondary
                font.family: Theme.font.mono
                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                font.features: ({ "tnum": 1 })
                elide: Text.ElideRight
                lineHeight: 1.0
                renderType: Text.NativeRendering
            }

            LedDot {
                active: true
            }
        }

        // 2-column Down / Up sparklines (direct on surface)
        RowLayout {
            Layout.fillWidth: true
            spacing: 14

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 6

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 4

                    Text {
                        text: "↓ DOWN"
                        textFormat: Text.PlainText
                        color: Theme.color.textMuted
                        font.family: Theme.font.mono
                        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                        font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                        lineHeight: 1.0
                        renderType: Text.NativeRendering
                    }

                    Item { Layout.fillWidth: true }

                    Text {
                        text: NetworkService.downLabel
                        textFormat: Text.PlainText
                        color: Theme.color.text
                        font.family: Theme.font.mono
                        font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                        font.features: ({ "tnum": 1 })
                        lineHeight: 1.0
                        renderType: Text.NativeRendering
                    }
                }

                DotGrid {
                    readonly property real maxVal: Math.max(1024, ...NetworkService.downHistory)
                    Layout.alignment: Qt.AlignLeft
                    cols: 40
                    rows: 5
                    pitch: Theme.dots.specs?.bar?.pitch ?? 4
                    dotSize: Theme.dots.specs?.bar?.size ?? 2
                    round: false
                    revision: NetworkService.historyRevision
                    lit: (x, y) => {
                        const v = NetworkService.downHistory[x] ?? 0;
                        if (v <= 0)
                            return 0;
                        const h = Math.max(1, Math.min(5, Math.round((v / maxVal) * 5)));
                        const thr = 5 - h;
                        if (y === thr)
                            return 2;
                        return y > thr ? 1 : 0;
                    }
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 6

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 4

                    Text {
                        text: "↑ UP"
                        textFormat: Text.PlainText
                        color: Theme.color.textMuted
                        font.family: Theme.font.mono
                        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                        font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                        lineHeight: 1.0
                        renderType: Text.NativeRendering
                    }

                    Item { Layout.fillWidth: true }

                    Text {
                        text: NetworkService.upLabel
                        textFormat: Text.PlainText
                        color: Theme.color.text
                        font.family: Theme.font.mono
                        font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                        font.features: ({ "tnum": 1 })
                        lineHeight: 1.0
                        renderType: Text.NativeRendering
                    }
                }

                DotGrid {
                    readonly property real maxVal: Math.max(1024, ...NetworkService.upHistory)
                    Layout.alignment: Qt.AlignLeft
                    cols: 40
                    rows: 5
                    pitch: Theme.dots.specs?.bar?.pitch ?? 4
                    dotSize: Theme.dots.specs?.bar?.size ?? 2
                    round: false
                    revision: NetworkService.historyRevision
                    lit: (x, y) => {
                        const v = NetworkService.upHistory[x] ?? 0;
                        if (v <= 0)
                            return 0;
                        const h = Math.max(1, Math.min(5, Math.round((v / maxVal) * 5)));
                        const thr = 5 - h;
                        if (y === thr)
                            return 2;
                        return y > thr ? 1 : 0;
                    }
                }
            }
        }
    }

    HDivider { visible: NetworkService.vpnAvailable }

    // NordVPN Row
    RowLayout {
        visible: NetworkService.vpnAvailable
        Layout.fillWidth: true
        Layout.leftMargin: 2
        Layout.rightMargin: 2
        spacing: 10

        readonly property string vpnIcon: Quickshell.iconPath("nordvpn", "")

        IconImage {
            visible: parent.vpnIcon.length > 0
            implicitSize: Theme.iconSizes.bar ?? 18
            source: parent.vpnIcon
        }

        Icon {
            visible: parent.vpnIcon.length === 0
            name: "vpn_lock"
            size: Theme.iconSizes.bar ?? 18
            color: NetworkService.vpnConnected ? Theme.color.text : Theme.color.textSecondary
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2

            Text {
                text: "NordVPN"
                textFormat: Text.PlainText
                color: Theme.color.text
                font.family: Theme.font.ui
                font.pixelSize: Theme.fontSizes.ui.body ?? 13
                lineHeight: 1.2
                renderType: Text.NativeRendering
            }

            Text {
                text: NetworkService.vpnBusy ? "UPDATING..." : NetworkService.vpnSubtitle
                textFormat: Text.PlainText
                color: Theme.color.textSecondary
                font.family: Theme.font.mono
                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                elide: Text.ElideRight
                Layout.fillWidth: true
                lineHeight: 1.0
                renderType: Text.NativeRendering
            }
        }

        LedDot {
            active: NetworkService.vpnConnected
        }

        ToggleSwitch {
            checked: NetworkService.vpnConnected
            enabled: !NetworkService.vpnBusy
            onToggled: NetworkService.toggleVpn()
        }
    }

    HDivider { visible: NetworkService.wifiDevice !== null && NetworkService.wifiEnabled }

    // Available Wi-Fi Networks
    ColumnLayout {
        visible: NetworkService.wifiDevice !== null && NetworkService.wifiEnabled
        Layout.fillWidth: true
        spacing: Theme.component.controlCenter?.listGap ?? 4

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 2
            Layout.rightMargin: 2
            Layout.bottomMargin: 2

            Text {
                Layout.fillWidth: true
                text: "AVAILABLE NETWORKS"
                textFormat: Text.PlainText
                color: Theme.color.textMuted
                font.family: Theme.font.mono
                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                lineHeight: 1.0
                renderType: Text.NativeRendering
            }

            PillButton {
                pill: true
                text: NetworkService.scanning ? "Scanning" : "Scan"
                active: NetworkService.scanning
                onClicked: NetworkService.setScanning(!NetworkService.scanning)
            }
        }

        RowLayout {
            visible: root.activeNetworkError.length > 0 && root.passwordError.length === 0
            Layout.fillWidth: true
            Layout.leftMargin: 2
            Layout.rightMargin: 2
            spacing: 6

            Icon {
                name: "error"
                size: 14
                color: Theme.color.error
            }

            Text {
                Layout.fillWidth: true
                text: root.activeNetworkError
                textFormat: Text.PlainText
                color: Theme.color.error
                font.family: Theme.font.ui
                font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                wrapMode: Text.WordWrap
                lineHeight: 1.2
                renderType: Text.NativeRendering
            }
        }

        Repeater {
            model: ScriptModel {
                values: NetworkService.wifiNetworks
            }

            Rectangle {
                id: wifiRow
                required property var modelData
                readonly property string ssid: modelData?.name ?? ""
                readonly property bool isConnected: !!(modelData?.connected)
                readonly property bool isConnecting: NetworkService.isConnecting(modelData)
                readonly property bool secured: NetworkService.isSecured(modelData)
                readonly property bool canUsePsk: root.isPskSupported(modelData)
                readonly property int bars: NetworkService.signalBars(modelData?.signalStrength ?? 0)
                readonly property bool isExpanded: root.expandedSsid === ssid
                readonly property bool hovered: wifiRowMouse.containsMouse

                onIsExpandedChanged: {
                    if (isExpanded && canUsePsk && root.visible) {
                        pwInput.text = "";
                        Qt.callLater(() => {
                            if (pwInput.enabled)
                                pwInput.forceActiveFocus();
                        });
                    }
                }

                Layout.fillWidth: true
                implicitHeight: wifiCol.implicitHeight + (isExpanded ? 20 : 12)
                radius: Theme.radius.control ?? 8
                color: isExpanded
                    ? Theme.color.hover
                    : (hovered ? Theme.color.hover : "transparent")

                Behavior on color {
                    ColorAnimation {
                        duration: Theme.motion.instant ?? 80
                    }
                }

                MouseArea {
                    id: wifiRowMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        root.networkError = "";
                        if (wifiRow.isConnected) {
                            NetworkService.disconnectNetwork(wifiRow.modelData);
                            return;
                        }
                        if (!wifiRow.secured || wifiRow.modelData.known) {
                            root.closePassword();
                            NetworkService.connectNetwork(wifiRow.modelData);
                            return;
                        }
                        if (wifiRow.isExpanded) {
                            root.closePassword();
                        } else {
                            root.passwordError = "";
                            root.showPassword = false;
                            root.expandedSsid = wifiRow.ssid;
                        }
                    }
                }

                ColumnLayout {
                    id: wifiCol
                    anchors {
                        left: parent.left
                        right: parent.right
                        top: parent.top
                        leftMargin: wifiRow.isExpanded ? 10 : 8
                        rightMargin: wifiRow.isExpanded ? 10 : 8
                        topMargin: wifiRow.isExpanded ? 10 : 6
                    }
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        // 7x4 dot signal glyph
                        DotGrid {
                            cols: 7
                            rows: 4
                            pitch: Theme.dots.specs?.status?.pitch ?? 3
                            dotSize: Theme.dots.specs?.status?.size ?? 2
                            round: false
                            revision: wifiRow.bars + (wifiRow.isConnected ? 10 : 0)
                            lit: (x, y) => {
                                if (x % 2 === 1)
                                    return 0;
                                const barIdx = Math.floor(x / 2) + 1;
                                const thr = 4 - barIdx;
                                if (y < thr || barIdx > wifiRow.bars)
                                    return 0;
                                return wifiRow.isConnected ? 1 : 2;
                            }
                        }

                        Text {
                            Layout.fillWidth: true
                            text: wifiRow.ssid
                            textFormat: Text.PlainText
                            color: (wifiRow.isConnected || wifiRow.isExpanded) ? Theme.color.text : Theme.color.textSecondary
                            font.family: Theme.font.ui
                            font.pixelSize: Theme.fontSizes.ui.body ?? 13
                            elide: Text.ElideRight
                            lineHeight: 1.2
                            renderType: Text.NativeRendering
                        }

                        Icon {
                            visible: wifiRow.secured && !wifiRow.isConnected
                            name: "lock"
                            size: 14
                            color: wifiRow.isExpanded ? Theme.color.textSecondary : Theme.color.textMuted
                        }

                        Text {
                            visible: wifiRow.isExpanded || !wifiRow.secured || wifiRow.isConnecting
                            text: wifiRow.isConnecting
                                ? "CONNECTING"
                                : NetworkService.securityLabel(wifiRow.modelData)
                            textFormat: Text.PlainText
                            color: Theme.color.textMuted
                            font.family: Theme.font.mono
                            font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                            font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                            lineHeight: 1.0
                            renderType: Text.NativeRendering
                        }

                        LedDot {
                            visible: wifiRow.isConnected
                            active: true
                        }
                    }

                    // Expanded inline password input well (PSK networks only)
                    Rectangle {
                        visible: wifiRow.isExpanded && wifiRow.canUsePsk
                        Layout.fillWidth: true
                        implicitHeight: Theme.component.controlCenter?.inputHeight ?? 32
                        radius: Theme.radius.control ?? 8
                        color: Theme.color.well
                        border.width: Theme.hairlineWidth
                        border.color: root.passwordError.length > 0
                            ? Theme.color.error
                            : (pwInput.activeFocus ? Theme.color.hairlineFocus : Theme.color.hairline)

                        RowLayout {
                            anchors {
                                fill: parent
                                leftMargin: 10
                                rightMargin: 8
                            }
                            spacing: 8

                            TextInput {
                                id: pwInput
                                Layout.fillWidth: true
                                enabled: wifiRow.isExpanded && wifiRow.canUsePsk && root.visible
                                color: Theme.color.text
                                font.family: Theme.font.mono
                                font.pixelSize: Theme.fontSizes.mono.body ?? 12
                                echoMode: root.showPassword ? TextInput.Normal : TextInput.Password
                                selectionColor: Theme.color.accent
                                selectedTextColor: Theme.color.textOnAccent
                                clip: true
                                activeFocusOnTab: true
                                onEnabledChanged: {
                                    if (!enabled) {
                                        text = "";
                                        focus = false;
                                    }
                                }
                                onTextEdited: root.passwordError = ""
                                Keys.onReturnPressed: {
                                    if (!enabled)
                                        return;
                                    if (text.length > 0) {
                                        NetworkService.connectWithPassword(wifiRow.modelData, text);
                                        root.closePassword();
                                    }
                                }
                                Keys.onEscapePressed: ev => {
                                    if (!enabled)
                                        return;
                                    ev.accepted = true;
                                    root.closePassword();
                                }

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: pwInput.text.length === 0
                                    text: "Password"
                                    textFormat: Text.PlainText
                                    color: Theme.color.textMuted
                                    font.family: Theme.font.mono
                                    font.pixelSize: Theme.fontSizes.mono.body ?? 12
                                    renderType: Text.NativeRendering
                                }
                            }

                            Icon {
                                name: root.showPassword ? "visibility" : "visibility_off"
                                size: Theme.iconSizes.menu ?? 16
                                color: Theme.color.textMuted

                                MouseArea {
                                    anchors.fill: parent
                                    anchors.margins: -4
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.showPassword = !root.showPassword
                                }
                            }
                        }
                    }

                    RowLayout {
                        visible: wifiRow.isExpanded && wifiRow.canUsePsk && root.passwordError.length > 0
                        Layout.fillWidth: true
                        spacing: 6

                        Icon {
                            name: "error"
                            size: 14
                            color: Theme.color.error
                        }

                        Text {
                            Layout.fillWidth: true
                            text: root.passwordError
                            textFormat: Text.PlainText
                            color: Theme.color.error
                            font.family: Theme.font.ui
                            font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                            elide: Text.ElideRight
                            lineHeight: 1.2
                            renderType: Text.NativeRendering
                        }
                    }

                    RowLayout {
                        visible: wifiRow.isExpanded && wifiRow.canUsePsk
                        Layout.fillWidth: true
                        spacing: 6

                        Item { Layout.fillWidth: true }

                        PillButton {
                            variant: "ghost"
                            text: "Cancel"
                            onClicked: root.closePassword()
                        }

                        PillButton {
                            variant: "primary"
                            text: "Connect"
                            enabled: pwInput.text.length >= 1
                            onClicked: {
                                NetworkService.connectWithPassword(wifiRow.modelData, pwInput.text);
                                root.closePassword();
                            }
                        }
                    }

                    // Unsupported security notice (enterprise/WEP)
                    ColumnLayout {
                        visible: wifiRow.isExpanded && !wifiRow.canUsePsk
                        Layout.fillWidth: true
                        spacing: 8

                        Text {
                            Layout.fillWidth: true
                            text: "This network's security type isn't supported here. Configure it in NetworkManager."
                            textFormat: Text.PlainText
                            color: Theme.color.textSecondary
                            font.family: Theme.font.ui
                            font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                            wrapMode: Text.WordWrap
                            lineHeight: 1.25
                            renderType: Text.NativeRendering
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            Item { Layout.fillWidth: true }

                            PillButton {
                                variant: "ghost"
                                text: "Close"
                                onClicked: root.closePassword()
                            }
                        }
                    }
                }
            }
        }
    }
}
