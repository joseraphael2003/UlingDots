import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Services.Notifications
import qs.services
import qs.components

// Notification Center popup anchored below the right top island.
// Lazily instantiated only while shown; incremental ScriptModels preserve reply drafts across updates.
PanelWindow {
    id: root

    property bool shown: false

    readonly property real panelWidth: Theme.component.notificationCenter?.width ?? 360
    readonly property real panelPad: Theme.component.notificationCenter?.pad ?? 12
    readonly property real panelGap: Theme.component.notificationCenter?.gap ?? 12
    readonly property real groupGap: Theme.component.notificationCenter?.groupGap ?? 6
    readonly property real itemPadY: Theme.component.notificationCenter?.itemPadY ?? 9
    readonly property real itemPadX: Theme.component.notificationCenter?.itemPadX ?? 10
    readonly property real cardIcon: Theme.component.notificationCenter?.cardIcon ?? 32
    readonly property real cardGap: Theme.component.notificationCenter?.cardGap ?? 10
    readonly property real topOffset: (Theme.layout.island?.topGap ?? 6)
        + (Theme.layout.island?.height ?? 28)
        + (Theme.layout.popup?.gapBelowIsland ?? 8)
    readonly property real sideGap: Theme.layout.island?.sideGap ?? 12
    readonly property real dockClearance: (Theme.layout.dock?.height ?? 56)
        + (Theme.layout.dock?.bottomGap ?? 12)
        + 20
    readonly property real screenH: root.screen?.height ?? 1440
    readonly property real maxPanelHeight: Math.max(360, screenH - topOffset - dockClearance)

    readonly property int shadowBlur: Theme.elevation.popupShadow?.blur ?? 24
    readonly property int shadowOffsetY: Theme.elevation.popupShadow?.y ?? 8
    readonly property int topShadowPad: Math.min(shadowBlur, Math.round(topOffset))
    readonly property int rightShadowPad: Math.min(shadowBlur, Math.round(sideGap))
    readonly property int leftShadowPad: shadowBlur
    readonly property int bottomShadowPad: shadowBlur + shadowOffsetY

    property var replyDrafts: Object.create(null)
    property var _openReplies: Object.create(null)
    property int _openReplyCount: 0

    signal closeAllReplies()

    function _focusPanel() {
        if (shown)
            keyScope.forceActiveFocus();
    }

    function _setReplyOpen(id, open) {
        if (id === undefined || id === null)
            return;
        const key = String(id);
        const had = !!_openReplies[key];
        if (open)
            _openReplies[key] = true;
        else
            delete _openReplies[key];
        _openReplyCount = Object.keys(_openReplies).length;
        if (!open && had && _openReplyCount === 0)
            Qt.callLater(_focusPanel);
    }

    function _closeOpenReplies() {
        if (_openReplyCount === 0)
            return false;
        _openReplies = Object.create(null);
        _openReplyCount = 0;
        closeAllReplies();
        return true;
    }

    function open() {
        shown = true;
    }
    function close() {
        shown = false;
    }
    function toggle() {
        shown = !shown;
    }

    function groupKeyFor(n) {
        return Notifications.appKey(n);
    }

    function draftFor(id) {
        return (id !== undefined && id !== null && replyDrafts[id]) ? replyDrafts[id] : "";
    }

    function setDraft(id, text) {
        if (id === undefined || id === null)
            return;
        if (text && text.length > 0)
            replyDrafts[id] = text;
        else
            delete replyDrafts[id];
    }

    function clearDraft(id) {
        if (id !== undefined && id !== null)
            delete replyDrafts[id];
    }

    Connections {
        target: Notifications
        function onListChanged() {
            const draftKeys = Object.keys(root.replyDrafts);
            const openKeys = Object.keys(root._openReplies);
            if (!draftKeys.length && !openKeys.length)
                return;
            const alive = Object.create(null);
            for (const n of Notifications.list)
                alive[String(n.id)] = true;
            for (const k of draftKeys) {
                if (!alive[k])
                    delete root.replyDrafts[k];
            }
            let removedOpen = false;
            for (const k of openKeys) {
                if (!alive[k]) {
                    delete root._openReplies[k];
                    removedOpen = true;
                }
            }
            if (removedOpen) {
                root._openReplyCount = Object.keys(root._openReplies).length;
                if (root._openReplyCount === 0)
                    Qt.callLater(root._focusPanel);
            }
        }
    }

    onShownChanged: {
        Notifications.centerOpen = shown;
        if (!shown) {
            _openReplies = Object.create(null);
            _openReplyCount = 0;
        }
        if (shown)
            Qt.callLater(root._focusPanel);
    }

    Component.onCompleted: {
        ShellRegistry.notificationCenter = root;
        Notifications.centerOpen = shown;
    }

    Component.onDestruction: {
        Notifications.centerOpen = false;
        if (ShellRegistry.notificationCenter === root)
            ShellRegistry.notificationCenter = null;
    }

    readonly property var quietPattern: [
        ".............",
        "....+++++....",
        "..++.....++..",
        ".+.........+.",
        ".+....#....+.",
        ".+...###...+.",
        ".+..##@##..+.",
        ".+...###...+.",
        ".+....#....+.",
        ".+.........+.",
        "..++.....++..",
        "....+++++....",
        "............."
    ]

    visible: shown
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore // placed by the shell; hypr reserves the island strip for windows
    WlrLayershell.namespace: "uling-dots-notification-center"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: root.shown ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    anchors {
        top: true
        right: true
    }
    margins.top: Math.round(topOffset) - topShadowPad
    margins.right: Math.round(sideGap) - rightShadowPad
    implicitWidth: Math.ceil(panelWidth + leftShadowPad + rightShadowPad)
    implicitHeight: Math.ceil(panel.height + topShadowPad + bottomShadowPad)

    Region { id: emptyMask }
    Region { id: panelMask; item: panel }
    mask: root.visible ? panelMask : emptyMask

    HyprlandFocusGrab {
        id: focusGrab
        active: root.visible && !Capture.active
        windows: [root]
        onCleared: root.close()
    }

    Item {
        id: keyScope
        anchors.fill: parent
        focus: root.visible
        Keys.onEscapePressed: {
            if (!root._closeOpenReplies())
                root.close();
        }

        RectangularShadow {
            anchors.fill: panel
            offset: Qt.vector2d(0, root.shadowOffsetY)
            blur: root.shadowBlur
            radius: panel.radius
            color: Theme.popupShadowColor
        }

        Rectangle {
            id: panel
            x: root.leftShadowPad
            y: root.topShadowPad
            width: root.panelWidth
            height: contentLoader.item
                ? Math.min(root.maxPanelHeight, Math.ceil(contentLoader.item.desiredHeight))
                : 1
            radius: Theme.radius.outer ?? 20
            color: Theme.color.surface
            border.width: Theme.hairlineWidth
            border.color: Theme.color.hairline

            Loader {
                id: contentLoader
                anchors.fill: parent
                active: root.shown
                sourceComponent: centerContent
            }
        }
    }

    Component {
        id: centerContent

        Item {
            id: centerRoot

            readonly property var groupKeys: {
                const keys = [];
                const seen = Object.create(null);
                for (const n of Notifications.list) {
                    const k = root.groupKeyFor(n);
                    if (!seen[k]) {
                        seen[k] = true;
                        keys.push(k);
                    }
                }
                return keys;
            }

            readonly property real fixedHeaderHeight: headerRow.implicitHeight
                + headerDivider.implicitHeight
                + root.panelGap * 2
                + root.panelPad * 2
            readonly property real maxListHeight: Math.max(160, Math.floor(root.maxPanelHeight - fixedHeaderHeight))
            readonly property real bodyContentHeight: Notifications.count === 0
                ? Math.max(Theme.component.notificationCenter?.emptyMinHeight ?? 340, emptyCol.implicitHeight + 48)
                : Math.min(listCol.implicitHeight, maxListHeight)
            readonly property real desiredHeight: fixedHeaderHeight + bodyContentHeight

            ColumnLayout {
                id: mainCol
                anchors {
                    fill: parent
                    margins: root.panelPad
                }
                spacing: root.panelGap

                // Header
                RowLayout {
                    id: headerRow
                    Layout.fillWidth: true
                    Layout.leftMargin: 2
                    Layout.rightMargin: 2
                    spacing: 8

                    RowLayout {
                        Layout.alignment: Qt.AlignVCenter
                        spacing: 8

                        Text {
                            Layout.alignment: Qt.AlignBaseline
                            text: "Notifications"
                            textFormat: Text.PlainText
                            color: Theme.color.text
                            font.family: Theme.font.ui
                            font.pixelSize: Theme.fontSizes.ui.title ?? 15
                            lineHeight: 1.0
                            renderType: Text.NativeRendering
                        }

                        Text {
                            Layout.alignment: Qt.AlignBaseline
                            text: String(Notifications.count)
                            textFormat: Text.PlainText
                            color: Notifications.count > 0 ? Theme.color.textSecondary : Theme.color.textMuted
                            font.family: Theme.font.mono
                            font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                            font.features: ({ "tnum": 1 })
                            lineHeight: 1.0
                            renderType: Text.NativeRendering
                        }
                    }

                    Item { Layout.fillWidth: true }

                    PillButton {
                        text: "Quiet"
                        iconName: "do_not_disturb_on"
                        iconSize: 14
                        iconFill: Notifications.dnd ? 1 : 0
                        pill: true
                        buttonHeight: Theme.component.notificationCenter?.quietChipHeight ?? 24
                        padX: Theme.component.notificationCenter?.quietChipPadX ?? 8
                        active: Notifications.dnd
                        onClicked: Quiet.setEnabled(!Notifications.dnd)
                    }

                    PillButton {
                        text: "Clear all"
                        pill: true
                        enabled: Notifications.count > 0
                        onClicked: Notifications.clearAll()
                    }
                }

                HDivider {
                    id: headerDivider
                }

                // Empty State
                Item {
                    visible: Notifications.count === 0
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    ColumnLayout {
                        id: emptyCol
                        anchors.centerIn: parent
                        width: parent.width - 48
                        spacing: 14

                        Rectangle {
                            Layout.alignment: Qt.AlignHCenter
                            readonly property real sz: Theme.component.notificationCenter?.emptyGlyphSize ?? 84
                            width: sz
                            height: sz
                            radius: sz / 2
                            color: Theme.color.well
                            border.width: Theme.hairlineWidth
                            border.color: Theme.color.divider

                            DotGrid {
                                anchors.centerIn: parent
                                cols: Theme.dots.grids?.tile ?? 13
                                rows: Theme.dots.grids?.tile ?? 13
                                pitch: Theme.dots.specs?.osd?.pitch ?? 5
                                dotSize: Theme.dots.specs?.osd?.size ?? 3
                                circleMask: true
                                round: true
                                lit: (x, y) => {
                                    const ch = root.quietPattern[y]?.[x] ?? ".";
                                    if (ch === "@")
                                        return 1;
                                    if (ch === "#")
                                        return 2;
                                    if (ch === "+")
                                        return Theme.color.textSecondary;
                                    return 0;
                                }
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            Text {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                text: "All caught up"
                                textFormat: Text.PlainText
                                color: Theme.color.text
                                font.family: Theme.font.ui
                                font.pixelSize: Theme.fontSizes.ui.title ?? 15
                                lineHeight: 1.2
                                renderType: Text.NativeRendering
                            }

                            Text {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                text: Notifications.dnd
                                    ? "No unread notifications · Quiet mode active"
                                    : "No unread notifications"
                                textFormat: Text.PlainText
                                color: Theme.color.textSecondary
                                font.family: Theme.font.ui
                                font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                                wrapMode: Text.Wrap
                                lineHeight: 1.25
                                renderType: Text.NativeRendering
                            }
                        }
                    }
                }

                // Populated grouped list (incremental ScriptModels keyed by group string and notification id)
                Flickable {
                    id: listFlick
                    visible: Notifications.count > 0
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    contentWidth: width
                    contentHeight: listCol.implicitHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    interactive: contentHeight > height

                    ColumnLayout {
                        id: listCol
                        width: listFlick.width
                        spacing: root.panelGap

                        Repeater {
                            model: ScriptModel {
                                values: centerRoot.groupKeys
                            }

                            ColumnLayout {
                                id: groupCol
                                required property string modelData
                                required property int index
                                readonly property string groupKey: modelData
                                readonly property var groupItems: Notifications.list.filter(n => root.groupKeyFor(n) === groupKey)
                                readonly property var leadNotif: groupItems.length > 0 ? groupItems[0] : null
                                readonly property string groupAppName: (leadNotif?.appName || leadNotif?.desktopEntry || groupKey || "System").trim()

                                visible: groupItems.length > 0
                                Layout.fillWidth: true
                                spacing: root.panelGap

                                HDivider {
                                    visible: groupCol.index > 0
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: root.groupGap

                                    // Group header
                                    RowLayout {
                                        Layout.fillWidth: true
                                        Layout.leftMargin: 2
                                        Layout.rightMargin: 2
                                        spacing: 8

                                        NotifIcon {
                                            notification: groupCol.leadNotif
                                            slotSize: Theme.component.notificationCenter?.groupIconSize ?? 16
                                            iconSize: Theme.component.notificationCenter?.groupIconSize ?? 16
                                            allowImage: Notifications.imageIsAppIcon(groupCol.leadNotif)
                                            showStatusGlyph: false
                                        }

                                        Text {
                                            Layout.fillWidth: true
                                            text: `${groupCol.groupAppName.toUpperCase()} · ${groupCol.groupItems.length}`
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

                                        Item {
                                            implicitWidth: 18
                                            implicitHeight: 18

                                            Icon {
                                                anchors.centerIn: parent
                                                name: "close"
                                                size: Theme.iconSizes.menu ?? 16
                                                color: grpCloseMouse.containsMouse ? Theme.color.text : Theme.color.textMuted
                                            }

                                            MouseArea {
                                                id: grpCloseMouse
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    for (const n of groupCol.groupItems.slice())
                                                        Notifications.dismiss(n);
                                                }
                                            }
                                        }
                                    }

                                    // Notifications within group (keyed by notification id)
                                    Repeater {
                                        model: ScriptModel {
                                            values: groupCol.groupItems
                                            objectProp: "id"
                                        }

                                        Rectangle {
                                            id: itemCard
                                            required property var modelData
                                            readonly property var n: modelData
                                            readonly property bool isCritical: n?.urgency === NotificationUrgency.Critical
                                            readonly property var rawProgress: n?.hints ? n.hints["value"] : undefined
                                            readonly property bool hasProgress: rawProgress !== undefined && rawProgress !== null && !isNaN(Number(rawProgress))
                                            readonly property int progressPct: hasProgress ? Math.max(0, Math.min(100, Math.round(Number(rawProgress)))) : 0
                                            readonly property bool isAvatar: n?.hints?.["x-onyx-avatar"] === true
                                            readonly property bool showCardImage: (n?.image ?? "").length > 0 && !Notifications.imageIsAppIcon(n)
                                            readonly property bool hovered: itemHover.hovered

                                            Layout.fillWidth: true
                                            implicitHeight: itemRow.implicitHeight + root.itemPadY * 2
                                            radius: Theme.radius.tile ?? 12
                                            color: Theme.color.tile
                                            border.width: Theme.hairlineWidth
                                            border.color: isCritical
                                                ? Theme.c(Theme.component.toast?.criticalBorder ?? "rgba(255,59,48,0.35)")
                                                : (hovered ? Theme.color.hairlineFocus : Theme.color.hairline)

                                            Rectangle {
                                                anchors.fill: parent
                                                visible: itemCard.isCritical
                                                radius: parent.radius
                                                color: Theme.c(Theme.component.toast?.criticalFill ?? "rgba(255,59,48,0.08)")
                                            }

                                            HoverHandler {
                                                id: itemHover
                                            }

                                            MouseArea {
                                                anchors.fill: parent
                                                acceptedButtons: Qt.LeftButton
                                                onClicked: {
                                                    if (!itemCard.n)
                                                        return;
                                                    const hasDefault = (itemCard.n.actions ?? []).some(a => a.identifier === "default");
                                                    if (hasDefault) {
                                                        Notifications.invoke(itemCard.n, "default");
                                                        root.close();
                                                    }
                                                }
                                            }

                                            RowLayout {
                                                id: itemRow
                                                anchors {
                                                    left: parent.left
                                                    right: parent.right
                                                    top: parent.top
                                                    topMargin: root.itemPadY
                                                    leftMargin: root.itemPadX
                                                    rightMargin: root.itemPadX
                                                }
                                                spacing: root.cardGap

                                                NotifIcon {
                                                    Layout.alignment: Qt.AlignTop
                                                    visible: itemCard.showCardImage
                                                    notification: itemCard.n
                                                    slotSize: root.cardIcon
                                                    iconSize: root.cardIcon
                                                    circular: itemCard.isAvatar
                                                    showStatusGlyph: false
                                                }

                                                ColumnLayout {
                                                    id: itemCol
                                                    Layout.fillWidth: true
                                                    spacing: 3

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 8

                                                        Text {
                                                            Layout.fillWidth: true
                                                            text: itemCard.n?.summary || itemCard.n?.appName || ""
                                                            textFormat: Text.PlainText
                                                            color: Theme.color.text
                                                            font.family: Theme.font.ui
                                                            font.pixelSize: Theme.fontSizes.ui.body ?? 13
                                                            font.features: ({ "tnum": 1 })
                                                            wrapMode: Text.Wrap
                                                            maximumLineCount: 2
                                                            elide: Text.ElideRight
                                                            lineHeight: 1.25
                                                            renderType: Text.NativeRendering
                                                        }

                                                        Text {
                                                            Layout.alignment: Qt.AlignTop
                                                            Layout.topMargin: 2
                                                            text: ShellRegistry.formatRelativeTime(Notifications.time(itemCard.n), ShellRegistry.now)
                                                            textFormat: Text.PlainText
                                                            color: Theme.color.textMuted
                                                            font.family: Theme.font.mono
                                                            font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                                                            font.features: ({ "tnum": 1 })
                                                            lineHeight: 1.0
                                                            renderType: Text.NativeRendering
                                                        }

                                                        Item {
                                                            visible: itemCard.hovered || itemCloseMouse.containsMouse
                                                            Layout.alignment: Qt.AlignTop
                                                            implicitWidth: 16
                                                            implicitHeight: 16

                                                            Icon {
                                                                anchors.centerIn: parent
                                                                name: "close"
                                                                size: 14
                                                                color: itemCloseMouse.containsMouse ? Theme.color.text : Theme.color.textMuted
                                                            }

                                                            MouseArea {
                                                                id: itemCloseMouse
                                                                anchors.fill: parent
                                                                hoverEnabled: true
                                                                cursorShape: Qt.PointingHandCursor
                                                                onClicked: {
                                                                    if (itemCard.n)
                                                                        Notifications.dismiss(itemCard.n);
                                                                }
                                                            }
                                                        }
                                                    }

                                                    Text {
                                                        Layout.fillWidth: true
                                                        visible: (itemCard.n?.body ?? "").length > 0
                                                        text: itemCard.n?.body ?? ""
                                                        textFormat: Text.PlainText
                                                        color: Theme.color.textSecondary
                                                        font.family: Theme.font.ui
                                                        font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                                                        font.features: ({ "tnum": 1 })
                                                        wrapMode: Text.Wrap
                                                        maximumLineCount: 4
                                                        elide: Text.ElideRight
                                                        lineHeight: 1.25
                                                        renderType: Text.NativeRendering
                                                    }

                                                    // Progress bar if present
                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Layout.topMargin: 4
                                                        visible: itemCard.hasProgress
                                                        spacing: 8

                                                        Item {
                                                            id: ncProgTrack
                                                            Layout.fillWidth: true
                                                            implicitHeight: ncProgGrid.implicitHeight + 4

                                                            DotGrid {
                                                                id: ncProgGrid
                                                                anchors.verticalCenter: parent.verticalCenter
                                                                anchors.left: parent.left
                                                                readonly property real p: Theme.dots.specs?.bar?.pitch ?? 4
                                                                readonly property real s: Theme.dots.specs?.bar?.size ?? 2
                                                                readonly property int litCols: Math.round((itemCard.progressPct / 100) * cols)
                                                                cols: Math.max(12, Math.floor((Math.max(48, ncProgTrack.width) - s) / p) + 1)
                                                                rows: Theme.component.toast?.progressRows ?? 2
                                                                pitch: p
                                                                dotSize: s
                                                                round: false
                                                                revision: itemCard.progressPct + cols * 1000
                                                                lit: (x, y) => {
                                                                    if (x >= litCols)
                                                                        return 0;
                                                                    return x === litCols - 1 ? 2 : 1;
                                                                }
                                                            }
                                                        }

                                                        Text {
                                                            text: `${itemCard.progressPct}%`
                                                            textFormat: Text.PlainText
                                                            color: Theme.color.text
                                                            font.family: Theme.font.mono
                                                            font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                                                            font.features: ({ "tnum": 1 })
                                                            lineHeight: 1.0
                                                            renderType: Text.NativeRendering
                                                        }
                                                    }

                                                    NotifActions {
                                                        id: cardActions
                                                        property string trackedId: ""
                                                        Layout.fillWidth: true
                                                        Layout.topMargin: 4
                                                        notification: itemCard.n
                                                        draft: root.draftFor(itemCard.n?.id)
                                                        onDraftEdited: text => {
                                                            const id = itemCard.n?.id ?? cardActions.trackedId;
                                                            if (id !== undefined && id !== null && String(id).length > 0)
                                                                root.setDraft(id, text);
                                                        }
                                                        onReplyToggled: open => {
                                                            if (open) {
                                                                const id = itemCard.n?.id;
                                                                cardActions.trackedId = (id !== undefined && id !== null) ? String(id) : "";
                                                                if (cardActions.trackedId.length > 0)
                                                                    root._setReplyOpen(cardActions.trackedId, true);
                                                            } else {
                                                                const id = cardActions.trackedId
                                                                    || ((itemCard.n?.id !== undefined && itemCard.n?.id !== null) ? String(itemCard.n.id) : "");
                                                                if (id.length > 0)
                                                                    root._setReplyOpen(id, false);
                                                                cardActions.trackedId = "";
                                                            }
                                                        }
                                                        Connections {
                                                            target: root
                                                            function onCloseAllReplies() {
                                                                if (cardActions.replyOpen)
                                                                    cardActions.replyOpen = false;
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Rectangle {
                        visible: listFlick.contentHeight > listFlick.height
                        anchors.right: parent.right
                        anchors.rightMargin: 1
                        width: 2
                        radius: 1
                        color: Theme.color.hairlineFocus
                        y: Math.round(listFlick.visibleArea.yPosition * listFlick.height)
                        height: Math.max(16, Math.round(listFlick.visibleArea.heightRatio * listFlick.height))
                    }
                }
            }
        }
    }
}
