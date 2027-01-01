import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import qs.services

// Window tile for the Alt+Tab switcher: flat single-layer tile sitting directly on the
// popup surface (thumbnail well + fallback icon, workspace/minimized badge, close button,
// icon + title row, and bottom 10x3 accent selection pill).
Rectangle {
    id: root

    property string windowId: ""
    required property var windowData
    property var toplevel: null
    property bool selected: false
    property bool captureActive: false
    property bool captureTimedOut: false
    property bool closing: false

    readonly property bool hovered: tileMouse.containsMouse || closeMouse.containsMouse
    readonly property bool minimized: !!(windowData?.minimized)
    readonly property real tilePad: Theme.component.switcher?.tilePad ?? 8
    readonly property real tileGap: Theme.component.switcher?.tileGap ?? 8
    readonly property real thumbHeight: Theme.component.switcher?.thumbHeight ?? 112
    readonly property real fallbackIconSize: Theme.component.switcher?.fallbackIconSize ?? 44
    readonly property real rowIconSize: Theme.component.switcher?.rowIconSize ?? 16
    readonly property real badgeHeight: Theme.component.switcher?.badgeHeight ?? 18
    readonly property real closeBtnSize: Theme.component.switcher?.closeBtnSize ?? 20
    readonly property real closeIconSize: Theme.component.dockPreview?.closeIconSize ?? 14
    readonly property real closingOpacity: Theme.component.switcher?.closingOpacity ?? 0.55
    readonly property string iconSource: Windows.appIconSource(windowData)
    readonly property string appName: Windows.appDisplayName(windowData)
    readonly property string displayTitle: (windowData?.title || "").trim() || appName

    signal clicked()
    signal closeRequested()
    signal captureReady()

    implicitWidth: Theme.component.switcher?.tileWidth ?? 212
    implicitHeight: Theme.component.switcher?.tileHeight ?? 164
    radius: Theme.radius.tile ?? 12
    color: (selected || hovered) ? Theme.color.hover : "transparent"
    border.width: Theme.hairlineWidth
    border.color: selected ? Theme.color.hairlineFocus : "transparent"
    opacity: closing ? closingOpacity : 1.0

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

    Behavior on opacity {
        NumberAnimation {
            duration: Theme.motion.instant ?? 80
        }
    }

    MouseArea {
        id: tileMouse
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton
        cursorShape: Qt.PointingHandCursor
        onClicked: mouse => {
            if (mouse.button === Qt.MiddleButton)
                root.closeRequested();
            else
                root.clicked();
        }
    }

    ColumnLayout {
        anchors {
            fill: parent
            margins: root.tilePad
            bottomMargin: root.tilePad + 4
        }
        spacing: root.tileGap

        // Preview aperture (#000 well — only the media frame inside the tile)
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
                captureSource: (root.captureActive && !root.captureTimedOut && !root.minimized && root.toplevel) ? root.toplevel : null
                live: root.captureActive && !root.captureTimedOut && !root.minimized && !hasContent
                paintCursor: false
                constraintSize: Qt.size(Math.max(1, thumbBox.width - 2), Math.max(1, thumbBox.height - 2))
                opacity: hasContent ? 1.0 : 0.0
                visible: opacity > 0

                Behavior on opacity {
                    NumberAnimation {
                        duration: Theme.motion.instant ?? 80
                    }
                }

                onHasContentChanged: {
                    if (hasContent)
                        root.captureReady();
                }
            }

            // Centered app icon fallback while awaiting frame, uncaptured, timed out, or minimized
            IconImage {
                anchors.centerIn: parent
                visible: !preview.hasContent
                implicitSize: root.fallbackIconSize
                source: root.iconSource
                opacity: root.minimized ? 0.5 : 0.92
            }

            // Corner workspace / minimized badge (top-left)
            Rectangle {
                visible: root.minimized || (Settings.workspacesEnabled && ((root.windowData?.workspaceId ?? 0) > 0 || (root.windowData?.workspaceName ?? "").length > 0))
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
                        visible: root.minimized
                        name: "minimize"
                        size: 12
                        color: Theme.color.textMuted
                    }

                    Text {
                        text: root.minimized
                            ? "MIN"
                            : ((root.windowData?.workspaceId ?? 0) > 0
                                ? `WS ${root.windowData.workspaceId}`
                                : String(root.windowData?.workspaceName ?? "").toUpperCase())
                        textFormat: Text.PlainText
                        color: root.minimized ? Theme.color.textMuted : Theme.color.textSecondary
                        font.family: Theme.font.mono
                        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                        font.features: ({ "tnum": 1 })
                        lineHeight: 1.0
                        renderType: Text.NativeRendering
                    }
                }
            }

            // Close button (top-right, visible on hover or selection; matches DockWindowPreview)
            Rectangle {
                visible: root.hovered || root.selected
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
                    ColorAnimation {
                        duration: Theme.motion.instant ?? 80
                    }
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
                    onClicked: root.closeRequested()
                }
            }
        }

        // Single-line icon + title row
        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            IconImage {
                implicitSize: root.rowIconSize
                source: root.iconSource
                opacity: root.minimized ? 0.65 : 1.0
            }

            Text {
                Layout.fillWidth: true
                text: root.displayTitle
                textFormat: Text.PlainText
                color: root.selected
                    ? Theme.color.text
                    : (root.minimized ? Theme.color.textMuted : Theme.color.textSecondary)
                font.family: Theme.font.ui
                font.pixelSize: Theme.fontSizes.ui.menu ?? 12
                elide: Text.ElideRight
                lineHeight: 1.2
                renderType: Text.NativeRendering
            }
        }
    }

    // Bottom 10x3 accent selection pill (matches Launcher & Dock)
    Rectangle {
        visible: root.selected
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
