import QtQuick
import qs.services

// Style-aware weather glyph.
// Dots: circular well + 13x13 dot pattern. Segmented: outlined symbol, no circle. Level: filled symbol on tile circle.
Item {
    id: root

    property real size: 64
    property string iconName: "partly_cloudy_day"
    property var pattern: []
    property int cols: Theme.dots.grids?.tile ?? 13
    property int rows: Theme.dots.grids?.tile ?? 13
    property real pitch: Theme.dots.specs?.osd?.pitch ?? 5
    property real dotSize: Theme.dots.specs?.osd?.size ?? 3
    property int revision: 0
    property string style: Theme.style

    implicitWidth: size
    implicitHeight: size

    Loader {
        anchors.fill: parent
        sourceComponent: root.style === "segmented" ? segmentedComp
            : root.style === "level" ? levelComp
            : dotsComp
    }

    Component {
        id: dotsComp

        Rectangle {
            radius: width / 2
            color: Theme.color.well
            border.width: Theme.hairlineWidth
            border.color: Theme.color.divider

            DotGrid {
                anchors.centerIn: parent
                cols: root.cols
                rows: root.rows
                pitch: root.pitch
                dotSize: root.dotSize
                circleMask: true
                round: true
                revision: root.revision
                lit: (x, y) => {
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
        id: segmentedComp

        Item {
            Icon {
                anchors.centerIn: parent
                name: root.iconName
                size: Math.round(root.size * (Theme.component.styles?.weather?.segmentedScale ?? 0.72))
                fill: 0
                weight: Theme.iconWeight - 100
                color: Theme.color.text
            }
        }
    }

    Component {
        id: levelComp

        Rectangle {
            radius: width / 2
            color: Theme.color.tile

            Icon {
                anchors.centerIn: parent
                name: root.iconName
                size: Math.round(root.size * (Theme.component.styles?.weather?.levelScale ?? 0.56))
                fill: 1
                color: Theme.color.text
            }
        }
    }
}
