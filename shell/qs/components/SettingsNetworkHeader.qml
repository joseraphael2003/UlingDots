import QtQuick
import qs.services

// PageHeader with the keyboard focus and name it does not have itself; the ring is on Back.
PageHeader {
    id: root

    signal backRequested()

    activeFocusOnTab: true
    backFocused: activeFocus

    Accessible.role: Accessible.Button
    Accessible.name: "Back to networks"
    Accessible.onPressAction: backRequested()
    Keys.onSpacePressed: backRequested()
    Keys.onReturnPressed: backRequested()
    Keys.onEnterPressed: backRequested()
    onBackClicked: backRequested()
}
