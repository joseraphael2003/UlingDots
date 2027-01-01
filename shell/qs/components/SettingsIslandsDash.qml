import QtQuick
import qs.services

// Crisp 1 px dashed rounded-rectangle outline for inactive item chips and the "+ New island" ghost pill.
Canvas {
    id: root

    property real radius: Theme.radius.control ?? 8
    property color strokeColor: Theme.color.hairlineFocus
    property real dashLength: 3
    property real gapLength: 3

    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()
    onRadiusChanged: requestPaint()
    onStrokeColorChanged: requestPaint()

    Connections {
        target: Theme
        function onTChanged() {
            root.requestPaint();
        }
    }

    onPaint: {
        const ctx = getContext("2d");
        ctx.reset();
        const lw = Math.max(1, Theme.hairlineWidth);
        const half = lw / 2;
        const w = Math.max(0, width - lw);
        const h = Math.max(0, height - lw);
        const r = Math.min(radius, w / 2, h / 2);
        if (w <= 0 || h <= 0)
            return;
        ctx.strokeStyle = strokeColor.toString();
        ctx.lineWidth = lw;
        ctx.setLineDash([dashLength, gapLength]);
        ctx.beginPath();
        ctx.moveTo(half + r, half);
        ctx.lineTo(half + w - r, half);
        ctx.arcTo(half + w, half, half + w, half + r, r);
        ctx.lineTo(half + w, half + h - r);
        ctx.arcTo(half + w, half + h, half + w - r, half + h, r);
        ctx.lineTo(half + r, half + h);
        ctx.arcTo(half, half + h, half, half + h - r, r);
        ctx.lineTo(half, half + r);
        ctx.arcTo(half, half, half + r, half, r);
        ctx.closePath();
        ctx.stroke();
    }
}
