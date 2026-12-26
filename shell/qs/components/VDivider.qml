import QtQuick
import qs.services

// Vertical 1 px hairline divider inside top-bar islands.
Rectangle {
    implicitWidth: Theme.hairlineWidth
    implicitHeight: Theme.component.dividerHeight ?? 12
    color: Theme.color.divider
}
