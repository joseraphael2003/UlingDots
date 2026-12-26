import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Widgets
import Quickshell.Services.Notifications
import qs.services

// Notification icon slot: shows notification.image if valid, else critical/transfer
// dot-matrix glyph (when showStatusGlyph), else appIcon / desktopEntry icon.
Item {
    id: root

    property var notification: null
    property real slotSize: Theme.component.toast?.iconSlot ?? 36
    property real iconSize: Theme.component.toast?.iconSize ?? 28
    property bool showStatusGlyph: true
    property bool hasProgress: false
    property bool allowImage: true
    property bool circular: false

    readonly property string rawImage: notification?.image ?? ""
    readonly property string imageSource: {
        if (!rawImage)
            return "";
        return rawImage.startsWith("/") ? ("file://" + rawImage) : rawImage;
    }
    readonly property bool useImage: allowImage && imageSource.length > 0 && thumb.status !== Image.Error
    readonly property bool critical: notification?.urgency === NotificationUrgency.Critical
    readonly property bool useErrorGlyph: !useImage && showStatusGlyph && critical
    readonly property bool useTransferGlyph: !useImage && showStatusGlyph && !critical && hasProgress
    readonly property string resolvedIconSource: {
        const appIcon = notification?.appIcon ?? "";
        const hintName = (notification?.desktopEntry || notification?.appName || "").trim();
        let entry = Windows.desktopEntryFor(hintName);
        if (!entry && hintName.length > 0) {
            const lower = hintName.toLowerCase();
            entry = Apps.all.find(e => (e.name ?? "").toLowerCase() === lower) ?? null;
        }
        const fallbackIcon = entry?.icon
            ? (entry.icon.startsWith("/") ? ("file://" + entry.icon) : Quickshell.iconPath(entry.icon, "dialog-information"))
            : Quickshell.iconPath("dialog-information", "application-x-executable");
        if (appIcon.startsWith("/"))
            return "file://" + appIcon;
        if (appIcon.length > 0) {
            const resolved = Quickshell.iconPath(appIcon, "");
            if (resolved && resolved.length > 0)
                return resolved;
        }
        return fallbackIcon;
    }

    readonly property var transferPattern: [
        ".........",
        "....@....",
        "....@....",
        "..@.@.@..",
        "...@@@...",
        "....@....",
        ".#######.",
        ".........",
        "........."
    ]

    implicitWidth: slotSize
    implicitHeight: slotSize

    // Notification thumbnail cropped with rounded corners.
    Item {
        anchors.fill: parent
        visible: root.useImage

        Image {
            id: thumb
            anchors.fill: parent
            source: root.imageSource
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            visible: false
        }

        Rectangle {
            id: thumbMask
            anchors.fill: parent
            radius: root.circular ? (Math.min(width, height) / 2) : (Theme.radius.control ?? 8)
            visible: false
            layer.enabled: true
        }

        MultiEffect {
            anchors.fill: parent
            source: thumb
            maskEnabled: true
            maskSource: thumbMask
        }
    }

    // Well-backed 9x9 dot-matrix status glyph (critical error or transfer progress).
    Rectangle {
        anchors.fill: parent
        visible: root.useErrorGlyph || root.useTransferGlyph
        radius: Theme.radius.control ?? 8
        color: Theme.color.well

        DotGrid {
            anchors.centerIn: parent
            cols: Theme.dots.grids?.status ?? 9
            rows: Theme.dots.grids?.status ?? 9
            pitch: Theme.dots.specs?.status?.pitch ?? 3
            dotSize: Theme.dots.specs?.status?.size ?? 2
            round: false
            revision: (root.useErrorGlyph ? 1 : 0) + (root.useTransferGlyph ? 2 : 0)
            lit: (x, y) => {
                if (root.useErrorGlyph)
                    return (y >= 1 && y <= 7 && (x === y || x === 8 - y)) ? Theme.color.error : 0;
                const ch = root.transferPattern[y]?.[x] ?? ".";
                if (ch === "@")
                    return 1;
                if (ch === "#")
                    return 2;
                return 0;
            }
        }
    }

    // Standard application icon.
    IconImage {
        anchors.centerIn: parent
        visible: !root.useImage && !root.useErrorGlyph && !root.useTransferGlyph
        implicitSize: root.iconSize
        source: root.resolvedIconSource
    }
}
