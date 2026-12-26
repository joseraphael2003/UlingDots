import QtQuick
import qs.services

// Dot-matrix primitive. Draws `cols` x `rows` square-pitched dots, snapped to physical pixels.
// lit(x, y) returns: 0 = unlit, 1 = accent, 2 = text (white tip), or a color string.
// Call requestPaint() (or change `revision`) when the data behind lit() changes.
Canvas {
    id: root

    property int cols: 1
    property int rows: 1
    property real pitch: 4
    property real dotSize: 2
    property bool circleMask: false
    property bool round: true
    property var lit: (x, y) => 0
    property int revision: 0

    property color unlitColor: Theme.color.dotUnlit
    property color accentColor: Theme.color.accent
    property color tipColor: Theme.color.text
    readonly property real dpr: Screen.devicePixelRatio || 1

    implicitWidth: (cols - 1) * pitch + dotSize
    implicitHeight: (rows - 1) * pitch + dotSize

    renderStrategy: Canvas.Cooperative
    onRevisionChanged: requestPaint()
    onColsChanged: requestPaint()
    onRowsChanged: requestPaint()
    onPitchChanged: requestPaint()
    onDotSizeChanged: requestPaint()
    onCircleMaskChanged: requestPaint()
    onRoundChanged: requestPaint()
    onLitChanged: requestPaint()
    onDprChanged: requestPaint()
    onUnlitColorChanged: requestPaint()
    onAccentColorChanged: requestPaint()
    onTipColorChanged: requestPaint()

    Connections {
        target: Theme
        function onReadyChanged() {
            root.requestPaint();
        }
        function onTChanged() {
            Qt.callLater(root.requestPaint);
        }
    }

    onPaint: {
        const ctx = getContext("2d");
        ctx.reset();
        const dpr = root.dpr;
        const snap = v => Math.round(v * dpr) / dpr;
        const cx = (cols - 1) / 2, cy = (rows - 1) / 2;
        const maxR = Math.min(cols, rows) / 2 - 0.1;
        for (let y = 0; y < rows; y++) {
            for (let x = 0; x < cols; x++) {
                if (circleMask && Math.hypot(x - cx, y - cy) > maxR)
                    continue;
                const v = lit(x, y);
                ctx.fillStyle = (v === 0 || v === null || v === undefined || v === false)
                    ? unlitColor
                    : v === 1 ? accentColor
                    : v === 2 ? tipColor
                    : v.toString();
                const px = snap(x * pitch), py = snap(y * pitch);
                if (round && dotSize > 2) {
                    ctx.beginPath();
                    ctx.arc(px + dotSize / 2, py + dotSize / 2, dotSize / 2, 0, Math.PI * 2);
                    ctx.fill();
                } else {
                    ctx.fillRect(px, py, dotSize, dotSize);
                }
            }
        }
    }
}
