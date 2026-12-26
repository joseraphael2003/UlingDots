import QtQuick
import QtQuick.Effects
import qs.services

// Single-colour SVG mark tinted with `color`; the AI usage symbol when there is no file.
Item {
    id: root
    required property url source
    required property color color
    property real size: 14

    implicitWidth: size
    implicitHeight: size

    Image {
        id: mask
        readonly property real dpr: Screen.devicePixelRatio || 1
        anchors.fill: parent
        source: root.source
        sourceSize: Qt.size(Math.ceil(root.size * dpr), Math.ceil(root.size * dpr))
        visible: false
    }

    MultiEffect {
        visible: mask.status === Image.Ready
        anchors.fill: mask
        source: mask
        // Raise the black SVG to white before tinting; keep its alpha.
        brightness: 1
        colorization: 1
        colorizationColor: root.color
    }

    Icon {
        visible: mask.status !== Image.Ready
        anchors.centerIn: parent
        name: "token"
        size: root.size
        color: root.color
    }
}
