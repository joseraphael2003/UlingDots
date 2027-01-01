import QtQuick
import qs.services

// Small thumbnail of a wallpaper file ("" shows an image glyph).
Rectangle {
    id: root

    required property string path

    implicitWidth: Theme.component.settings?.wallpaperPreviewWidth ?? 64
    implicitHeight: Theme.component.settings?.wallpaperPreviewHeight ?? 36
    radius: Theme.radius.control ?? 8
    color: Theme.color.well
    border.width: Theme.hairlineWidth
    border.color: Theme.color.hairline
    clip: true

    Image {
        id: image
        anchors.fill: parent
        source: root.path ? "file://" + root.path.split("/").map(encodeURIComponent).join("/") : ""
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: false
        smooth: true
        sourceSize.width: root.implicitWidth * 2
        sourceSize.height: root.implicitHeight * 2
    }

    // Drawn over the picture so its edge stays visible on a light surface.
    Rectangle {
        anchors.fill: parent
        visible: Theme.mode === "light"
        radius: root.radius
        color: "transparent"
        border.width: Theme.hairlineWidth
        border.color: Theme.color.hairline
    }

    Icon {
        anchors.centerIn: parent
        visible: image.status !== Image.Ready
        name: "image"
        size: Theme.iconSizes.menu ?? 16
        color: Theme.color.textMuted
    }
}
