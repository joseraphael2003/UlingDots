import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.services
import qs.components

// SysMonitor popup below the stat it was opened from.
// Single-layer surface (`framedCards: false`) matching Weather/ControlCenter popups.
PanelWindow {
    id: root

    property bool shown: false

    readonly property real screenW: root.screen?.width ?? 2560
    readonly property real panelWidth: Theme.component.sysMonitor?.popupWidth ?? 584
    readonly property real popupPad: Theme.component.sysMonitor?.popupPad ?? 14
    readonly property real sideGap: Theme.layout.island?.sideGap ?? 12
    readonly property real topOffset: (Theme.layout.island?.topGap ?? 6)
        + (Theme.layout.island?.height ?? 28)
        + (Theme.layout.popup?.gapBelowIsland ?? 8)
    readonly property int shadowBlur: Theme.elevation.popupShadow?.blur ?? 24
    readonly property int shadowOffsetY: Theme.elevation.popupShadow?.y ?? 8
    readonly property int topShadowPad: Math.min(shadowBlur, Math.round(topOffset))
    readonly property int bottomShadowPad: shadowBlur + shadowOffsetY
    readonly property real targetX: {
        const anchorX = ShellRegistry.popupAnchorX("sysMonitorPopup", sideGap);
        const minX = sideGap;
        const maxX = Math.max(minX, screenW - sideGap - panelWidth);
        return Math.round(Math.max(minX, Math.min(maxX, anchorX)));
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

    onShownChanged: {
        SysStats.popupVisible = root.shown;
        if (shown)
            Qt.callLater(() => keyScope.forceActiveFocus());
        else
            ShellRegistry.forgetPopupItem("sysMonitorPopup");
    }

    Component.onCompleted: ShellRegistry.sysMonitorPopup = root
    Component.onDestruction: {
        SysStats.popupVisible = false;
        if (ShellRegistry.sysMonitorPopup === root)
            ShellRegistry.sysMonitorPopup = null;
    }

    visible: shown
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "uling-dots-popup-sysmonitor"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: root.shown ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    anchors {
        top: true
        left: true
    }
    margins.top: Math.round(topOffset) - topShadowPad
    margins.left: root.targetX - shadowBlur
    implicitWidth: Math.ceil(panelWidth + shadowBlur * 2)
    implicitHeight: Math.ceil(panel.height + topShadowPad + bottomShadowPad)

    Region { id: emptyMask }
    Region { id: panelMask; item: panel }
    mask: root.visible ? panelMask : emptyMask

    HyprlandFocusGrab {
        id: focusGrab
        active: root.visible && !Capture.active
        windows: [root]
        onCleared: {
            if (root.shown)
                root.close();
        }
    }

    Item {
        id: keyScope
        anchors.fill: parent
        focus: root.visible
        Keys.onEscapePressed: root.close()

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
            color: Theme.color.panel
            border.width: Theme.hairlineWidth
            border.color: Theme.color.hairline
            clip: true

            Loader {
                id: contentLoader
                anchors.fill: parent
                active: root.shown
                sourceComponent: sysMonitorPopupBody
            }
        }
    }

    Component {
        id: sysMonitorPopupBody

        Item {
            readonly property real desiredHeight: body.desiredHeight + root.popupPad * 2

            SysMonitorContent {
                id: body
                anchors {
                    fill: parent
                    margins: root.popupPad
                }
                framedCards: false
                compact: true
            }
        }
    }
}
