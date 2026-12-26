import QtQuick
import QtQuick.Layouts
import qs.services

// Horizontal 1 px hairline divider inside menus and popups.
Rectangle {
    Layout.fillWidth: true
    implicitHeight: Theme.hairlineWidth
    color: Theme.color.divider
}
