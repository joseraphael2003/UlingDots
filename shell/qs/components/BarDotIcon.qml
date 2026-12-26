import QtQuick
import qs.services

// Dot-matrix icon in the same 18 px slot as the island's Material glyphs (iconSizes.bar),
// drawn with the barIcon dot spec so it reads as large as a glyph.
Item {
    implicitWidth: Theme.iconSizes.bar ?? 18
    implicitHeight: implicitWidth

    property alias cols: grid.cols
    property alias rows: grid.rows
    property alias lit: grid.lit
    property alias revision: grid.revision

    DotGrid {
        id: grid
        anchors.centerIn: parent
        pitch: Theme.dots.specs?.barIcon?.pitch ?? 5
        dotSize: Theme.dots.specs?.barIcon?.size ?? 3
        round: false
    }
}
