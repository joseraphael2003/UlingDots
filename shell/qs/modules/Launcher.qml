import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Widgets
import qs.services
import qs.components

// Centered 720 px application launcher: search field, category text tabs, plateless 6-column
// icon grid (hover/keyboard-focus backing + small blue focus pill), keyboard nav, and power bar.
PanelWindow {
    id: root

    property bool shown: false
    property int activeCategoryIndex: 0
    property int focusedIndex: 0
    property string hostName: "linux"
    property string _menuEntryId: ""
    property string _menuDesktopPath: ""
    property string _menuLookupId: ""
    readonly property string userName: Quickshell.env("USER") || "user"
    readonly property var _allApps: Apps.all

    readonly property real panelWidth: Theme.component.launcher?.width ?? 720
    readonly property real panelPad: Theme.component.launcher?.pad ?? 16
    readonly property real panelGap: Theme.component.launcher?.gap ?? 14
    readonly property real searchHeight: Theme.component.launcher?.searchHeight ?? 40
    readonly property real searchPadX: Theme.component.launcher?.searchPadX ?? 14
    readonly property int gridCols: Theme.component.launcher?.columns ?? 6
    readonly property real gridCellHeight: Theme.component.launcher?.cellHeight ?? 96
    readonly property int maxGridRows: Theme.component.launcher?.maxGridRows ?? 4
    readonly property real iconSize: Theme.component.launcher?.icon ?? 48
    readonly property int shadowBlur: Theme.elevation.popupShadow?.blur ?? 24
    readonly property int shadowOffsetY: Theme.elevation.popupShadow?.y ?? 8

    readonly property var filteredApps: {
        const q = searchInput.text.trim();
        if (q.length > 0)
            return Apps.search(q, 200);
        const cat = Apps.categories[activeCategoryIndex] ?? "All";
        return Apps.inCategory(cat);
    }

    function open() {
        searchInput.text = "";
        activeCategoryIndex = 0;
        focusedIndex = 0;
        powerRow.resetConfirm();
        shown = true;
    }

    function close() {
        powerRow.resetConfirm();
        if (ShellRegistry.contextMenu?.shown && ShellRegistry.contextMenu.owner === "launcher-tile")
            ShellRegistry.contextMenu.close();
        _menuEntryId = "";
        _menuDesktopPath = "";
        _menuLookupId = "";
        shown = false;
    }

    function toggle() {
        if (shown)
            close();
        else
            open();
    }

    function resolveAppIcon(entry) {
        const icon = entry?.icon ?? "";
        if (Windows.isSettingsIcon(entry?.id) || Windows.isSettingsIcon(icon))
            return Windows.settingsGearSource();
        if (icon.startsWith("/"))
            return "file://" + icon;
        if (icon.length > 0)
            return Quickshell.iconPath(icon, "application-x-executable");
        return Quickshell.iconPath(entry?.id ?? "", "application-x-executable");
    }

    function launchAt(index) {
        if (index < 0 || index >= filteredApps.length)
            return;
        const entry = filteredApps[index];
        close();
        Apps.launch(entry);
    }

    function _liveEntryById(entryId) {
        if (!entryId)
            return null;
        for (let i = 0; i < Apps.all.length; i++) {
            const e = Apps.all[i];
            if (e && e.id === entryId)
                return e;
        }
        return DesktopEntries.byId(entryId) ?? null;
    }

    function _buildTileMenuItems(entry, desktopPath) {
        if (!entry)
            return [];
        const entryId = entry.id;
        const menuItems = [
            {
                label: "Open",
                icon: "open_in_new",
                action: () => {
                    const live = root._liveEntryById(entryId);
                    if (!live)
                        return;
                    root.close();
                    Apps.launch(live);
                }
            }
        ];
        const acts = entry.actions ?? [];
        if (acts.length > 0) {
            menuItems.push({ type: "separator" });
            for (let i = 0; i < acts.length; i++) {
                const act = acts[i];
                const actId = act.id ?? "";
                const actName = act.name ?? "";
                const actIdx = i;
                const ic = act.icon ?? "";
                const icSrc = ic.startsWith("/") ? ("file://" + ic) : (ic.length > 0 ? Quickshell.iconPath(ic, "") : "");
                menuItems.push({
                    label: actName,
                    icon: icSrc.length === 0 ? "bolt" : "",
                    iconSource: icSrc,
                    action: () => {
                        const live = root._liveEntryById(entryId);
                        const liveActs = live?.actions ?? [];
                        const liveAct = liveActs.find(a => a && ((actId && a.id === actId) || a.name === actName)) ?? liveActs[actIdx] ?? null;
                        if (!liveAct)
                            return;
                        root.close();
                        Apps.launchAction(live, liveAct);
                    }
                });
            }
        }
        const pinned = PinnedApps.isPinned(entryId);
        const canPin = pinned || (typeof PinnedApps.canPin === "function" ? PinnedApps.canPin(entryId) : true);
        menuItems.push({ type: "separator" });
        menuItems.push({
            label: pinned ? "Unpin from Dock" : "Pin to Dock",
            icon: "keep",
            enabled: canPin,
            action: () => {
                const live = root._liveEntryById(entryId);
                if (!live)
                    return;
                PinnedApps.togglePin(entryId);
                if (root.visible)
                    Qt.callLater(() => searchInput.forceActiveFocus());
            }
        });
        if (Apps.dolphinAvailable) {
            menuItems.push({
                label: "Open File Location",
                icon: "folder_open",
                enabled: desktopPath.length > 0,
                action: () => {
                    if (!desktopPath)
                        return;
                    root.close();
                    Apps.run(["dolphin", "--select", desktopPath]);
                }
            });
        }
        return menuItems;
    }

    function openTileMenu(entry, x, y) {
        if (!entry || !ShellRegistry.contextMenu)
            return;
        _menuEntryId = entry.id;
        _menuDesktopPath = "";
        _menuLookupId = entry.id;
        const menuItems = _buildTileMenuItems(entry, "");
        ShellRegistry.contextMenu.openAt(root.screen, x, y, menuItems, entry.name, "", {
            keepOverlay: true,
            owner: "launcher-tile"
        });
        if (!Apps.dolphinAvailable)
            return;
        if (desktopLocator.running)
            desktopLocator.running = false;
        desktopLocator.command = [
            "sh", "-c",
            'id="$1"; ' +
            'find_in() { ' +
            '  dir="$1"; rest="$2"; ' +
            '  case "$rest" in *.desktop) f="$dir/$rest";; *) f="$dir/$rest.desktop";; esac; ' +
            '  if [ -f "$f" ]; then printf "%s" "$f"; return 0; fi; ' +
            '  case "$rest" in *-*) ;; *) return 1;; esac; ' +
            '  prefix=""; rem="$rest"; ' +
            '  while case "$rem" in *-*) true;; *) false;; esac; do ' +
            '    head=${rem%%-*}; tail=${rem#*-}; ' +
            '    if [ -n "$prefix" ]; then cand="$prefix-$head"; else cand="$head"; fi; ' +
            '    if [ -d "$dir/$cand" ] && find_in "$dir/$cand" "$tail"; then return 0; fi; ' +
            '    prefix="$cand"; rem="$tail"; ' +
            '  done; ' +
            '  return 1; ' +
            '}; ' +
            'data_home="${XDG_DATA_HOME:-$HOME/.local/share}"; ' +
            'data_dirs="${XDG_DATA_DIRS:-$HOME/.local/share/flatpak/exports/share:/var/lib/flatpak/exports/share:/usr/local/share:/usr/share}"; ' +
            'search="$data_home:$data_dirs"; ' +
            'old_ifs=$IFS; IFS=:; set -- $search; IFS=$old_ifs; ' +
            'for base in "$@"; do ' +
            '  [ -n "$base" ] || continue; ' +
            '  appdir="$base/applications"; ' +
            '  [ -d "$appdir" ] || continue; ' +
            '  if find_in "$appdir" "$id"; then exit 0; fi; ' +
            'done; exit 0',
            "_", entry.id
        ];
        desktopLocator.running = true;
    }

    on_AllAppsChanged: {
        if (ShellRegistry.contextMenu?.shown && ShellRegistry.contextMenu.owner === "launcher-tile") {
            const live = _liveEntryById(_menuEntryId);
            if (!live) {
                ShellRegistry.contextMenu.close();
                _menuEntryId = "";
            }
        }
    }

    onVisibleChanged: {
        if (visible) {
            Qt.callLater(() => {
                searchInput.forceActiveFocus();
                if (filteredApps.length > 0)
                    appGrid.positionViewAtIndex(Math.max(0, focusedIndex), GridView.Beginning);
            });
        }
    }

    onFilteredAppsChanged: {
        if (filteredApps.length === 0)
            focusedIndex = -1;
        else if (focusedIndex < 0 || focusedIndex >= filteredApps.length)
            focusedIndex = 0;
    }

    Component.onCompleted: ShellRegistry.launcher = root
    Component.onDestruction: {
        if (ShellRegistry.launcher === root)
            ShellRegistry.launcher = null;
    }

    function _fallbackHostname() {
        if (!hostnameFallback.path)
            hostnameFallback.path = "/proc/sys/kernel/hostname";
        else
            hostnameFallback.reload();
    }

    FileView {
        path: "/etc/hostname"
        printErrors: false
        onLoaded: {
            const h = text().trim();
            if (h.length > 0)
                root.hostName = h;
            else
                root._fallbackHostname();
        }
        onLoadFailed: root._fallbackHostname()
    }

    FileView {
        id: hostnameFallback
        printErrors: false
        onLoaded: {
            const h = text().trim();
            if (h.length > 0)
                root.hostName = h;
        }
    }

    Process {
        id: desktopLocator
        stdout: StdioCollector {
            onStreamFinished: {
                const resolved = text.trim();
                const lookupId = root._menuLookupId;
                if (!lookupId || lookupId !== root._menuEntryId)
                    return;
                if (!ShellRegistry.contextMenu?.shown || ShellRegistry.contextMenu.owner !== "launcher-tile")
                    return;
                const live = root._liveEntryById(lookupId);
                if (!live) {
                    ShellRegistry.contextMenu.close();
                    return;
                }
                root._menuDesktopPath = resolved;
                ShellRegistry.contextMenu.updateItems(root._buildTileMenuItems(live, resolved), live.name, "");
            }
        }
    }

    visible: shown
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore // placed by the shell; hypr reserves the island strip for windows
    WlrLayershell.namespace: "uling-dots-launcher"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: root.shown ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    readonly property bool _ctxShown: ShellRegistry.contextMenu?.shown ?? false
    on_CtxShownChanged: {
        if (root.visible && !root._ctxShown)
            Qt.callLater(() => searchInput.forceActiveFocus());
    }

    HyprlandFocusGrab {
        id: focusGrab
        active: root.visible && !root._ctxShown && !Capture.active
        windows: [root]
        onCleared: {
            if (!root._ctxShown)
                root.close();
        }
    }

    // Dimmed desktop scrim; clicking outside the card closes the launcher.
    Rectangle {
        anchors.fill: parent
        color: Theme.c(Theme.elevation.modalScrim?.color ?? "rgba(0,0,0,0.36)")

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            onPressed: root.close()
        }

        RectangularShadow {
            anchors.fill: card
            offset: Qt.vector2d(0, root.shadowOffsetY)
            blur: root.shadowBlur
            radius: card.radius
            color: Theme.popupShadowColor
        }

        Rectangle {
            id: card
            anchors.centerIn: parent
            width: root.panelWidth
            height: mainCol.implicitHeight + root.panelPad * 2
            radius: Theme.radius.outer ?? 20
            color: Theme.color.panel
            border.width: Theme.hairlineWidth
            border.color: Theme.color.hairline

            // Prevent backdrop close clicks from triggering inside card.
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
            }

            ColumnLayout {
                id: mainCol
                anchors {
                    left: parent.left
                    right: parent.right
                    top: parent.top
                    margins: root.panelPad
                }
                spacing: root.panelGap

                // Search well
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: root.searchHeight
                    radius: Theme.radius.tile ?? 12
                    color: Theme.color.well
                    border.width: Theme.hairlineWidth
                    border.color: searchInput.activeFocus ? Theme.color.hairlineFocus : Theme.color.hairline

                    RowLayout {
                        anchors {
                            fill: parent
                            leftMargin: root.searchPadX
                            rightMargin: root.searchPadX
                        }
                        spacing: 10

                        Icon {
                            name: "search"
                            size: Theme.iconSizes.control ?? 20
                            color: Theme.color.textSecondary
                        }

                        TextInput {
                            id: searchInput
                            Layout.fillWidth: true
                            color: Theme.color.text
                            selectionColor: Theme.color.accent
                            selectedTextColor: Theme.color.textOnAccent
                            font.family: Theme.font.ui
                            font.pixelSize: Theme.fontSizes.ui.body ?? 13
                            font.features: ({ "tnum": 1 })
                            clip: true

                            onTextChanged: root.focusedIndex = root.filteredApps.length > 0 ? 0 : -1

                            Keys.onPressed: ev => {
                                const count = root.filteredApps.length;
                                if (ev.key === Qt.Key_Escape) {
                                    if (powerRow.confirmAction.length > 0)
                                        powerRow.resetConfirm();
                                    else
                                        root.close();
                                    ev.accepted = true;
                                } else if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) {
                                    root.launchAt(root.focusedIndex);
                                    ev.accepted = true;
                                } else if (ev.key === Qt.Key_Tab || ev.key === Qt.Key_Backtab) {
                                    const len = Apps.categories.length;
                                    const dir = (ev.key === Qt.Key_Backtab || (ev.modifiers & Qt.ShiftModifier)) ? -1 : 1;
                                    root.activeCategoryIndex = (root.activeCategoryIndex + dir + len) % len;
                                    searchInput.text = "";
                                    root.focusedIndex = root.filteredApps.length > 0 ? 0 : -1;
                                    ev.accepted = true;
                                } else if (ev.key === Qt.Key_Down && count > 0) {
                                    const next = root.focusedIndex < 0 ? 0 : Math.min(count - 1, root.focusedIndex + root.gridCols);
                                    root.focusedIndex = next;
                                    appGrid.positionViewAtIndex(next, GridView.Contain);
                                    ev.accepted = true;
                                } else if (ev.key === Qt.Key_Up && count > 0) {
                                    const next = root.focusedIndex < 0 ? 0 : Math.max(0, root.focusedIndex - root.gridCols);
                                    root.focusedIndex = next;
                                    appGrid.positionViewAtIndex(next, GridView.Contain);
                                    ev.accepted = true;
                                } else if (ev.key === Qt.Key_Left || ev.key === Qt.Key_Right) {
                                    // Arrows always move through the apps (Spotlight-style); they never
                                    // move the text cursor, even with no results.
                                    if (count > 0) {
                                        const next = ev.key === Qt.Key_Left
                                            ? (root.focusedIndex <= 0 ? 0 : root.focusedIndex - 1)
                                            : (root.focusedIndex < 0 ? 0 : Math.min(count - 1, root.focusedIndex + 1));
                                        root.focusedIndex = next;
                                        appGrid.positionViewAtIndex(next, GridView.Contain);
                                    }
                                    ev.accepted = true;
                                }
                            }

                            Text {
                                anchors.fill: parent
                                verticalAlignment: Text.AlignVCenter
                                visible: searchInput.text.length === 0
                                text: "Filter applications…"
                                textFormat: Text.PlainText
                                color: Theme.color.textMuted
                                font: searchInput.font
                            }
                        }

                        RowLayout {
                            spacing: 6
                            Keycap { text: "META" }
                            Keycap { text: "ESC" }
                        }
                    }
                }

                // Category text tabs
                Item {
                    Layout.fillWidth: true
                    implicitHeight: tabRow.implicitHeight

                    Rectangle {
                        anchors {
                            left: parent.left
                            right: parent.right
                            bottom: parent.bottom
                        }
                        height: Theme.hairlineWidth
                        color: Theme.color.divider
                    }

                    Row {
                        id: tabRow
                        anchors {
                            left: parent.left
                            leftMargin: 4
                        }
                        spacing: Theme.component.launcher?.tabGap ?? 20

                        Repeater {
                            model: Apps.categories

                            Item {
                                id: tabItem
                                required property string modelData
                                required property int index
                                readonly property bool active: searchInput.text.trim().length === 0
                                    && root.activeCategoryIndex === index

                                implicitWidth: tabLabel.implicitWidth
                                implicitHeight: tabLabel.implicitHeight + 13

                                Text {
                                    id: tabLabel
                                    anchors.top: parent.top
                                    anchors.topMargin: 4
                                    text: tabItem.modelData
                                    textFormat: Text.PlainText
                                    color: tabItem.active
                                        ? Theme.color.text
                                        : (tabMouse.containsMouse ? Theme.color.textSecondary : Theme.color.textMuted)
                                    font.family: Theme.font.ui
                                    font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                                    lineHeight: 1.0
                                    renderType: Text.NativeRendering
                                }

                                Rectangle {
                                    visible: tabItem.active
                                    anchors {
                                        left: parent.left
                                        right: parent.right
                                        bottom: parent.bottom
                                    }
                                    height: Theme.component.launcher?.tabUnderlineHeight ?? 2
                                    radius: Theme.radius.pill ?? 999
                                    color: Theme.color.accent
                                }

                                MouseArea {
                                    id: tabMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        searchInput.text = "";
                                        root.activeCategoryIndex = tabItem.index;
                                        root.focusedIndex = root.filteredApps.length > 0 ? 0 : -1;
                                        searchInput.forceActiveFocus();
                                    }
                                }
                            }
                        }
                    }
                }

                // Plateless 6-column icon grid
                Item {
                    id: gridContainer
                    Layout.fillWidth: true
                    readonly property int rowsCount: Math.max(1, Math.min(root.maxGridRows, Math.ceil(root.filteredApps.length / root.gridCols)))
                    implicitHeight: rowsCount * root.gridCellHeight

                    Text {
                        anchors.centerIn: parent
                        visible: root.filteredApps.length === 0
                        text: "No matching applications"
                        textFormat: Text.PlainText
                        color: Theme.color.textMuted
                        font.family: Theme.font.ui
                        font.pixelSize: Theme.fontSizes.ui.body ?? 13
                    }

                    GridView {
                        id: appGrid
                        anchors.fill: parent
                        visible: root.filteredApps.length > 0
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        cellWidth: Math.floor(width / root.gridCols)
                        cellHeight: root.gridCellHeight
                        model: root.filteredApps

                        delegate: Item {
                            id: cellRoot
                            required property var modelData
                            required property int index
                            readonly property bool isFocused: root.focusedIndex === index
                            readonly property bool hovered: cellMouse.containsMouse

                            width: appGrid.cellWidth
                            height: appGrid.cellHeight

                            Rectangle {
                                anchors {
                                    fill: parent
                                    margins: (Theme.component.launcher?.gridGap ?? 4) / 2
                                }
                                radius: Theme.radius.tile ?? 12
                                color: (cellRoot.isFocused || cellRoot.hovered) ? Theme.color.hover : "transparent"

                                Behavior on color {
                                    ColorAnimation {
                                        duration: Theme.motion.instant ?? 80
                                    }
                                }

                                Column {
                                    anchors {
                                        top: parent.top
                                        topMargin: 12
                                        left: parent.left
                                        right: parent.right
                                        leftMargin: 6
                                        rightMargin: 6
                                    }
                                    spacing: 8

                                    IconImage {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        implicitSize: root.iconSize
                                        source: root.resolveAppIcon(cellRoot.modelData)
                                    }

                                    Text {
                                        width: parent.width
                                        horizontalAlignment: Text.AlignHCenter
                                        text: cellRoot.modelData?.name ?? ""
                                        textFormat: Text.PlainText
                                        color: cellRoot.isFocused ? Theme.color.text : Theme.color.textSecondary
                                        font.family: Theme.font.ui
                                        font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                                        elide: Text.ElideRight
                                        lineHeight: 1.15
                                        renderType: Text.NativeRendering
                                    }
                                }

                                Rectangle {
                                    visible: cellRoot.isFocused
                                    anchors {
                                        bottom: parent.bottom
                                        bottomMargin: 5
                                        horizontalCenter: parent.horizontalCenter
                                    }
                                    width: Theme.layout.dock?.focusPill?.[0] ?? 10
                                    height: Theme.layout.dock?.focusPill?.[1] ?? 3
                                    radius: Theme.radius.pill ?? 999
                                    color: Theme.color.accent
                                }

                                MouseArea {
                                    id: cellMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                                    onEntered: root.focusedIndex = cellRoot.index
                                    onClicked: ev => {
                                        if (ev.button === Qt.RightButton) {
                                            root.focusedIndex = cellRoot.index;
                                            const p = cellMouse.mapToItem(null, ev.x, ev.y);
                                            root.openTileMenu(cellRoot.modelData, p.x, p.y);
                                        } else {
                                            root.launchAt(cellRoot.index);
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Footer: user@host + count + icon-only power actions
                Item {
                    Layout.fillWidth: true
                    Layout.topMargin: 2
                    implicitHeight: footerRow.implicitHeight + 13

                    Rectangle {
                        anchors {
                            left: parent.left
                            right: parent.right
                            top: parent.top
                        }
                        height: Theme.hairlineWidth
                        color: Theme.color.divider
                    }

                    RowLayout {
                        id: footerRow
                        anchors {
                            left: parent.left
                            right: parent.right
                            bottom: parent.bottom
                            leftMargin: 4
                            rightMargin: 4
                        }
                        spacing: 8

                        LedDot {
                            active: true
                        }

                        Text {
                            Layout.fillWidth: true
                            text: `${root.userName.toUpperCase()}@${root.hostName.toUpperCase()} · ${root.filteredApps.length} APPS`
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

                        PowerActionsRow {
                            id: powerRow
                            onBeforeExecute: root.close()
                        }
                    }
                }
            }
        }
    }
}
