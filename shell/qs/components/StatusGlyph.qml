import QtQuick
import qs.services

// Style-aware status / empty-state glyph.
// Dots: dot-matrix pattern (optionally inside a well circle or rounded box).
// Segmented / Level: matching Material symbol (plain).
Item {
    id: root

    property real size: 36
    property string iconName: "info"
    property color iconColor: Theme.color.text
    property real iconScale: 0.56

    property var pattern: []
    property bool errorX: false
    property int cols: Theme.dots.grids?.status ?? 9
    property int rows: Theme.dots.grids?.status ?? 9
    property real pitch: Theme.dots.specs?.status?.pitch ?? 3
    property real dotSize: Theme.dots.specs?.status?.size ?? 2
    property bool circleMask: false
    property bool round: false
    property bool well: true
    property real wellRadius: Theme.radius.control ?? 8
    property bool wellBorder: false
    property int revision: 0

    implicitWidth: size
    implicitHeight: size

    Loader {
        anchors.fill: parent
        sourceComponent: Theme.style === "dots" ? dotsComp : symbolComp
    }

    Component {
        id: dotsComp

        Rectangle {
            radius: root.wellRadius
            color: root.well ? Theme.color.well : "transparent"
            border.width: root.wellBorder ? Theme.hairlineWidth : 0
            border.color: root.wellBorder ? Theme.color.divider : "transparent"

            DotGrid {
                anchors.centerIn: parent
                cols: root.cols
                rows: root.rows
                pitch: root.pitch
                dotSize: root.dotSize
                circleMask: root.circleMask
                round: root.round
                revision: root.revision
                lit: (x, y) => {
                    if (root.errorX)
                        return (y >= 1 && y <= 7 && (x === y || x === 8 - y)) ? Theme.color.error : 0;
                    const ch = root.pattern[y]?.[x] ?? ".";
                    if (ch === "@")
                        return 1;
                    if (ch === "#")
                        return 2;
                    if (ch === "+")
                        return Theme.color.textSecondary;
                    return 0;
                }
            }
        }
    }

    Component {
        id: symbolComp

        Item {
            Icon {
                anchors.centerIn: parent
                name: root.iconName
                size: Math.round(root.size * root.iconScale)
                fill: Theme.style === "level" ? 1 : 0
                color: root.iconColor
            }
        }
    }
}
