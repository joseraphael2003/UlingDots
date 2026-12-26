import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Services.SystemTray
import qs.services
import qs.components

// System tray overflow popup anchored below the right top island.
// Flat single-layer surface displaying a compact 4-column grid of SystemTray items.
PanelWindow {
    id: root

    property bool shown: false
    property var hoveredItem: null

    readonly property var trayItems: SystemTray.items.values ?? []
    readonly property int trayCount: trayItems.length
    readonly property real dpr: Math.max(1, root.screen?.devicePixelRatio ?? 1)

    readonly property real panelWidth: Theme.component.trayOverflow?.width ?? 280
    readonly property real panelPad: Theme.component.trayOverflow?.pad ?? 12
    readonly property real panelGap: Theme.component.trayOverflow?.gap ?? 8
    readonly property int gridCols: Theme.component.trayOverflow?.columns ?? 4
    readonly property real cellHeight: Theme.component.trayOverflow?.cellHeight ?? 64
    readonly property real cellGap: Theme.component.trayOverflow?.cellGap ?? 4
    readonly property real cellPadX: Theme.component.trayOverflow?.cellPadX ?? 4
    readonly property real cellPadTop: Theme.component.trayOverflow?.cellPadTop ?? 8
    readonly property real cellPadBottom: Theme.component.trayOverflow?.cellPadBottom ?? 6
    readonly property real cellInnerGap: Theme.component.trayOverflow?.cellInnerGap ?? 5
    readonly property real iconSize: Theme.component.trayOverflow?.iconSize ?? 24
    readonly property real dotOffset: Theme.component.trayOverflow?.dotOffset ?? 6

    readonly property real topOffset: (Theme.layout.island?.topGap ?? 6)
        + (Theme.layout.island?.height ?? 28)
        + (Theme.layout.popup?.gapBelowIsland ?? 8)
    readonly property real sideGap: Theme.layout.island?.sideGap ?? 12
    readonly property int shadowBlur: Theme.elevation.popupShadow?.blur ?? 24
    readonly property int shadowOffsetY: Theme.elevation.popupShadow?.y ?? 8
    readonly property int topShadowPad: Math.min(shadowBlur, Math.round(topOffset))
    readonly property int rightShadowPad: Math.min(shadowBlur, Math.round(sideGap))
    readonly property int bottomShadowPad: shadowBlur + shadowOffsetY

    function resolveIcon(raw) {
        const s = String(raw ?? "").trim();
        if (!s)
            return Quickshell.iconPath("application-x-executable");
        if (s.startsWith("image://") || s.startsWith("file://"))
            return s;
        if (s.startsWith("/"))
            return "file://" + s;
        return Quickshell.iconPath(s, "application-x-executable");
    }

    function open() {
        hoveredItem = null;
        shown = true;
    }

    function close() {
        if (menuAnchor.visible)
            menuAnchor.close();
        hoveredItem = null;
        shown = false;
    }

    function toggle() {
        if (shown)
            close();
        else
            open();
    }

    function openItemMenu(item, anchorItem) {
        if (!item || !item.hasMenu || !item.menu)
            return;
        menuAnchor.anchor.item = anchorItem;
        menuAnchor.menu = item.menu;
        menuAnchor.open();
    }

    onTrayCountChanged: {
        if (trayCount === 0 && shown)
            close();
    }

    onShownChanged: {
        if (shown)
            Qt.callLater(() => keyScope.forceActiveFocus());
    }

    Component.onCompleted: ShellRegistry.trayPopup = root
    Component.onDestruction: {
        if (ShellRegistry.trayPopup === root)
            ShellRegistry.trayPopup = null;
    }

    visible: shown
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "uling-dots-popup-tray"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: root.shown ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    anchors {
        top: true
        right: true
    }
    margins.top: Math.round(topOffset) - topShadowPad
    margins.right: Math.round(sideGap) - rightShadowPad
    implicitWidth: Math.ceil(panelWidth + shadowBlur + rightShadowPad)
    implicitHeight: Math.ceil(panel.height + topShadowPad + bottomShadowPad)

    Region { id: emptyMask }
    Region { id: panelMask; item: panel }
    mask: root.visible ? panelMask : emptyMask

    HyprlandFocusGrab {
        id: focusGrab
        active: root.visible && !menuAnchor.visible && !Capture.active
        windows: [root]
        onCleared: {
            if (root.shown && !menuAnchor.visible)
                root.close();
        }
    }

    QsMenuAnchor {
        id: menuAnchor
        anchor.window: root
        onClosed: {
            if (root.shown)
                Qt.callLater(() => keyScope.forceActiveFocus());
        }
    }

    Item {
        id: keyScope
        anchors.fill: parent
        focus: root.visible
        Keys.onEscapePressed: {
            if (menuAnchor.visible)
                menuAnchor.close();
            else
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
            x: root.shadowBlur
            y: root.topShadowPad
            width: root.panelWidth
            height: contentLoader.item ? Math.ceil(contentLoader.item.desiredHeight) : 1
            radius: Theme.radius.outer ?? 20
            color: Theme.color.surface
            border.width: Theme.hairlineWidth
            border.color: Theme.color.hairline
            clip: true

            Loader {
                id: contentLoader
                anchors.fill: parent
                active: root.shown
                sourceComponent: trayContent
            }
        }
    }

    Component {
        id: trayContent

        Item {
            readonly property real desiredHeight: mainCol.implicitHeight + root.panelPad * 2

            ColumnLayout {
                id: mainCol
                anchors {
                    fill: parent
                    margins: root.panelPad
                }
                spacing: root.panelGap

                RowLayout {
                    Layout.fillWidth: true
                    spacing: root.panelGap

                    Text {
                        Layout.fillWidth: true
                        text: "BACKGROUND APPS"
                        textFormat: Text.PlainText
                        color: Theme.color.textMuted
                        font.family: Theme.font.mono
                        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                        font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                        lineHeight: 1.0
                        renderType: Text.NativeRendering
                    }

                    Text {
                        text: `${root.trayCount} RUNNING`
                        textFormat: Text.PlainText
                        color: Theme.color.textSecondary
                        font.family: Theme.font.mono
                        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                        font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                        font.features: ({ "tnum": 1 })
                        lineHeight: 1.0
                        renderType: Text.NativeRendering
                    }
                }

                HDivider {}

                Text {
                    visible: root.trayCount === 0
                    Layout.fillWidth: true
                    Layout.topMargin: root.panelPad
                    Layout.bottomMargin: root.panelPad
                    horizontalAlignment: Text.AlignHCenter
                    text: "No background tray apps"
                    textFormat: Text.PlainText
                    color: Theme.color.textMuted
                    font.family: Theme.font.ui
                    font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                    lineHeight: 1.2
                    renderType: Text.NativeRendering
                }

                GridLayout {
                    visible: root.trayCount > 0
                    Layout.fillWidth: true
                    columns: root.gridCols
                    columnSpacing: root.cellGap
                    rowSpacing: root.cellGap

                    // Cell gaps are still inside the grid, so leave the last detail in place.
                    HoverHandler {
                        onHoveredChanged: {
                            if (!hovered)
                                root.hoveredItem = null;
                        }
                    }

                    Repeater {
                        model: root.trayItems

                        Rectangle {
                            id: trayCell
                            required property var modelData
                            readonly property bool isAttention: modelData?.status === Status.NeedsAttention
                            readonly property bool isPassive: modelData?.status === Status.Passive
                            readonly property bool hovered: cellMouse.containsMouse

                            Layout.fillWidth: true
                            Layout.preferredWidth: 0
                            Layout.preferredHeight: root.cellHeight
                            radius: Theme.radius.control ?? 8
                            color: hovered ? Theme.color.hover : "transparent"

                            Behavior on color {
                                ColorAnimation { duration: Theme.motion.instant ?? 80 }
                            }

                            LedDot {
                                anchors {
                                    top: parent.top
                                    right: parent.right
                                    topMargin: root.dotOffset
                                    rightMargin: root.dotOffset
                                }
                                visible: trayCell.isAttention
                                active: true
                            }

                            ColumnLayout {
                                anchors {
                                    fill: parent
                                    leftMargin: root.cellPadX
                                    rightMargin: root.cellPadX
                                    topMargin: root.cellPadTop
                                    bottomMargin: root.cellPadBottom
                                }
                                spacing: root.cellInnerGap

                                Image {
                                    Layout.alignment: Qt.AlignHCenter
                                    Layout.preferredWidth: root.iconSize
                                    Layout.preferredHeight: root.iconSize
                                    source: root.resolveIcon(trayCell.modelData?.icon)
                                    sourceSize: Qt.size(Math.round(root.iconSize * root.dpr), Math.round(root.iconSize * root.dpr))
                                    fillMode: Image.PreserveAspectFit
                                    smooth: true
                                    mipmap: true
                                    opacity: trayCell.isPassive ? 0.55 : 1.0
                                }

                                Text {
                                    Layout.fillWidth: true
                                    horizontalAlignment: Text.AlignHCenter
                                    text: (trayCell.modelData?.title || trayCell.modelData?.id || "App")
                                    textFormat: Text.PlainText
                                    color: trayCell.hovered
                                        ? Theme.color.text
                                        : (trayCell.isPassive ? Theme.color.textMuted : Theme.color.textSecondary)
                                    font.family: Theme.font.ui
                                    font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                                    elide: Text.ElideRight
                                    lineHeight: 1.1
                                    renderType: Text.NativeRendering
                                }
                            }

                            MouseArea {
                                id: cellMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                                onEntered: root.hoveredItem = trayCell.modelData
                                onClicked: ev => {
                                    const item = trayCell.modelData;
                                    if (!item)
                                        return;
                                    if (ev.button === Qt.RightButton) {
                                        if (item.hasMenu)
                                            root.openItemMenu(item, trayCell);
                                    } else if (ev.button === Qt.MiddleButton) {
                                        item.secondaryActivate();
                                        root.close();
                                    } else {
                                        if (item.onlyMenu && item.hasMenu) {
                                            root.openItemMenu(item, trayCell);
                                        } else {
                                            item.activate();
                                            root.close();
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                Text {
                    id: hoverDetail
                    Layout.fillWidth: true
                    Layout.minimumHeight: Layout.preferredHeight
                    Layout.preferredHeight: detailMetrics.height * lineHeight
                    Layout.maximumHeight: Layout.preferredHeight
                    text: {
                        const it = root.hoveredItem;
                        if (!it)
                            return "";
                        const t = (it.tooltipTitle || it.title || "").trim();
                        const d = (it.tooltipDescription || "").trim();
                        if (t && d && t !== d)
                            return `${t} · ${d}`;
                        return t || d;
                    }
                    textFormat: Text.PlainText
                    color: Theme.color.textMuted
                    font.family: Theme.font.mono
                    font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                    maximumLineCount: 1
                    elide: Text.ElideRight
                    lineHeight: 1.15
                    renderType: Text.NativeRendering

                    FontMetrics {
                        id: detailMetrics
                        font: hoverDetail.font
                    }
                }
            }
        }
    }
}
