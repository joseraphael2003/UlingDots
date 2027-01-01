import QtQuick
import qs.services

// Style-aware 18 px top-bar icon slot (launcher 3x3, tray 2x2).
// Dots: pixel-identical DotGrid with barIcon spec. Segmented / Level: matching Material symbol.
Item {
    id: root

    implicitWidth: Theme.iconSizes.bar ?? 18
    implicitHeight: implicitWidth

    property int cols: 3
    property int rows: 3
    property var lit: (x, y) => 0
    property int revision: 0

    property string iconName: "apps"
    property color iconColor: Theme.color.text
    property real iconSize: Theme.iconSizes.menu ?? 16
    property real iconFill: Theme.t.icon?.axes?.FILL ?? 0

    Loader {
        anchors.centerIn: parent
        sourceComponent: Theme.style === "dots" ? dotsComp : symbolComp
    }

    Component {
        id: dotsComp

        DotGrid {
            cols: root.cols
            rows: root.rows
            pitch: Theme.dots.specs?.barIcon?.pitch ?? 5
            dotSize: Theme.dots.specs?.barIcon?.size ?? 3
            round: false
            lit: root.lit
            revision: root.revision
        }
    }

    Component {
        id: symbolComp

        Icon {
            name: root.iconName
            size: root.iconSize
            fill: root.iconFill
            color: root.iconColor
        }
    }
}
