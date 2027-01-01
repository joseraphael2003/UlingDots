import QtQuick
import QtQuick.Layouts
import qs.services

// One item of an island (or the status items around the volume) with the divider in front of it.
RowLayout {
    id: root

    required property var modelData // item ids
    property var bar
    property var shape // this island in bar.layout.islands

    readonly property string first: modelData.find(item => bar.layout.items[item]) ?? ""
    readonly property var place: bar.layout.items[first] ?? null
    readonly property var reports: loader.item?.reports ?? null

    onReportsChanged: {
        if (reports)
            bar.report(reports);
    }

    visible: place !== null
    spacing: 0
    Layout.preferredHeight: bar.islandHeight

    VDivider {
        visible: root.place?.divider ?? false
        Layout.leftMargin: root.place?.gap ?? 0
    }

    Loader {
        id: loader
        Layout.leftMargin: root.place?.gap ?? 0
        Layout.rightMargin: root.modelData.includes(root.shape?.last ?? "") ? root.shape.padRight : 0
        // Whole pixels: centring an odd height would put the clock's digits one pixel off.
        Layout.alignment: item?.topShift ? Qt.AlignTop : Qt.AlignVCenter
        Layout.topMargin: item?.topShift ? Math.floor((root.bar.islandHeight - item.implicitHeight - item.topShift) / 2) + item.topShift : 0
        sourceComponent: root.modelData.includes("volume") ? root.bar.parts.status : root.bar.parts[root.modelData[0]]
    }
}
