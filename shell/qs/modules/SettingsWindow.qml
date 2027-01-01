import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.services
import qs.components

Scope {
    id: root

    property bool shown: false
    property string pickerError: ""
    property string _pendingPage: ""
    property var _pickerExit: null
    property var _pickerText: null
    property string _pickerScreen: ""
    property bool _kdialogAvailable: false
    readonly property var metrics: Theme.component.settings ?? ({})

    function open(): void {
        ShellRegistry.closeOthers(root);
        if (shown) {
            if (windowLoader.item)
                windowLoader.item.minimized = false;
        } else {
            shown = true;
        }
    }

    function close(): void {
        if (windowLoader.item)
            windowLoader.item.requestLeave("close");
        else
            shown = false;
    }
    function toggle(): void {
        if (shown)
            close();
        else
            open();
    }

    // Opens the window on the page whose `id` or `name` matches `id`
    // case-insensitively; punctuation/space differences are ignored.
    function openPage(id: string): void {
        const target = String(id ?? "").trim().toLowerCase();
        if (!target)
            return;
        open();
        _pendingPage = target;
        _applyOpenPage();
    }

    function _applyOpenPage(): void {
        if (!_pendingPage || !windowLoader.item)
            return;
        const normalize = value => String(value ?? "").toLowerCase().replace(/[^a-z0-9]+/g, "");
        const wanted = normalize(_pendingPage);
        const pages = windowLoader.item.pages;
        let found = -1;
        if (wanted) {
            for (let i = 0; i < pages.length; ++i) {
                const page = pages[i];
                if (normalize(page.id) === wanted || normalize(page.name) === wanted
                        || (page.aliases ?? []).some(alias => normalize(alias) === wanted)) {
                    found = i;
                    break;
                }
            }
        }
        _pendingPage = "";
        if (found >= 0)
            windowLoader.item.requestLeave("select", found);
    }

    Component.onCompleted: ShellRegistry.settingsWindow = root
    Component.onDestruction: {
        if (ShellRegistry.settingsWindow === root)
            ShellRegistry.settingsWindow = null;
    }

    function chooseWallpaper(screenName) {
        if (picker.running)
            return;
        pickerError = "";
        if (!_kdialogAvailable) {
            pickerError = "kdialog is not installed.";
            return;
        }
        _pickerScreen = screenName || "";
        _pickerExit = null;
        _pickerText = null;
        picker.running = true;
    }

    function _finishPicker() {
        if (_pickerExit === null || _pickerText === null)
            return;
        const exit = _pickerExit;
        const text = _pickerText;
        _pickerExit = null;
        _pickerText = null;
        if (exit === 126 || exit === 127) {
            pickerError = "kdialog is not installed.";
            return;
        }
        if (exit !== 0)
            return;
        const path = text.replace(/\r?\n$/, "");
        if (path) {
            if (_pickerScreen)
                Wallpaper.setScreen(path, _pickerScreen);
            else
                Wallpaper.set(path);
        }
    }

    Process {
        id: kdialogProbe
        running: true
        command: ["sh", "-c", "command -v kdialog >/dev/null 2>&1"]
        onExited: code => root._kdialogAvailable = code === 0
    }

    Process {
        id: picker
        command: Apps.launchCommand(["kdialog", "--getopenfilename", Quickshell.env("HOME") + "/Pictures", "image/png image/jpeg image/webp"])
        stdout: StdioCollector {
            onStreamFinished: {
                root._pickerText = text;
                root._finishPicker();
            }
        }
        onExited: code => {
            root._pickerExit = code;
            root._finishPicker();
        }
    }

    Loader {
        id: windowLoader
        active: root.shown && Theme.ready
        onLoaded: root._applyOpenPage()
        sourceComponent: FloatingWindow {
            id: window

            title: "Settings"
            // FloatingWindow exposes no window-local app id in Quickshell 0.3.2.
            implicitWidth: root.metrics.width ?? 980
            implicitHeight: root.metrics.height ?? 680
            minimumSize: Qt.size(root.metrics.minWidth ?? 760, root.metrics.minHeight ?? 520)
            color: Theme.color.surface
            // The compositor has already closed the window here; bring it back to ask about a draft.
            onClosed: Qt.callLater(() => {
                if (dirtyOwner !== null)
                    visible = true;
                root.close();
            })

            property int selectedIndex: 0
            property bool leavePromptVisible: false
            onLeavePromptVisibleChanged: leavePromptVisible ? leaveDialog.open() : leaveDialog.close()
            property var dirtyOwner: null
            property var discardDraft: null
            property string requestedLeave: ""
            property int requestedIndex: -1
            readonly property var pages: [
                { id: "network", group: 0, name: "Network", icon: "wifi", note: "Manage wireless and wired connections.", keywords: "wifi ethernet internet", aliases: [], view: networkPage },
                { id: "sound", group: 0, name: "Sound", icon: "volume_up", note: "Manage audio devices and playback.", keywords: "audio volume microphone", aliases: [], view: soundPage },
                { id: "displays", group: 0, name: "Displays", icon: "monitor", note: "Arrange, scale and configure your displays.", keywords: "monitor screen primary resolution refresh rate scale vrr variable refresh", aliases: [], view: displaysPage },
                { id: "power", group: 0, name: "Power & lock", icon: "bolt", note: "Choose what happens when you step away.", keywords: "inactivity timeout dim lock screen off suspend battery lid", aliases: ["idle"], view: powerPage },
                { id: "keyboard", group: 1, name: "Keyboard", icon: "keyboard", note: "Adjust keyboard layouts and repeat behaviour.", keywords: "input repeat rate delay shortcut layout", aliases: ["input"], view: keyboardPage },
                { id: "pointer", group: 1, name: "Mouse & touchpad", icon: "mouse", note: "Adjust pointer devices, scrolling and touchpad behaviour.", keywords: "input mouse sensitivity wireless natural scroll touchpad tap click", aliases: [], view: pointerPage },
                { id: "shortcuts", group: 1, name: "Shortcuts", icon: "keyboard_keys", note: "Rebind, unbind or reset desktop shortcuts.", keywords: "keybinds hotkeys keys rebind unbind reset", aliases: [], view: shortcutsPage },
                { id: "appearance", group: 2, name: "Appearance", icon: "contrast", note: "Choose colours, visual style, fonts and icons.", keywords: "theme scheme dark light slate gray grey paper glass accent colour color custom style dots segmented level typography font icons symbols", aliases: [], view: appearancePage },
                { id: "wallpaper", group: 2, name: "Wallpaper", icon: "wallpaper", note: "Use one wallpaper everywhere or pick an image per display.", keywords: "background image picture screen monitor per-screen", aliases: [], view: wallpaperPage },
                { id: "panels", group: 2, name: "Panels & dock", icon: "toolbar", note: "Arrange the top islands and their items, and choose where the dock appears.", keywords: "top islands bar left centre right order screen drag hide undo launcher active app cpu gpu ram network ai usage clock date weather wifi bluetooth volume battery tray notifications dock media pill", aliases: ["islands", "top islands", "dock", "bar"], view: panelsPage },
                { id: "workspaces", group: 2, name: "Workspaces", icon: "view_carousel", note: "Turn workspaces on or off and choose where apps open.", keywords: "virtual desktops indicator app rules window class", aliases: [], view: workspacesPage },
                { id: "widgets", group: 2, name: "Widgets", icon: "widgets", note: "Add, resize and arrange desktop widgets on each screen.", keywords: "desktop widgets edit layout clock weather agenda media focus ai usage system monitor sysmonitor", aliases: [], view: widgetsPage },
                { id: "notifications", group: 2, name: "Notifications", icon: "notifications", note: "Choose how notifications appear.", keywords: "quiet schedule apps banners history sound critical", aliases: [], view: notificationsPage },
                { id: "accessibility", group: 2, name: "Accessibility", icon: "accessibility_new", note: "Adjust text size, motion and cursor preferences.", keywords: "text scale reduced motion contrast cursor", aliases: [], view: accessibilityPage },
                { id: "defaultapps", group: 3, name: "Default apps", icon: "open_in_new", note: "Choose the applications used for common tasks.", keywords: "browser files terminal mail pdf images video audio", aliases: [], view: defaultAppsPage },
                { id: "calendar", group: 3, name: "Calendar", icon: "calendar_today", note: "Choose which calendars appear and when they refresh.", keywords: "events sources category colour color class school holiday personal due refresh interval", aliases: [], view: calendarPage },
                { id: "weather", group: 3, name: "Weather", icon: "partly_cloudy_day", note: "Set the location used for your forecast.", keywords: "city latitude longitude region open-meteo forecast refresh", aliases: [], view: weatherPage },
                { id: "usage", group: 3, name: "AI usage", icon: "token", note: "Choose services, refresh interval and low-usage alerts.", keywords: "claude codex gemini antigravity quota limit refresh interval warn critical threshold", aliases: [], view: usagePage },
                { id: "datetime", group: 4, name: "Date & time", icon: "schedule", note: "Manage time display, world clocks and focus defaults.", keywords: "clock time timezone world clock iana city pomodoro focus work break timer alarm", aliases: ["clock"], view: dateTimePage },
                { id: "about", group: 4, name: "About", icon: "info", note: "System details and desktop maintenance.", keywords: "advanced config folder settings.json reload shell reset defaults maintenance", aliases: ["advanced"], view: aboutPage }
            ]

            function registerDirtyDraft(owner, discard) {
                dirtyOwner = owner;
                discardDraft = discard;
            }
            function clearDirtyDraft(owner) {
                if (dirtyOwner === owner) {
                    dirtyOwner = null;
                    discardDraft = null;
                }
            }
            function requestLeave(action, index) {
                if (dirtyOwner !== null) {
                    requestedLeave = action;
                    requestedIndex = index ?? -1;
                    leavePromptVisible = true;
                    return;
                }
                performLeave(action, index ?? -1);
            }
            function performLeave(action, index) {
                if (action === "select" && index >= 0)
                    selectedIndex = index;
                else if (action === "close")
                    root.shown = false;
            }
            function discardAndLeave() {
                leavePromptVisible = false;
                if (typeof discardDraft === "function")
                    discardDraft();
                dirtyOwner = null;
                discardDraft = null;
                performLeave(requestedLeave, requestedIndex);
                requestedLeave = "";
                requestedIndex = -1;
            }
            readonly property var selectedPage: pages[selectedIndex]

            Connections {
                target: SettingsSystem
                function onConfirmingChanged() {
                    if (SettingsSystem.confirming && window.selectedPage.view === displaysPage)
                        pane.contentY = pane.originY;
                }
            }

            RowLayout {
                anchors.fill: parent
                spacing: 0

                Rectangle {
                    Layout.fillHeight: true
                    Layout.preferredWidth: root.metrics.sidebarWidth ?? 232
                    color: Theme.c(root.metrics.sectionFill)

                    Rectangle {
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        anchors.right: parent.right
                        width: Theme.hairlineWidth
                        color: Theme.color.hairline
                    }

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.leftMargin: root.metrics.sidebarPadX ?? 12
                        anchors.rightMargin: anchors.leftMargin
                        anchors.topMargin: root.metrics.sidebarPadY ?? 16
                        anchors.bottomMargin: root.metrics.sidebarPadY ?? 16
                        spacing: root.metrics.sidebarPadY ?? 16

                        SettingsField {
                            id: search
                            Layout.fillWidth: true
                            iconName: "search"
                            fieldName: "Search settings"
                            placeholderText: "Search"
                            clearable: true
                        }

                        Flickable {
                            id: sidebarScroll
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            contentWidth: width
                            contentHeight: navigation.implicitHeight
                            boundsBehavior: Flickable.StopAtBounds
                            clip: true

                            Column {
                                id: navigation
                                width: parent.width
                                spacing: root.metrics.navGroupGap ?? 8
                                readonly property var matches: {
                                    const query = search.text.trim().toLowerCase();
                                    const groups = [];
                                    for (let i = 0; i < window.pages.length; ++i) {
                                        const page = window.pages[i];
                                        const haystack = (page.name + " " + (page.note ?? "") + " " + (page.keywords ?? "")).toLowerCase();
                                        if (query && !haystack.includes(query))
                                            continue;
                                        if (!groups.length || groups[groups.length - 1].id !== page.group)
                                            groups.push({ id: page.group, indices: [] });
                                        groups[groups.length - 1].indices.push(i);
                                    }
                                    return groups;
                                }

                                ColumnLayout {
                                    width: navigation.width
                                    visible: navigation.matches.length === 0
                                    spacing: root.metrics.controlGap ?? 8

                                    Item { Layout.preferredHeight: root.metrics.navGap ?? 4 }

                                    Icon {
                                        Layout.alignment: Qt.AlignHCenter
                                        name: "search_off"
                                        size: root.metrics.emptyIconSize ?? 24
                                        color: Theme.color.textMuted
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        horizontalAlignment: Text.AlignHCenter
                                        text: "No matching settings"
                                        textFormat: Text.PlainText
                                        wrapMode: Text.Wrap
                                        color: Theme.color.textSecondary
                                        font.family: Theme.font.ui
                                        font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                                    }
                                }

                                Repeater {
                                    model: navigation.matches
                                    delegate: Column {
                                        id: navGroup
                                        required property var modelData
                                        required property int index
                                        width: navigation.width
                                        spacing: root.metrics.navGroupGap ?? 8

                                        HDivider {
                                            width: parent.width
                                            height: implicitHeight
                                            visible: navGroup.index > 0
                                            color: Theme.color.hairline
                                        }

                                        Column {
                                            width: parent.width
                                            spacing: root.metrics.navItemGap ?? 2

                                            Repeater {
                                                model: navGroup.modelData.indices
                                                delegate: SettingsNavItem {
                                                    required property int modelData
                                                    height: root.metrics.navRowHeight ?? 28
                                                    width: navGroup.width
                                                    text: window.pages[modelData].name
                                                    iconName: window.pages[modelData].icon
                                                    selected: window.selectedIndex === modelData
                                                    onClicked: window.requestLeave("select", modelData)
                                                    onActiveFocusChanged: {
                                                        if (!activeFocus)
                                                            return;
                                                        const rowTop = mapToItem(sidebarScroll.contentItem, 0, 0).y;
                                                        if (rowTop < sidebarScroll.contentY)
                                                            sidebarScroll.contentY = rowTop;
                                                        else if (rowTop + height > sidebarScroll.contentY + sidebarScroll.height)
                                                            sidebarScroll.contentY = rowTop + height - sidebarScroll.height;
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

                Flickable {
                    id: pane
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    contentWidth: width
                    contentHeight: contents.implicitHeight + contents.y + (root.metrics.paneGutter ?? 24)
                    boundsBehavior: Flickable.StopAtBounds
                    clip: true

                    Controls.ScrollBar.vertical: Controls.ScrollBar {
                        id: paneBar
                        policy: Controls.ScrollBar.AsNeeded
                        visible: size < 0.999
                        hoverEnabled: true
                        contentItem: Rectangle {
                            implicitWidth: root.metrics.scrollBarWidth ?? 4
                            radius: Theme.radius.pill ?? 999
                            color: Theme.color.textMuted
                            opacity: paneBar.active || paneBar.hovered ? (root.metrics.scrollBarOpacity ?? 0.55) : 0
                            Behavior on opacity { NumberAnimation { duration: Theme.motion.quick ?? 140 } }
                        }
                        background: null
                    }

                    ColumnLayout {
                        id: contents
                        x: root.metrics.paneGutter ?? 24
                        y: root.metrics.panePadTop ?? 20
                        width: pane.width - 2 * x
                        spacing: root.metrics.headingGap ?? 20

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: root.metrics.subtitleGap ?? 4

                            Text {
                                id: pageTitle
                                readonly property real titleSize: Theme.fontSizes.ui.pageTitle ?? 22
                                Layout.fillWidth: true
                                text: window.selectedPage.name
                                textFormat: Text.PlainText
                                color: Theme.color.text
                                font.family: Theme.font.hero
                                font.pixelSize: titleSize
                                font.weight: Font.Medium
                                font.letterSpacing: titleSize * (Theme.tracking.tight ?? -0.02)
                                Accessible.role: Accessible.Heading
                            }

                            Text {
                                Layout.fillWidth: true
                                text: window.selectedPage.note
                                textFormat: Text.PlainText
                                wrapMode: Text.Wrap
                                color: Theme.color.textSecondary
                                font.family: Theme.font.ui
                                font.pixelSize: Theme.fontSizes.ui.body ?? 13
                            }
                        }

                        SettingsError { message: Settings.loadError || Settings.saveError }

                        Loader {
                            Layout.fillWidth: true
                            sourceComponent: window.selectedPage.view
                            onLoaded: pane.contentY = pane.originY
                        }
                    }
                }
            }

            Controls.Dialog {
                id: leaveDialog
                parent: window.contentItem
                anchors.centerIn: parent
                modal: true
                padding: root.metrics.sidebarPadY ?? 16
                background: Rectangle {
                    radius: Theme.radius.panel ?? 14
                    color: Theme.t.color?.tile ?? "transparent"
                    border.width: Theme.hairlineWidth
                    border.color: Theme.color.hairlineFocus
                }
                onOpened: keepEditing.forceActiveFocus()
                onClosed: window.leavePromptVisible = false // also by Escape or a click outside
                contentItem: ColumnLayout {
                    spacing: root.metrics.sidebarPadY ?? 16

                    Text {
                        text: "Leave without saving your changes?"
                        textFormat: Text.PlainText
                        color: Theme.color.text
                        font.family: Theme.font.ui
                        font.pixelSize: Theme.fontSizes.ui.body ?? 13
                    }

                    RowLayout {
                        Layout.alignment: Qt.AlignRight
                        spacing: root.metrics.controlGap ?? 8

                        SettingsAction {
                            id: keepEditing
                            text: "Keep editing"
                            onClicked: window.leavePromptVisible = false
                        }
                        SettingsAction {
                            text: "Discard"
                            danger: true
                            onClicked: window.discardAndLeave()
                        }
                    }
                }
            }

            Component { id: networkPage; SettingsNetworkPage { guard: window } }
            Component { id: soundPage; SettingsSoundPage {} }
            Component { id: notificationsPage; SettingsNotificationsPage {} }
            Component { id: defaultAppsPage; SettingsDefaultAppsPage {} }
            Component { id: accessibilityPage; SettingsAccessibilityPage {} }
            Component { id: panelsPage; SettingsPanelsPage {} }
            Component { id: workspacesPage; SettingsWorkspacesPage {} }
            Component { id: widgetsPage; SettingsWidgetsPage {} }
            Component { id: appearancePage; SettingsAppearancePage { guard: window } }
            Component { id: wallpaperPage; SettingsWallpaperPage {
                pickerRunning: picker.running
                onChooseImage: screenName => root.chooseWallpaper(screenName)
            } }
            Component { id: weatherPage; SettingsWeatherPage {} }
            Component { id: dateTimePage; SettingsDateTimePage {} }
            Component { id: usagePage; SettingsUsagePage {} }
            Component { id: calendarPage; SettingsCalendarPage {} }
            Component { id: keyboardPage; SettingsKeyboardPage {} }
            Component { id: pointerPage; SettingsPointerPage {} }
            Component { id: displaysPage; SettingsDisplaysPage { guard: window } }
            Component { id: powerPage; SettingsPowerPage {} }
            Component { id: shortcutsPage; SettingsShortcutsPage { targetWindow: window } }
            Component { id: aboutPage; SettingsAboutPage {} }
        }
    }
}
