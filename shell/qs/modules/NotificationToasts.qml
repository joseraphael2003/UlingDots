import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import Quickshell.Services.Notifications
import qs.services
import qs.components

// Floating notification toasts stacked at the top-right below the right island (max 3).
PanelWindow {
    id: root

    readonly property real toastWidth: Theme.component.toast?.width ?? 360
    readonly property real toastPad: Theme.component.toast?.pad ?? 12
    readonly property real toastGap: Theme.component.toast?.gap ?? 12
    readonly property real stackGap: Theme.component.toast?.stackGap ?? 8
    readonly property real topOffset: (Theme.layout.island?.topGap ?? 6)
        + (Theme.layout.island?.height ?? 28)
        + (Theme.layout.popup?.gapBelowIsland ?? 8)
    readonly property real sideGap: Theme.layout.island?.sideGap ?? 12
    readonly property int shadowBlur: Theme.elevation.popupShadow?.blur ?? 24
    readonly property int shadowOffsetY: Theme.elevation.popupShadow?.y ?? 8
    readonly property int topShadowPad: Math.min(shadowBlur, Math.round(topOffset))
    readonly property int rightShadowPad: Math.min(shadowBlur, Math.round(sideGap))
    readonly property int leftShadowPad: shadowBlur
    readonly property int bottomShadowPad: shadowBlur + shadowOffsetY

    // Toasts with their reply field open, by notification id. Only these may have the keyboard:
    // Hyprland focuses an OnDemand surface as soon as it maps, so asking for it any earlier
    // takes the user's typing away from their app.
    property var openReplies: ({})
    readonly property bool replying: Notifications.popups.some(n => openReplies[n?.id] === true)
    property bool grabbing: false

    // On a mapped surface Hyprland hands focus over only for an Exclusive request. Relax it to
    // OnDemand right after, so a click on another window can still take the keyboard back.
    onReplyingChanged: {
        grabbing = replying;
        if (replying)
            grabTimer.restart();
    }

    Timer {
        id: grabTimer
        interval: Theme.component.toast?.replyGrabMs ?? 120
        onTriggered: root.grabbing = false
    }

    visible: Notifications.popups.length > 0
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore // placed by the shell; hypr reserves the island strip for windows
    WlrLayershell.namespace: "uling-dots-toasts"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: !root.replying ? WlrKeyboardFocus.None
        : root.grabbing ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.OnDemand
    anchors {
        top: true
        right: true
    }
    margins.top: Math.round(topOffset) - topShadowPad
    margins.right: Math.round(sideGap) - rightShadowPad
    implicitWidth: Math.ceil(toastWidth + leftShadowPad + rightShadowPad)
    implicitHeight: Math.ceil(Math.max(1, stackCol.implicitHeight) + topShadowPad + bottomShadowPad)

    Region { id: emptyMask }
    Region { id: stackMask; item: stackCol }
    mask: Notifications.popups.length > 0 ? stackMask : emptyMask

    ColumnLayout {
        id: stackCol
        x: root.leftShadowPad
        y: root.topShadowPad
        width: root.toastWidth
        spacing: root.stackGap

        Repeater {
            model: ScriptModel {
                values: Notifications.popups
                objectProp: "id"
            }

            Item {
                id: toastSlot
                required property var modelData
                readonly property var n: modelData
                readonly property bool isCritical: n?.urgency === NotificationUrgency.Critical
                readonly property var rawProgress: n?.hints ? n.hints["value"] : undefined
                readonly property bool hasProgress: rawProgress !== undefined && rawProgress !== null && !isNaN(Number(rawProgress))
                readonly property int progressPct: hasProgress ? Math.max(0, Math.min(100, Math.round(Number(rawProgress)))) : 0
                readonly property bool isAvatar: n?.hints?.["x-onyx-avatar"] === true
                readonly property bool hovered: cardHover.hovered || toastActions.inputFocused

                Layout.fillWidth: true
                implicitHeight: card.implicitHeight
                opacity: 0

                onHoveredChanged: {
                    if (n)
                        Notifications.holdPopup(n, hovered);
                }

                Component.onCompleted: {
                    enterAnim.start();
                }

                Component.onDestruction: {
                    if (n)
                        Notifications.holdPopup(n, false);
                }

                ParallelAnimation {
                    id: enterAnim
                    NumberAnimation {
                        target: toastSlot
                        property: "opacity"
                        from: 0
                        to: 1
                        duration: Theme.motion.quick ?? 140
                    }
                    NumberAnimation {
                        target: card
                        property: "y"
                        from: -10
                        to: 0
                        duration: Theme.motion.standard ?? 190
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: Theme.curve("enter")
                    }
                }

                HoverHandler {
                    id: cardHover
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
                    width: toastSlot.width
                    implicitHeight: cardRow.implicitHeight + root.toastPad * 2
                    radius: Theme.radius.outer ?? 20
                    color: Theme.color.surface
                    border.width: Theme.hairlineWidth
                    border.color: toastSlot.isCritical
                        ? Theme.c(Theme.component.toast?.criticalBorder ?? "rgba(255,59,48,0.35)")
                        : Theme.color.hairline

                    // Soft critical red wash over surface without nesting cards.
                    Rectangle {
                        anchors.fill: parent
                        visible: toastSlot.isCritical
                        radius: parent.radius
                        color: Theme.c(Theme.component.toast?.criticalFill ?? "rgba(255,59,48,0.08)")
                    }

                    // Card click invokes default action if advertised, else hides toast.
                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.LeftButton
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (!toastSlot.n)
                                return;
                            const hasDefault = (toastSlot.n.actions ?? []).some(a => a.identifier === "default");
                            if (hasDefault)
                                Notifications.invoke(toastSlot.n, "default");
                            else
                                Notifications.hidePopup(toastSlot.n);
                        }
                    }

                    RowLayout {
                        id: cardRow
                        anchors {
                            left: parent.left
                            right: parent.right
                            top: parent.top
                            margins: root.toastPad
                        }
                        spacing: root.toastGap

                        NotifIcon {
                            Layout.alignment: Qt.AlignTop
                            notification: toastSlot.n
                            hasProgress: toastSlot.hasProgress
                            circular: toastSlot.isAvatar
                            showStatusGlyph: true
                        }

                        ColumnLayout {
                            id: bodyCol
                            Layout.fillWidth: true
                            spacing: 4

                            // Top meta row: APP · TIME · CLOSE
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8

                                Text {
                                    Layout.fillWidth: true
                                    text: (toastSlot.n?.appName || toastSlot.n?.desktopEntry || "Notification").toUpperCase()
                                    textFormat: Text.PlainText
                                    color: toastSlot.isCritical ? Theme.color.textSecondary : Theme.color.textMuted
                                    font.family: Theme.font.mono
                                    font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                                    font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                                    font.features: ({ "tnum": 1 })
                                    elide: Text.ElideRight
                                    lineHeight: 1.0
                                    renderType: Text.NativeRendering
                                }

                                Text {
                                    text: ShellRegistry.formatRelativeTime(Notifications.time(toastSlot.n), ShellRegistry.now)
                                    textFormat: Text.PlainText
                                    color: Theme.color.textMuted
                                    font.family: Theme.font.mono
                                    font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                                    font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                                    font.features: ({ "tnum": 1 })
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
                                        color: dismissMouse.containsMouse ? Theme.color.text : Theme.color.textMuted
                                    }

                                    MouseArea {
                                        id: dismissMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            if (toastSlot.n)
                                                Notifications.dismiss(toastSlot.n);
                                        }
                                    }
                                }
                            }

                            // Summary
                            Text {
                                Layout.fillWidth: true
                                visible: text.length > 0
                                text: toastSlot.n?.summary ?? ""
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

                            // Body
                            Text {
                                Layout.fillWidth: true
                                visible: text.length > 0
                                text: toastSlot.n?.body ?? ""
                                textFormat: Text.PlainText
                                color: Theme.color.textSecondary
                                font.family: Theme.font.ui
                                font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                                font.features: ({ "tnum": 1 })
                                wrapMode: Text.Wrap
                                maximumLineCount: 3
                                elide: Text.ElideRight
                                lineHeight: 1.25
                                renderType: Text.NativeRendering
                            }

                            // Progress dot bar (direct on surface) + percentage
                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.topMargin: 4
                                visible: toastSlot.hasProgress
                                spacing: 6

                                Item {
                                    id: progressTrack
                                    Layout.fillWidth: true
                                    implicitHeight: progressGrid.implicitHeight + 6

                                    DotGrid {
                                        id: progressGrid
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.left: parent.left
                                        readonly property real p: Theme.dots.specs?.bar?.pitch ?? 4
                                        readonly property real s: Theme.dots.specs?.bar?.size ?? 2
                                        readonly property int litCols: Math.round((toastSlot.progressPct / 100) * cols)
                                        cols: Math.max(12, Math.floor((Math.max(48, progressTrack.width) - s) / p) + 1)
                                        rows: Theme.component.toast?.progressRows ?? 2
                                        pitch: p
                                        dotSize: s
                                        round: false
                                        revision: toastSlot.progressPct + cols * 1000
                                        lit: (x, y) => {
                                            if (x >= litCols)
                                                return 0;
                                            return x === litCols - 1 ? 2 : 1;
                                        }
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true

                                    Text {
                                        Layout.fillWidth: true
                                        text: "PROGRESS"
                                        textFormat: Text.PlainText
                                        color: Theme.color.textMuted
                                        font.family: Theme.font.mono
                                        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                                        font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                                        lineHeight: 1.0
                                        renderType: Text.NativeRendering
                                    }

                                    Text {
                                        text: `${toastSlot.progressPct}%`
                                        textFormat: Text.PlainText
                                        color: Theme.color.text
                                        font.family: Theme.font.mono
                                        font.pixelSize: Theme.fontSizes.mono.body ?? 12
                                        font.features: ({ "tnum": 1 })
                                        lineHeight: 1.0
                                        renderType: Text.NativeRendering
                                    }
                                }
                            }

                            NotifActions {
                                id: toastActions
                                Layout.fillWidth: true
                                Layout.topMargin: 4
                                notification: toastSlot.n
                                onReplyToggled: open => {
                                    if (toastSlot.n)
                                        root.openReplies = Object.assign({}, root.openReplies, { [toastSlot.n.id]: open });
                                }
                                onReplySubmitted: {
                                    const target = toastSlot.n;
                                    if (target)
                                        Qt.callLater(() => Notifications.hidePopup(target));
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
