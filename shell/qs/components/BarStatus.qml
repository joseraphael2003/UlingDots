import QtQuick
import QtQuick.Layouts
import qs.services

// The status items around the volume. While the volume changes, its display takes their place.
Item {
    id: root

    required property var bar
    required property var items
    property bool alignRight: false
    readonly property bool osd: Audio.osdVisible && !!bar.layout.items.volume

    implicitHeight: Theme.layout.island?.hitHeight ?? 20
    implicitWidth: osd ? display.implicitWidth : row.implicitWidth

    Behavior on implicitWidth {
        NumberAnimation {
            duration: Theme.motion.standard ?? 190
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Theme.curve("enter")
        }
    }

    RowLayout {
        id: row
        x: root.alignRight ? root.width - width : 0
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.layout.island?.gap ?? 8
        opacity: root.osd ? 0 : 1
        visible: opacity > 0.01

        Behavior on opacity {
            NumberAnimation {
                duration: root.osd ? (Theme.motion.exit ?? 110) : (Theme.motion.quick ?? 140)
            }
        }

        Repeater {
            model: root.items

            BarStatusItem {
                required property string modelData
                bar: root.bar
                item: modelData
                visible: !!root.bar.layout.items[modelData]
                onReportsChanged: root.bar.report(reports)
            }
        }
    }

    VolumeOsdSegment {
        id: display
        x: root.alignRight ? root.width - width : 0
        anchors.verticalCenter: parent.verticalCenter
        opacity: root.osd ? 1 : 0
        visible: opacity > 0.01

        Behavior on opacity {
            NumberAnimation {
                duration: root.osd ? (Theme.motion.quick ?? 140) : (Theme.motion.exit ?? 110)
            }
        }
    }

    VolumeOsdHit {
        anchors.fill: display
        visible: root.osd
        bar: root.bar
    }
}
