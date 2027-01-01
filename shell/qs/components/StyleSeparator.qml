import QtQuick
import qs.services

// Style-aware vertical separator (3-dot column in Dots, hairline rule in Segmented / Level).
Item {
    id: root

    property int rows: 3
    property real pitch: Theme.dots.specs?.bar?.pitch ?? 4
    property real dotSize: Theme.dots.specs?.bar?.size ?? 2
    property color color: Theme.color.hairlineFocus

    implicitWidth: dotSize
    implicitHeight: (Math.max(1, rows) - 1) * pitch + dotSize

    Loader {
        anchors.centerIn: parent
        sourceComponent: Theme.style === "dots" ? dotsComp : lineComp
    }

    Component {
        id: dotsComp

        DotGrid {
            cols: 1
            rows: root.rows
            pitch: root.pitch
            dotSize: root.dotSize
            round: false
            lit: (x, y) => root.color
        }
    }

    Component {
        id: lineComp

        Rectangle {
            width: Theme.hairlineWidth
            height: root.implicitHeight
            color: root.color
        }
    }
}
