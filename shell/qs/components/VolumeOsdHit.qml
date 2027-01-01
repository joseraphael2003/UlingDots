import QtQuick
import qs.services

MouseArea {
    required property var bar

    acceptedButtons: Qt.LeftButton
    cursorShape: Qt.PointingHandCursor
    onClicked: Audio.toggleMute()
    onWheel: ev => bar.handleVolumeWheel(ev)
}
