import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import qs.services

// One application row in Settings > Notifications with an in-place expander for per-app rules.
Item {
    id: root

    required property var app
    required property var rules
    property bool expanded: false
    property bool divider: true
    property bool controlsEnabled: true

    signal toggleExpanded()
    signal ruleChanged(string field, bool value)

    readonly property var metrics: Theme.component.settings ?? ({})
    readonly property int iconSize: metrics.appIconSize ?? 28
    readonly property string displayName: app?.name || app?.desktopEntry || app?.key || "Application"
    readonly property string iconSource: _resolveIcon(app?.icon, app?.desktopEntry)
    readonly property string summaryText: {
        if (!rules?.enabled)
            return rules?.critical ? "Muted · Critical allowed" : "Muted";
        const parts = [];
        if (rules.banners) parts.push("Banners");
        if (rules.history) parts.push("History");
        if (rules.sound) parts.push("Sound");
        if (rules.critical) parts.push("Critical");
        return parts.length > 0 ? parts.join(" · ") : "Silent";
    }

    Layout.fillWidth: true
    implicitHeight: body.implicitHeight

    function _resolveIcon(rawIcon, desktopEntry) {
        const raw = String(rawIcon ?? "").trim();
        const entry = String(desktopEntry ?? "").trim();
        if (Windows.isSettingsIcon(raw) || Windows.isSettingsIcon(entry))
            return Windows.settingsGearSource();
        if (raw.startsWith("file://"))
            return raw;
        if (raw.startsWith("/"))
            return "file://" + raw;
        if (entry.length > 0) {
            const desk = Windows.desktopEntryFor(entry);
            if (desk?.icon) {
                if (Windows.isSettingsIcon(desk.icon))
                    return Windows.settingsGearSource();
                if (desk.icon.startsWith("file://"))
                    return desk.icon;
                if (desk.icon.startsWith("/"))
                    return "file://" + desk.icon;
                const foundDesk = Quickshell.iconPath(desk.icon, "");
                if (foundDesk && foundDesk.length > 0 && !foundDesk.includes("/status/"))
                    return foundDesk;
            }
        }
        if (raw.length > 0) {
            if (/^(network|dialog|security|battery)-/.test(raw))
                return "";
            const found = Quickshell.iconPath(raw, "");
            if (found && found.length > 0 && !found.includes("/status/"))
                return found;
        }
        if (entry.length > 0) {
            if (/^(network|dialog|security|battery)-/.test(entry))
                return "";
            const foundEntry = Quickshell.iconPath(entry, "");
            if (foundEntry && foundEntry.length > 0 && !foundEntry.includes("/status/"))
                return foundEntry;
        }
        return "";
    }

    ColumnLayout {
        id: body
        width: parent.width
        spacing: 0

        HDivider {
            Layout.fillWidth: true
            visible: root.divider
            color: Theme.color.divider
        }

        Item {
            id: header
            Layout.fillWidth: true
            implicitHeight: Math.max(root.metrics.rowHeight ?? 44, headerRow.implicitHeight + 2 * (root.metrics.rowPadY ?? 8))
            activeFocusOnTab: true

            Accessible.role: Accessible.Button
            Accessible.name: root.displayName
            Accessible.description: root.expanded ? "Expanded" : "Collapsed"
            Accessible.onPressAction: root.toggleExpanded()

            Keys.onSpacePressed: if (!event.isAutoRepeat) root.toggleExpanded()
            Keys.onReturnPressed: if (!event.isAutoRepeat) root.toggleExpanded()
            Keys.onEnterPressed: if (!event.isAutoRepeat) root.toggleExpanded()

            Rectangle {
                anchors.fill: parent
                radius: Theme.radius.control ?? 8
                color: "transparent"
                border.width: header.activeFocus ? Theme.hairlineWidth : 0
                border.color: Theme.color.text
            }

            MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.toggleExpanded()
            }

            RowLayout {
                id: headerRow
                anchors.fill: parent
                anchors.topMargin: root.metrics.rowPadY ?? 8
                anchors.bottomMargin: anchors.topMargin
                spacing: root.metrics.rowPadX ?? 12

                Item {
                    Layout.preferredWidth: root.iconSize
                    Layout.preferredHeight: root.iconSize

                    IconImage {
                        anchors.centerIn: parent
                        visible: root.iconSource.length > 0
                        implicitSize: root.iconSize
                        source: root.iconSource
                    }

                    Icon {
                        anchors.centerIn: parent
                        visible: root.iconSource.length === 0
                        name: "notifications"
                        size: Theme.iconSizes.control ?? 20
                        color: Theme.color.textSecondary
                    }
                }

                Column {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    spacing: 2

                    Text {
                        width: parent.width
                        text: root.displayName
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: Theme.color.text
                        font.family: Theme.font.ui
                        font.pixelSize: Theme.fontSizes.ui.body ?? 13
                    }

                    Text {
                        width: parent.width
                        text: root.summaryText
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: Theme.color.textSecondary
                        font.family: Theme.font.ui
                        font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                    }
                }

                SettingsSwitch {
                    label: "Allow notifications from " + root.displayName
                    checked: !!root.rules?.enabled
                    enabled: root.controlsEnabled
                    onToggled: next => root.ruleChanged("enabled", next)
                }

                Icon {
                    name: root.expanded ? "expand_less" : "expand_more"
                    size: Theme.iconSizes.menu ?? 16
                    color: Theme.color.textSecondary
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.leftMargin: root.iconSize + (root.metrics.rowPadX ?? 12)
            Layout.bottomMargin: root.expanded ? (root.metrics.rowPadY ?? 8) : 0
            visible: root.expanded
            spacing: 0

            SettingsRow {
                label: "Show banners"
                note: "Display pop-up toasts when notifications arrive."
                divider: true
                SettingsSwitch {
                    label: "Show banners for " + root.displayName
                    checked: !!root.rules?.banners
                    enabled: root.controlsEnabled && !!root.rules?.enabled
                    onToggled: next => root.ruleChanged("banners", next)
                }
            }

            SettingsRow {
                label: "Keep in history"
                note: "Keep notifications in the notification centre."
                divider: true
                SettingsSwitch {
                    label: "Keep history for " + root.displayName
                    checked: !!root.rules?.history
                    enabled: root.controlsEnabled && !!root.rules?.enabled
                    onToggled: next => root.ruleChanged("history", next)
                }
            }

            SettingsRow {
                label: "Play sound"
                note: "Play a chime when a toast appears."
                divider: true
                SettingsSwitch {
                    label: "Play sound for " + root.displayName
                    checked: !!root.rules?.sound
                    enabled: root.controlsEnabled && !!root.rules?.enabled
                    onToggled: next => root.ruleChanged("sound", next)
                }
            }

            SettingsRow {
                label: "Allow critical alerts"
                note: "Bypass app mute and Quiet mode for critical alerts."
                divider: true
                SettingsSwitch {
                    label: "Allow critical alerts for " + root.displayName
                    checked: !!root.rules?.critical
                    enabled: root.controlsEnabled
                    onToggled: next => root.ruleChanged("critical", next)
                }
            }
        }
    }
}
