import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Widgets
import Quickshell.Services.Mpris
import qs.services
import qs.components

// Floating Media Pill anchored to the right of the Dock + lazy 360 px Media Popup,
// matching mockup 13-media.html. Both hide automatically when no MPRIS player exists.
Scope {
    id: root

    required property Dock dock
    readonly property ShellScreen screen: dock.screen

    property bool shown: false
    property bool userHidden: false

    readonly property string screenName: root.screen?.name ?? ""
    readonly property real screenW: root.screen?.width ?? 2560
    readonly property real screenH: root.screen?.height ?? 1440
    readonly property real dpr: Math.max(1, root.screen?.devicePixelRatio ?? 1)
    readonly property real dockBottomGap: screenH <= 1080
        ? (Theme.layout.dock?.bottomGapLaptop ?? 8)
        : (Theme.layout.dock?.bottomGap ?? 12)
    readonly property real mediaGap: Theme.layout.dock?.mediaGap ?? 8
    readonly property real pillHeight: Theme.component.media?.pillHeight ?? 56
    readonly property real pillArtSize: Theme.component.media?.pillArtSize ?? 42
    readonly property real popupArtSize: Theme.component.media?.popupArtSize ?? 88
    readonly property real popupWidth: Theme.component.media?.popupWidth ?? 360
    readonly property real playBtnSize: Theme.component.media?.playBtnSize ?? 38
    readonly property real transportBtnSize: Theme.component.media?.transportBtnSize ?? 28
    readonly property real metaMaxWidth: Theme.component.media?.metaMaxWidth ?? 152
    readonly property real gapAbovePill: Theme.component.media?.gapAbovePill ?? 10
    readonly property real pillPadLeft: Theme.component.media?.pillPadLeft ?? 6
    readonly property real pillPadRight: Theme.component.media?.pillPadRight ?? 12
    readonly property real pillGap: Theme.component.media?.pillGap ?? 10
    readonly property real pillFullMinWidth: Theme.component.media?.pillFullMinWidth ?? 280
    readonly property real pillProgressInsetX: Theme.component.media?.pillProgressInsetX ?? 14
    readonly property real pillProgressBottomMargin: Theme.component.media?.pillProgressBottomMargin ?? 2
    readonly property real pillHideExtraY: Theme.component.media?.pillHideExtraY ?? 4
    readonly property int artDecodeSize: Math.max(1, Math.round(Math.max(pillArtSize, popupArtSize) * dpr))
    readonly property real sideGap: Theme.layout.island?.sideGap ?? 12
    readonly property int shadowBlur: Theme.elevation.popupShadow?.blur ?? 24
    readonly property int shadowOffsetY: Theme.elevation.popupShadow?.y ?? 8
    readonly property bool screenFullscreen: screenName.length > 0 && Windows.fullscreenScreens.includes(screenName)
    readonly property bool placementAvailable: dock.placementAvailable
    readonly property bool mediaPillEnabled: placementAvailable && Settings.widgetEnabled("mediaPill")
    readonly property bool dockShown: !dock.dockEnabled || dock.dockShown
    readonly property bool pillHovered: pillBodyMouse.containsMouse || pillCtrlHover.hovered
    readonly property real pillTargetX: Math.round(dock.dockEnabled ? dock.restRightX + mediaGap : sideGap)
    readonly property real availableRightWidth: Math.max(0, screenW - sideGap - pillTargetX)
    readonly property real compactPillWidth: pillHeight
    readonly property bool pillFits: availableRightWidth >= compactPillWidth
    readonly property bool pillCompact: pillFits && availableRightWidth < pillFullMinWidth
    readonly property real fullChromeWidth: pillPadLeft + pillPadRight + pillArtSize
        + (9 * (Theme.dots.specs?.bar?.pitch ?? 4) - 2)
        + (transportBtnSize * 3 + 4)
        + pillGap * 3
    readonly property real effectiveMetaMaxWidth: Math.max(40, Math.min(metaMaxWidth, availableRightWidth - fullChromeWidth))
    readonly property bool pillShown: mediaPillEnabled && Media.hasPlayer && !root.userHidden && !screenFullscreen && pillFits && (dockShown || shown || pillHovered)

    function open() {
        if (!placementAvailable || !Media.hasPlayer)
            return;
        userHidden = false;
        shown = true;
    }

    function close() {
        shown = false;
    }

    function toggle() {
        if (shown)
            close();
        else
            open();
    }

    function _buildPillMenuItems() {
        if (!Media.hasPlayer)
            return [];
        const menuItems = [];
        const plist = Media.players ?? [];
        for (let i = 0; i < plist.length; i++) {
            const pl = plist[i];
            if (!pl)
                continue;
            const targetDbus = pl.dbusName ?? "";
            menuItems.push({
                label: Media.playerLabel(pl),
                active: pl === Media.activePlayer,
                action: () => {
                    const live = (Media.players ?? []).find(p => p && p.dbusName === targetDbus);
                    if (live)
                        Media.selectPlayer(live);
                }
            });
        }
        if (menuItems.length > 0)
            menuItems.push({ type: "separator" });
        menuItems.push({
            label: "Hide Media Pill",
            icon: "visibility_off",
            action: () => {
                if (!Media.hasPlayer)
                    return;
                root.userHidden = true;
                root.close();
            }
        });
        return menuItems;
    }

    function _syncPillMenu() {
        if (!ShellRegistry.contextMenu?.shown || ShellRegistry.contextMenu.owner !== "media-pill")
            return;
        if (!Media.hasPlayer) {
            ShellRegistry.contextMenu.close();
            return;
        }
        ShellRegistry.contextMenu.updateItems(_buildPillMenuItems(), "MEDIA", "");
    }

    function openPillMenu(localX, localY) {
        if (!Media.hasPlayer || !ShellRegistry.contextMenu)
            return;
        const menuItems = _buildPillMenuItems();
        if (menuItems.length === 0)
            return;
        const sx = pillWin.margins.left + localX;
        const sy = root.screenH - pillWin.height + localY;
        ShellRegistry.contextMenu.openAt(root.screen, sx, sy, menuItems, "MEDIA", "", { owner: "media-pill" });
    }

    function _syncMediaTracking() {
        Media.trackPosition = Media.hasPlayer && (pillShown || shown);
        dock.mediaPopupOpen = shown;
    }

    function eqHeight(col, phase, isPlaying) {
        const base = [2, 4, 3, 5, 4, 2, 5, 3, 2];
        if (!isPlaying)
            return Math.min(2, base[col] ?? 2);
        return ((base[col] + phase + col) % 5) + 1;
    }

    onShownChanged: {
        _syncMediaTracking();
        if (shown)
            Qt.callLater(() => popupKeyScope.forceActiveFocus());
    }
    onPillShownChanged: _syncMediaTracking()
    onPlacementAvailableChanged: if (!placementAvailable) close()

    Connections {
        target: Media
        function onHasPlayerChanged() {
            if (!Media.hasPlayer) {
                root.userHidden = false;
                if (root.shown)
                    root.close();
            }
            root._syncMediaTracking();
            root._syncPillMenu();
        }
        function onPlayersChanged() {
            root._syncPillMenu();
        }
        function onActivePlayerChanged() {
            root._syncPillMenu();
        }
    }

    Component.onCompleted: {
        ShellRegistry.mediaPopup = root;
        _syncMediaTracking();
    }

    Component.onDestruction: {
        Media.trackPosition = false;
        if (dock)
            dock.mediaPopupOpen = false;
        if (ShellRegistry.mediaPopup === root)
            ShellRegistry.mediaPopup = null;
    }

    // Pill PanelWindow (beside the Dock)
    PanelWindow {
        id: pillWin
        screen: root.screen
        visible: root.mediaPillEnabled && Media.hasPlayer && !root.screenFullscreen && root.pillFits && (root.pillShown || pill.showProgress > 0.01)
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.namespace: "uling-dots-popup-media-pill"
        WlrLayershell.layer: WlrLayer.Top
        anchors {
            bottom: true
            left: true
        }
        margins.bottom: 0
        margins.left: root.pillTargetX
        implicitWidth: Math.ceil(pill.implicitWidth)
        implicitHeight: Math.ceil(root.pillHeight + root.dockBottomGap)

        Region { id: pillEmptyMask }
        Region { id: pillMask; item: stationaryPillBox }
        mask: (root.pillShown && root.pillFits) ? pillMask : pillEmptyMask

        Item {
            id: stationaryPillBox
            x: 0
            y: 0
            width: pill.width
            height: root.pillHeight
        }

        Rectangle {
            id: pill
            property real showProgress: root.pillShown ? 1 : 0
            readonly property bool expandedOrHover: root.pillHovered || root.shown

            x: 0
            y: 0
            opacity: showProgress
            implicitHeight: root.pillHeight
            height: root.pillHeight
            implicitWidth: root.pillCompact
                ? root.compactPillWidth
                : Math.min(root.availableRightWidth, pillRow.implicitWidth + root.pillPadLeft + root.pillPadRight)
            radius: Theme.radius.outer ?? 20
            color: expandedOrHover ? Theme.color.tile : Theme.color.surfaceShell
            border.width: Theme.hairlineWidth
            border.color: expandedOrHover ? Theme.color.hairlineFocus : Theme.color.hairline
            clip: true

            transform: Translate {
                y: Math.round((1 - pill.showProgress) * (pillWin.height + root.pillHideExtraY))
            }

            Behavior on showProgress {
                NumberAnimation {
                    duration: root.pillShown
                        ? (Theme.motion.standard ?? 190)
                        : (Theme.motion.dockExit ?? 160)
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Theme.curve(root.pillShown ? "enter" : "exit")
                }
            }

            Behavior on color {
                ColorAnimation {
                    duration: Theme.motion.instant ?? 80
                }
            }

            Behavior on border.color {
                ColorAnimation {
                    duration: Theme.motion.instant ?? 80
                }
            }

            HoverHandler {
                id: pillCtrlHover
            }

            // Click anywhere on pill body to open popup; right-click opens player/hide menu
            MouseArea {
                id: pillBodyMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onClicked: ev => {
                    if (ev.button === Qt.RightButton)
                        root.openPillMenu(ev.x, ev.y);
                    else
                        ShellRegistry.toggleOnly(root);
                }
            }

            RowLayout {
                id: pillRow
                anchors {
                    left: parent.left
                    verticalCenter: parent.verticalCenter
                    leftMargin: root.pillCompact ? Math.round((root.pillHeight - root.pillArtSize) / 2) : root.pillPadLeft
                    rightMargin: root.pillCompact ? Math.round((root.pillHeight - root.pillArtSize) / 2) : root.pillPadRight
                }
                spacing: root.pillCompact ? 0 : root.pillGap

                // Cover art 42x42 rounded
                Item {
                    width: root.pillArtSize
                    height: root.pillArtSize

                    Rectangle {
                        anchors.fill: parent
                        radius: Theme.radius.tile ?? 12
                        color: Theme.color.well
                        border.width: Theme.hairlineWidth
                        border.color: Theme.color.hairline

                        Icon {
                            anchors.centerIn: parent
                            visible: pillArtImg.status !== Image.Ready
                            name: "music_note"
                            size: Theme.iconSizes.control ?? 20
                            color: Theme.color.textSecondary
                        }
                    }

                    Image {
                        id: pillArtImg
                        anchors.fill: parent
                        source: pillWin.visible ? Media.artUrl : ""
                        sourceSize: Qt.size(root.artDecodeSize, root.artDecodeSize)
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        smooth: true
                        mipmap: true
                        visible: false
                    }

                    Rectangle {
                        id: pillArtMask
                        anchors.fill: parent
                        radius: Theme.radius.tile ?? 12
                        visible: false
                        layer.enabled: true
                    }

                    MultiEffect {
                        anchors.fill: parent
                        visible: pillArtImg.status === Image.Ready
                        source: pillArtImg
                        maskEnabled: true
                        maskSource: pillArtMask
                    }
                }

                // 9x5 live Dot EQ
                DotGrid {
                    visible: !root.pillCompact
                    cols: 9
                    rows: 5
                    pitch: Theme.dots.specs?.bar?.pitch ?? 4
                    dotSize: Theme.dots.specs?.bar?.size ?? 2
                    round: false
                    revision: Media.eqPhase + (Media.isPlaying ? 100 : 0)
                    lit: (x, y) => {
                        const h = root.eqHeight(x, Media.eqPhase, Media.isPlaying);
                        const thr = 5 - h;
                        if (y === thr)
                            return 2;
                        return y > thr ? 1 : 0;
                    }
                }

                // Title & artist · time
                ColumnLayout {
                    visible: !root.pillCompact
                    Layout.maximumWidth: root.effectiveMetaMaxWidth
                    spacing: 3

                    Text {
                        Layout.fillWidth: true
                        text: Media.title
                        textFormat: Text.PlainText
                        color: Theme.color.text
                        font.family: Theme.font.ui
                        font.pixelSize: Theme.fontSizes.ui.body ?? 13
                        elide: Text.ElideRight
                        lineHeight: 1.1
                        renderType: Text.NativeRendering
                    }

                    Text {
                        Layout.fillWidth: true
                        text: {
                            const parts = [];
                            if (Media.artist)
                                parts.push(Media.artist);
                            if (Media.lengthSec > 0)
                                parts.push(`${Media.formatTime(Media.positionSec)} / ${Media.formatTime(Media.lengthSec)}`);
                            return parts.length ? parts.join(" · ") : Media.identity;
                        }
                        textFormat: Text.PlainText
                        color: Theme.color.textSecondary
                        font.family: Theme.font.mono
                        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                        font.features: ({ "tnum": 1 })
                        elide: Text.ElideRight
                        lineHeight: 1.1
                        renderType: Text.NativeRendering
                    }
                }

                // Inline prev / play-pause / next
                RowLayout {
                    visible: !root.pillCompact
                    spacing: 2

                    Repeater {
                        model: [
                            { id: "prev", icon: "skip_previous", sz: 18, enabled: Media.canGoPrevious },
                            { id: "play", icon: Media.isPlaying ? "pause" : "play_arrow", sz: 20, enabled: Media.canTogglePlaying },
                            { id: "next", icon: "skip_next", sz: 18, enabled: Media.canGoNext }
                        ]

                        Rectangle {
                            id: miniBtn
                            required property var modelData
                            readonly property bool hovered: miniBtnMouse.containsMouse

                            width: root.transportBtnSize
                            height: root.transportBtnSize
                            radius: Theme.radius.control ?? 8
                            opacity: modelData.enabled ? 1.0 : 0.4
                            color: (hovered && modelData.enabled) ? Theme.color.hover : "transparent"

                            Behavior on color {
                                ColorAnimation {
                                    duration: Theme.motion.instant ?? 80
                                }
                            }

                            Icon {
                                anchors.centerIn: parent
                                name: miniBtn.modelData.icon
                                size: miniBtn.modelData.sz
                                fill: 1
                                color: (miniBtn.modelData.id === "play" || miniBtn.hovered)
                                    ? Theme.color.text
                                    : Theme.color.textSecondary
                            }

                            MouseArea {
                                id: miniBtnMouse
                                anchors.fill: parent
                                enabled: miniBtn.modelData.enabled
                                hoverEnabled: true
                                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onClicked: {
                                    if (miniBtn.modelData.id === "prev")
                                        Media.previous();
                                    else if (miniBtn.modelData.id === "play")
                                        Media.togglePlaying();
                                    else
                                        Media.next();
                                }
                            }
                        }
                    }
                }
            }

            // Bottom progress dot line across pill
            DotGrid {
                visible: !root.pillCompact && Media.lengthSec > 0
                anchors {
                    bottom: parent.bottom
                    bottomMargin: root.pillProgressBottomMargin
                    horizontalCenter: parent.horizontalCenter
                }
                readonly property int totalCols: Math.max(20, Math.floor((pill.width - root.pillProgressInsetX * 2 - 2) / (Theme.dots.specs?.bar?.pitch ?? 4)) + 1)
                readonly property int litCols: Math.max(0, Math.min(totalCols, Math.round(Media.progress * totalCols)))
                cols: totalCols
                rows: 1
                pitch: Theme.dots.specs?.bar?.pitch ?? 4
                dotSize: Theme.dots.specs?.bar?.size ?? 2
                round: false
                revision: litCols + totalCols * 1000
                lit: (x, y) => {
                    if (x >= litCols)
                        return 0;
                    return x === litCols - 1 ? 2 : 1;
                }
            }
        }
    }

    // Full Media Popup anchored above the Media Pill
    PanelWindow {
        id: popupWin
        screen: root.screen
        visible: root.shown && Media.hasPlayer
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.namespace: "uling-dots-popup-media"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: popupWin.visible ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        anchors {
            bottom: true
            left: true
        }
        margins.bottom: Math.round(root.dockBottomGap + root.pillHeight + root.gapAbovePill) - root.shadowBlur
        margins.left: {
            const centerOnPill = root.pillTargetX + pill.width / 2 - root.popupWidth / 2;
            const minX = root.sideGap;
            const maxX = Math.max(minX, root.screenW - root.sideGap - root.popupWidth);
            return Math.round(Math.max(minX, Math.min(maxX, centerOnPill))) - root.shadowBlur;
        }
        implicitWidth: Math.ceil(root.popupWidth + root.shadowBlur * 2)
        implicitHeight: Math.ceil(popupCard.height + root.shadowBlur * 2 + root.shadowOffsetY)

        Region { id: popupEmptyMask }
        Region { id: popupMask; item: popupCard }
        mask: popupWin.visible ? popupMask : popupEmptyMask

        HyprlandFocusGrab {
            id: popupGrab
            active: popupWin.visible && !Capture.active
            windows: [popupWin]
            onCleared: {
                if (root.shown)
                    root.close();
            }
        }

        Item {
            id: popupKeyScope
            anchors.fill: parent
            focus: popupWin.visible
            Keys.onEscapePressed: root.close()

            RectangularShadow {
                anchors.fill: popupCard
                offset: Qt.vector2d(0, root.shadowOffsetY)
                blur: root.shadowBlur
                radius: popupCard.radius
                color: Theme.popupShadowColor
            }

            Rectangle {
                id: popupCard
                x: root.shadowBlur
                y: root.shadowBlur
                width: root.popupWidth
                height: popupLoader.item ? Math.ceil(popupLoader.item.desiredHeight) : 1
                radius: Theme.radius.outer ?? 20
                color: Theme.color.surface
                border.width: Theme.hairlineWidth
                border.color: Theme.color.hairline
                clip: true

                Loader {
                    id: popupLoader
                    anchors.fill: parent
                    active: popupWin.visible
                    sourceComponent: mediaPopupContent
                }
            }
        }
    }

    Component {
        id: mediaPopupContent

        Item {
            readonly property real desiredHeight: popCol.implicitHeight + 24

            ColumnLayout {
                id: popCol
                anchors {
                    fill: parent
                    margins: 12
                }
                spacing: 12

            // Top row: Player identity + current Output chip
            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 2
                Layout.rightMargin: 2
                spacing: 8

                IconImage {
                    visible: Media.playerIconSource.length > 0
                    implicitSize: Theme.iconSizes.menu ?? 16
                    source: Media.playerIconSource
                }

                Icon {
                    visible: Media.playerIconSource.length === 0
                    name: "music_note"
                    size: Theme.iconSizes.menu ?? 16
                    color: Theme.color.textSecondary
                }

                Text {
                    Layout.fillWidth: true
                    text: Media.identity.toUpperCase()
                    textFormat: Text.PlainText
                    color: Theme.color.textSecondary
                    font.family: Theme.font.mono
                    font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                    font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                    elide: Text.ElideRight
                    lineHeight: 1.0
                    renderType: Text.NativeRendering
                }

                Rectangle {
                    implicitHeight: Theme.component.controlCenter?.chipHeight ?? 20
                    implicitWidth: Math.min(180, outChipRow.implicitWidth + 16)
                    radius: Theme.radius.control ?? 8
                    color: Theme.color.tile
                    border.width: Theme.hairlineWidth
                    border.color: Theme.color.hairline

                    RowLayout {
                        id: outChipRow
                        anchors {
                            fill: parent
                            leftMargin: 8
                            rightMargin: 6
                        }
                        spacing: 4

                        Icon {
                            name: Audio.nodeIcon(Audio.sink)
                            size: 14
                            color: Theme.color.textSecondary
                        }

                        Text {
                            Layout.fillWidth: true
                            text: Audio.nodeLabel(Audio.sink)
                            textFormat: Text.PlainText
                            color: Theme.color.textSecondary
                            font.family: Theme.font.mono
                            font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                            elide: Text.ElideRight
                            lineHeight: 1.0
                            renderType: Text.NativeRendering
                        }
                    }
                }
            }

            HDivider {}

            // Hero: 88x88 cover art + title/artist/album + EQ
            RowLayout {
                Layout.fillWidth: true
                spacing: 14

                Item {
                    width: root.popupArtSize
                    height: root.popupArtSize

                    Rectangle {
                        anchors.fill: parent
                        radius: Theme.radius.tile ?? 12
                        color: Theme.color.well
                        border.width: Theme.hairlineWidth
                        border.color: Theme.color.hairline

                        Icon {
                            anchors.centerIn: parent
                            visible: popArtImg.status !== Image.Ready
                            name: "album"
                            size: 32
                            color: Theme.color.textMuted
                        }
                    }

                    Image {
                        id: popArtImg
                        anchors.fill: parent
                        source: popupWin.visible ? Media.artUrl : ""
                        sourceSize: Qt.size(root.artDecodeSize, root.artDecodeSize)
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        smooth: true
                        mipmap: true
                        visible: false
                    }

                    Rectangle {
                        id: popArtMask
                        anchors.fill: parent
                        radius: Theme.radius.tile ?? 12
                        visible: false
                        layer.enabled: true
                    }

                    MultiEffect {
                        anchors.fill: parent
                        visible: popArtImg.status === Image.Ready
                        source: popArtImg
                        maskEnabled: true
                        maskSource: popArtMask
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 5

                    Text {
                        Layout.fillWidth: true
                        text: Media.title
                        textFormat: Text.PlainText
                        color: Theme.color.text
                        font.family: Theme.font.ui
                        font.pixelSize: Theme.fontSizes.ui.title ?? 15
                        elide: Text.ElideRight
                        lineHeight: 1.2
                        renderType: Text.NativeRendering
                    }

                    Text {
                        Layout.fillWidth: true
                        visible: text.length > 0
                        text: {
                            const parts = [];
                            if (Media.artist)
                                parts.push(Media.artist);
                            if (Media.album)
                                parts.push(Media.album);
                            return parts.join(" · ");
                        }
                        textFormat: Text.PlainText
                        color: Theme.color.textSecondary
                        font.family: Theme.font.ui
                        font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                        elide: Text.ElideRight
                        lineHeight: 1.25
                        renderType: Text.NativeRendering
                    }

                    RowLayout {
                        Layout.topMargin: 6
                        spacing: 10

                        DotGrid {
                            cols: 9
                            rows: 5
                            pitch: Theme.dots.specs?.bar?.pitch ?? 4
                            dotSize: Theme.dots.specs?.bar?.size ?? 2
                            round: false
                            revision: Media.eqPhase + (Media.isPlaying ? 100 : 0)
                            lit: (x, y) => {
                                const h = root.eqHeight(x, Media.eqPhase, Media.isPlaying);
                                const thr = 5 - h;
                                if (y === thr)
                                    return 2;
                                return y > thr ? 1 : 0;
                            }
                        }

                        Text {
                            text: Media.isPlaying ? "PLAYING" : "PAUSED"
                            textFormat: Text.PlainText
                            color: Theme.color.textMuted
                            font.family: Theme.font.mono
                            font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                            font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                            lineHeight: 1.0
                            renderType: Text.NativeRendering
                        }
                    }
                }
            }

            // Seek slider + time row
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 6

                DotSlider {
                    Layout.fillWidth: true
                    rows: Theme.component.controlCenter?.sliderRowsSecondary ?? 2
                    value: Media.progress
                    enabled: Media.canSeek && Media.lengthSec > 0
                    step: 0.02
                    onMoved: v => Media.seekTo(v * Media.lengthSec)
                }

                RowLayout {
                    Layout.fillWidth: true

                    Text {
                        text: Media.formatTime(Media.positionSec)
                        textFormat: Text.PlainText
                        color: Theme.color.textSecondary
                        font.family: Theme.font.mono
                        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                        font.features: ({ "tnum": 1 })
                        lineHeight: 1.0
                        renderType: Text.NativeRendering
                    }

                    Item { Layout.fillWidth: true }

                    Text {
                        text: Media.formatTime(Media.lengthSec)
                        textFormat: Text.PlainText
                        color: Theme.color.textMuted
                        font.family: Theme.font.mono
                        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                        font.features: ({ "tnum": 1 })
                        lineHeight: 1.0
                        renderType: Text.NativeRendering
                    }
                }
            }

            // Full Transport Controls
            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 4
                Layout.rightMargin: 4

                // Shuffle
                Item {
                    width: root.transportBtnSize
                    height: root.transportBtnSize
                    opacity: Media.shuffleSupported ? 1.0 : 0.35

                    Icon {
                        anchors.centerIn: parent
                        name: "shuffle"
                        size: Theme.iconSizes.bar ?? 18
                        color: (Media.shuffleSupported && Media.shuffle) ? Theme.color.accent : Theme.color.textMuted
                    }

                    MouseArea {
                        anchors.fill: parent
                        enabled: Media.shuffleSupported
                        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: Media.toggleShuffle()
                    }
                }

                Item { Layout.fillWidth: true }

                // Previous
                Rectangle {
                    readonly property bool hovered: prevMouse.containsMouse
                    width: root.transportBtnSize
                    height: root.transportBtnSize
                    radius: Theme.radius.control ?? 8
                    opacity: Media.canGoPrevious ? 1.0 : 0.4
                    color: (hovered && Media.canGoPrevious) ? Theme.color.hover : "transparent"

                    Icon {
                        anchors.centerIn: parent
                        name: "skip_previous"
                        size: Theme.iconSizes.control ?? 20
                        fill: 1
                        color: Theme.color.text
                    }

                    MouseArea {
                        id: prevMouse
                        anchors.fill: parent
                        enabled: Media.canGoPrevious
                        hoverEnabled: true
                        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: Media.previous()
                    }
                }

                Item { Layout.fillWidth: true }

                // Circular Play/Pause CTA
                Rectangle {
                    readonly property bool hovered: playMouse.containsMouse
                    width: root.playBtnSize
                    height: root.playBtnSize
                    radius: root.playBtnSize / 2
                    opacity: Media.canTogglePlaying ? 1.0 : 0.45
                    color: (hovered && Media.canTogglePlaying)
                        ? Qt.lighter(Theme.color.accent, 1.1)
                        : Theme.color.accent

                    Behavior on color {
                        ColorAnimation {
                            duration: Theme.motion.instant ?? 80
                        }
                    }

                    Icon {
                        anchors.centerIn: parent
                        name: Media.isPlaying ? "pause" : "play_arrow"
                        size: 22
                        fill: 1
                        color: Theme.color.textOnAccent
                    }

                    MouseArea {
                        id: playMouse
                        anchors.fill: parent
                        enabled: Media.canTogglePlaying
                        hoverEnabled: true
                        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: Media.togglePlaying()
                    }
                }

                Item { Layout.fillWidth: true }

                // Next
                Rectangle {
                    readonly property bool hovered: nextMouse.containsMouse
                    width: root.transportBtnSize
                    height: root.transportBtnSize
                    radius: Theme.radius.control ?? 8
                    opacity: Media.canGoNext ? 1.0 : 0.4
                    color: (hovered && Media.canGoNext) ? Theme.color.hover : "transparent"

                    Icon {
                        anchors.centerIn: parent
                        name: "skip_next"
                        size: Theme.iconSizes.control ?? 20
                        fill: 1
                        color: Theme.color.text
                    }

                    MouseArea {
                        id: nextMouse
                        anchors.fill: parent
                        enabled: Media.canGoNext
                        hoverEnabled: true
                        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: Media.next()
                    }
                }

                Item { Layout.fillWidth: true }

                // Repeat
                Item {
                    width: root.transportBtnSize
                    height: root.transportBtnSize
                    opacity: Media.loopSupported ? 1.0 : 0.35

                    Icon {
                        anchors.centerIn: parent
                        name: Media.loopState === MprisLoopState.Track ? "repeat_one" : "repeat"
                        size: Theme.iconSizes.bar ?? 18
                        color: (Media.loopSupported && Media.loopState !== MprisLoopState.None)
                            ? Theme.color.accent
                            : Theme.color.textMuted
                    }

                    MouseArea {
                        anchors.fill: parent
                        enabled: Media.loopSupported
                        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: Media.cycleLoop()
                    }
                }
            }

            // Conditional Players Switcher when >1 player exists
            HDivider { visible: Media.players.length > 1 }

            ColumnLayout {
                visible: Media.players.length > 1
                Layout.fillWidth: true
                spacing: 4

                Text {
                    Layout.leftMargin: 2
                    Layout.bottomMargin: 2
                    text: "PLAYERS"
                    textFormat: Text.PlainText
                    color: Theme.color.textMuted
                    font.family: Theme.font.mono
                    font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                    font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                    lineHeight: 1.0
                    renderType: Text.NativeRendering
                }

                Repeater {
                    model: ScriptModel {
                        values: Media.players
                    }

                    Rectangle {
                        id: playerRow
                        required property var modelData
                        readonly property bool isCurrent: Media.activePlayer && modelData && Media.activePlayer.dbusName === modelData.dbusName
                        readonly property bool hovered: playerMouse.containsMouse

                        Layout.fillWidth: true
                        implicitHeight: Theme.component.controlCenter?.rowHeight ?? 36
                        radius: Theme.radius.control ?? 8
                        color: (isCurrent || hovered) ? Theme.color.hover : "transparent"

                        RowLayout {
                            anchors {
                                fill: parent
                                leftMargin: 8
                                rightMargin: 8
                            }
                            spacing: 10

                            Icon {
                                name: playerRow.modelData.isPlaying ? "equalizer" : "music_note"
                                size: Theme.iconSizes.bar ?? 18
                                color: playerRow.isCurrent ? Theme.color.text : Theme.color.textSecondary
                            }

                            Text {
                                Layout.fillWidth: true
                                text: Media.playerLabel(playerRow.modelData)
                                textFormat: Text.PlainText
                                color: playerRow.isCurrent ? Theme.color.text : Theme.color.textSecondary
                                font.family: Theme.font.ui
                                font.pixelSize: Theme.fontSizes.ui.body ?? 13
                                elide: Text.ElideRight
                                lineHeight: 1.2
                                renderType: Text.NativeRendering
                            }

                            LedDot {
                                active: playerRow.isCurrent
                            }
                        }

                        MouseArea {
                            id: playerMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: Media.selectPlayer(playerRow.modelData)
                        }
                    }
                }
            }

            HDivider { visible: Audio.sinks.length > 0 }

            // Output sink switcher
            ColumnLayout {
                visible: Audio.sinks.length > 0
                Layout.fillWidth: true
                spacing: 4

                Text {
                    Layout.leftMargin: 2
                    Layout.bottomMargin: 2
                    text: "OUTPUT"
                    textFormat: Text.PlainText
                    color: Theme.color.textMuted
                    font.family: Theme.font.mono
                    font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                    font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                    lineHeight: 1.0
                    renderType: Text.NativeRendering
                }

                Repeater {
                    model: ScriptModel {
                        values: Audio.sinks
                    }

                    Rectangle {
                        id: mediaSinkRow
                        required property var modelData
                        readonly property bool isCurrent: Audio.sink && modelData && Audio.sink.id === modelData.id
                        readonly property bool hovered: mediaSinkMouse.containsMouse

                        Layout.fillWidth: true
                        implicitHeight: Theme.component.controlCenter?.rowHeight ?? 36
                        radius: Theme.radius.control ?? 8
                        color: (isCurrent || hovered) ? Theme.color.hover : "transparent"

                        RowLayout {
                            anchors {
                                fill: parent
                                leftMargin: 8
                                rightMargin: 8
                            }
                            spacing: 10

                            Icon {
                                name: Audio.nodeIcon(mediaSinkRow.modelData)
                                size: Theme.iconSizes.bar ?? 18
                                fill: mediaSinkRow.isCurrent ? 1 : 0
                                color: mediaSinkRow.isCurrent ? Theme.color.text : Theme.color.textSecondary
                            }

                            Text {
                                Layout.fillWidth: true
                                text: Audio.nodeLabel(mediaSinkRow.modelData)
                                textFormat: Text.PlainText
                                color: mediaSinkRow.isCurrent ? Theme.color.text : Theme.color.textSecondary
                                font.family: Theme.font.ui
                                font.pixelSize: Theme.fontSizes.ui.body ?? 13
                                elide: Text.ElideRight
                                lineHeight: 1.2
                                renderType: Text.NativeRendering
                            }

                            LedDot {
                                active: mediaSinkRow.isCurrent
                            }
                        }

                        MouseArea {
                            id: mediaSinkMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: Audio.setDefaultSink(mediaSinkRow.modelData)
                        }
                    }
                }
            }
            }
        }
    }
}
