import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import qs.services

// Live window thumbnail preview card anchored above a running DockTile on hover.
// Lazy Loader ensures zero ScreencopyView capture sessions while hidden.
PanelWindow {
    id: root

    property var dockWindow: null
    property Item targetItem: null
    property string appKey: ""
    property bool shown: false

    readonly property var windows: appKey.length > 0 ? Windows.windowsFor(appKey) : []
    readonly property bool cardHovered: cardHover.hovered

    readonly property int shadowBlur: Theme.elevation.popupShadow?.blur ?? 24
    readonly property int shadowOffsetY: Theme.elevation.popupShadow?.y ?? 8
    readonly property real sideGap: Theme.layout.island?.sideGap ?? 12
    readonly property real screenW: root.screen?.width ?? 2560
    readonly property real gapAboveDock: Theme.component.dockPreview?.gapAboveDock ?? 10
    readonly property real panelPad: Theme.component.dockPreview?.pad ?? 8
    readonly property real tileSpacing: Theme.component.dockPreview?.gap ?? 8
    readonly property real tileWidth: Theme.component.dockPreview?.tileWidth ?? 208
    readonly property real tileHeight: Theme.component.dockPreview?.tileHeight ?? 152
    readonly property real tilePad: Theme.component.dockPreview?.tilePad ?? 6
    readonly property real tileGap: Theme.component.dockPreview?.tileGap ?? 6
    readonly property real thumbHeight: Theme.component.dockPreview?.thumbHeight ?? 112
    readonly property real fallbackIconSize: Theme.component.dockPreview?.fallbackIconSize ?? 36
    readonly property real rowIconSize: Theme.component.dockPreview?.rowIconSize ?? 14
    readonly property real closeBtnSize: Theme.component.dockPreview?.closeBtnSize ?? 20
    readonly property real closeIconSize: Theme.component.dockPreview?.closeIconSize ?? 14
    readonly property real badgeHeight: Theme.component.dockPreview?.badgeHeight ?? 18
    readonly property int maxVisibleTiles: Theme.component.dockPreview?.maxVisibleTiles ?? 5

    readonly property real maxScreenCardW: Math.max(tileWidth + panelPad * 2, screenW - sideGap * 2)
    readonly property real idealStripW: Math.max(1, windows.length) * tileWidth + Math.max(0, windows.length - 1) * tileSpacing
    readonly property real maxStripW: Math.min(maxVisibleTiles * tileWidth + (maxVisibleTiles - 1) * tileSpacing, maxScreenCardW - panelPad * 2)
    readonly property real stripWidth: Math.max(tileWidth, Math.min(idealStripW, maxStripW))
    readonly property real cardWidth: stripWidth + panelPad * 2
    readonly property real cardHeight: tileHeight + panelPad * 2

    readonly property real cardBottomOffset: (dockWindow?.dockBottomGap ?? Theme.layout.dock?.bottomGap ?? 12)
        + (dockWindow?.dockHeight ?? Theme.layout.dock?.height ?? 56)
        + gapAboveDock

    property real tileCenterScreenX: screenW / 2
    readonly property real cardX: Math.round(Math.max(
        sideGap,
        Math.min(screenW - cardWidth - sideGap, tileCenterScreenX - cardWidth / 2)
    ))
    readonly property real leftShadowPad: Math.min(shadowBlur, Math.max(0, cardX))
    readonly property real rightShadowPad: Math.min(shadowBlur, Math.max(0, screenW - (cardX + cardWidth)))
    readonly property real topShadowPad: shadowBlur
    readonly property real bottomShadowPad: Math.min(shadowBlur + shadowOffsetY, Math.max(0, Math.round(cardBottomOffset)))

    signal activateWindow(string winId)
    signal closeWindow(string winId)

    function updatePosition() {
        if (!dockWindow || !targetItem)
            return;
        const dockLeft = (root.screenW - dockWindow.width) / 2;
        const p = dockWindow.mapFromItem(targetItem, targetItem.width / 2, 0);
        tileCenterScreenX = dockLeft + p.x;
    }

    onTargetItemChanged: updatePosition()
    onScreenWChanged: updatePosition()
    onShownChanged: {
        if (shown)
            updatePosition();
    }
    onVisibleChanged: {
        if (visible)
            updatePosition();
    }

    Connections {
        target: root.dockWindow
        ignoreUnknownSignals: true
        function onWidthChanged() {
            root.updatePosition();
        }
    }

    Connections {
        target: root.targetItem
        ignoreUnknownSignals: true
        function onXChanged() {
            root.updatePosition();
        }
    }

    screen: dockWindow?.screen ?? null
    visible: shown && dockWindow !== null && targetItem !== null && windows.length > 0
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "uling-dots-popup-dock-preview"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    anchors {
        bottom: true
        left: true
    }
    margins.left: Math.max(0, cardX - leftShadowPad)
    margins.bottom: Math.max(0, Math.round(cardBottomOffset) - bottomShadowPad)
    implicitWidth: Math.ceil(cardWidth + leftShadowPad + rightShadowPad)
    implicitHeight: Math.ceil(cardHeight + topShadowPad + bottomShadowPad)
    mask: Region {
        item: previewCard
    }

    RectangularShadow {
        anchors.fill: previewCard
        offset: Qt.vector2d(0, root.shadowOffsetY)
        blur: root.shadowBlur
        radius: previewCard.radius
        color: Theme.popupShadowColor
        opacity: previewCard.opacity
    }

    Rectangle {
        id: previewCard
        x: root.leftShadowPad
        y: root.topShadowPad
        width: root.cardWidth
        height: root.cardHeight
        radius: Theme.radius.outer ?? 20
        color: Theme.color.panel
        border.width: Theme.hairlineWidth
        border.color: Theme.color.hairline
        clip: true
        opacity: root.visible ? 1.0 : 0.0

        Behavior on opacity {
            NumberAnimation {
                duration: Theme.motion.instant ?? 80
            }
        }

        HoverHandler {
            id: cardHover
        }

        Loader {
            id: contentLoader
            anchors.fill: parent
            active: root.visible
            sourceComponent: previewContent
        }
    }

    Component {
        id: previewContent

        Item {
            anchors.fill: parent

            ListView {
                id: thumbList
                anchors {
                    fill: parent
                    margins: root.panelPad
                }
                orientation: ListView.Horizontal
                spacing: root.tileSpacing
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                interactive: contentWidth > width
                model: ScriptModel {
                    values: root.windows
                    objectProp: "id"
                }

                WheelHandler {
                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                    onWheel: ev => {
                        if (thumbList.contentWidth <= thumbList.width)
                            return;
                        const delta = ev.angleDelta.x !== 0 ? ev.angleDelta.x : ev.angleDelta.y;
                        const maxX = Math.max(0, thumbList.contentWidth - thumbList.width);
                        thumbList.contentX = Math.max(0, Math.min(maxX, thumbList.contentX - delta));
                        ev.accepted = true;
                    }
                }

                delegate: Rectangle {
                    id: tileRoot
                    required property var modelData
                    readonly property var toplevel: Windows.toplevelById(modelData.id)
                    readonly property bool minimized: !!modelData.minimized
                    readonly property bool winActive: !!modelData.active
                    readonly property bool hovered: tileMouse.containsMouse || closeMouse.containsMouse
                    readonly property string iconSource: Windows.appIconSource(modelData)
                    readonly property string appName: Windows.appDisplayName(modelData)
                    readonly property string displayTitle: (modelData.title || "").trim() || appName

                    width: root.tileWidth
                    height: root.tileHeight
                    radius: Theme.radius.tile ?? 12
                    color: hovered ? Theme.color.hover : "transparent"
                    border.width: Theme.hairlineWidth
                    border.color: (winActive || hovered) ? Theme.color.hairlineFocus : "transparent"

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

                    MouseArea {
                        id: tileMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.activateWindow(tileRoot.modelData.id)
                    }

                    ColumnLayout {
                        anchors {
                            fill: parent
                            margins: root.tilePad
                            bottomMargin: root.tilePad + 4
                        }
                        spacing: root.tileGap

                        // #000 preview aperture
                        Rectangle {
                            id: thumbBox
                            Layout.fillWidth: true
                            implicitHeight: root.thumbHeight
                            radius: Theme.radius.control ?? 8
                            color: Theme.color.well
                            border.width: Theme.hairlineWidth
                            border.color: Theme.color.divider
                            clip: true

                            ScreencopyView {
                                id: preview
                                anchors.centerIn: parent
                                captureSource: (root.visible && !tileRoot.minimized && tileRoot.toplevel) ? tileRoot.toplevel : null
                                live: root.visible && !tileRoot.minimized && !hasContent
                                paintCursor: false
                                constraintSize: Qt.size(Math.max(1, thumbBox.width - 2), Math.max(1, thumbBox.height - 2))
                                visible: hasContent
                            }

                            IconImage {
                                anchors.centerIn: parent
                                visible: !preview.hasContent
                                implicitSize: root.fallbackIconSize
                                source: tileRoot.iconSource
                                opacity: tileRoot.minimized ? 0.5 : 0.92
                            }

                            // Workspace / Minimized badge
                            Rectangle {
                                visible: tileRoot.minimized || (Settings.workspacesEnabled && ((tileRoot.modelData.workspaceId ?? 0) > 0 || (tileRoot.modelData.workspaceName ?? "").length > 0))
                                anchors {
                                    top: parent.top
                                    left: parent.left
                                    topMargin: 6
                                    leftMargin: 6
                                }
                                height: root.badgeHeight
                                width: badgeRow.implicitWidth + 10
                                radius: Theme.radius.keycap ?? 5
                                color: Theme.color.surface
                                border.width: Theme.hairlineWidth
                                border.color: Theme.color.hairline

                                RowLayout {
                                    id: badgeRow
                                    anchors.centerIn: parent
                                    spacing: 4

                                    Icon {
                                        visible: tileRoot.minimized
                                        name: "minimize"
                                        size: 12
                                        color: Theme.color.textMuted
                                    }

                                    Text {
                                        text: tileRoot.minimized
                                            ? "MIN"
                                            : ((tileRoot.modelData.workspaceId ?? 0) > 0
                                                ? `WS ${tileRoot.modelData.workspaceId}`
                                                : String(tileRoot.modelData.workspaceName ?? "").toUpperCase())
                                        textFormat: Text.PlainText
                                        color: tileRoot.minimized ? Theme.color.textMuted : Theme.color.textSecondary
                                        font.family: Theme.font.mono
                                        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                                        font.features: ({ "tnum": 1 })
                                        lineHeight: 1.0
                                        renderType: Text.NativeRendering
                                    }
                                }
                            }

                            // Close button on hover
                            Rectangle {
                                visible: tileRoot.hovered
                                anchors {
                                    top: parent.top
                                    right: parent.right
                                    topMargin: 6
                                    rightMargin: 6
                                }
                                width: root.closeBtnSize
                                height: root.closeBtnSize
                                radius: Theme.radius.control ?? 8
                                color: closeMouse.containsMouse ? Theme.color.error : Theme.color.surface
                                border.width: Theme.hairlineWidth
                                border.color: closeMouse.containsMouse ? Theme.color.error : Theme.color.hairline

                                Behavior on color {
                                    ColorAnimation { duration: Theme.motion.instant ?? 80 }
                                }

                                Icon {
                                    anchors.centerIn: parent
                                    name: "close"
                                    size: root.closeIconSize
                                    color: closeMouse.containsMouse ? Theme.color.textOnAccent : Theme.color.textSecondary
                                }

                                MouseArea {
                                    id: closeMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.closeWindow(tileRoot.modelData.id)
                                }
                            }
                        }

                        // Single-line icon + title row
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            IconImage {
                                implicitSize: root.rowIconSize
                                source: tileRoot.iconSource
                                opacity: tileRoot.minimized ? 0.65 : 1.0
                            }

                            Text {
                                Layout.fillWidth: true
                                text: tileRoot.displayTitle
                                textFormat: Text.PlainText
                                color: (tileRoot.winActive || tileRoot.hovered)
                                    ? Theme.color.text
                                    : (tileRoot.minimized ? Theme.color.textMuted : Theme.color.textSecondary)
                                font.family: Theme.font.ui
                                font.pixelSize: Theme.fontSizes.ui.menu ?? 12
                                elide: Text.ElideRight
                                lineHeight: 1.2
                                renderType: Text.NativeRendering
                            }
                        }
                    }

                    // Bottom 10x3 accent pill for active window
                    Rectangle {
                        visible: tileRoot.winActive
                        anchors {
                            bottom: parent.bottom
                            bottomMargin: 4
                            horizontalCenter: parent.horizontalCenter
                        }
                        width: Theme.layout.dock?.focusPill?.[0] ?? 10
                        height: Theme.layout.dock?.focusPill?.[1] ?? 3
                        radius: Theme.radius.pill ?? 999
                        color: Theme.color.accent
                    }
                }
            }

            // Slim horizontal scroll bar when overflowing
            Rectangle {
                visible: thumbList.contentWidth > thumbList.width
                anchors {
                    bottom: parent.bottom
                    bottomMargin: 3
                }
                height: 2
                radius: 1
                color: Theme.color.hairlineFocus
                x: root.panelPad + Math.round(thumbList.visibleArea.xPosition * thumbList.width)
                width: Math.max(16, Math.round(thumbList.visibleArea.widthRatio * thumbList.width))
            }
        }
    }
}
