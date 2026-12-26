import QtQuick
import QtQuick.Layouts
import qs.services

// Edit-mode chrome drawn over a desktop widget tile inside WidgetLayer.
// Provides drag-to-move, size pills, remove button, and a missing-face placeholder label.
Item {
    id: root

    required property string widgetType
    required property string widgetLabel
    required property string widgetSize
    required property int col
    required property int row
    required property int cellStep
    required property var allowedSizes
    required property bool selected
    required property bool faceMissing

    property string statusNote: ""
    property bool dragging: false
    property real dragOffsetX: 0
    property real dragOffsetY: 0

    signal activated()
    signal dragStarted()
    signal dragMoved(int targetCol, int targetRow)
    signal dragFinished(int targetCol, int targetRow)
    signal dragCancelled()
    signal resizeRequested(string size)
    signal removeRequested()

    readonly property int dragThreshold: Theme.layout.dock?.dragThreshold ?? 6
    readonly property int pad: (Theme.space.unit ?? 4) * 2
    readonly property int pillHeight: Theme.component.button?.pillHeight ?? 24
    readonly property int pillPadX: Theme.component.button?.pillPadX ?? 10
    readonly property int controlGap: Theme.component.button?.gap ?? 6

    Rectangle {
        x: root.dragOffsetX
        y: root.dragOffsetY
        width: parent.width
        height: parent.height
        radius: Theme.radius.outer ?? 20
        color: root.dragging
            ? Theme.accentAlpha(0.10)
            : (dragArea.containsMouse ? Theme.accentAlpha(0.04) : "transparent")
        border.width: root.selected || root.dragging
            ? (Theme.component.snapPreview?.borderWidth ?? 2)
            : Theme.hairlineWidth
        border.color: root.selected || root.dragging
            ? Theme.color.accent
            : (dragArea.containsMouse ? Theme.color.hairlineFocus : Theme.color.hairline)

        Behavior on x {
            enabled: !root.dragging && !Theme.reducedMotion
            NumberAnimation { duration: Theme.motion.quick ?? 140; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.curve("enter") }
        }
        Behavior on y {
            enabled: !root.dragging && !Theme.reducedMotion
            NumberAnimation { duration: Theme.motion.quick ?? 140; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.curve("enter") }
        }
    }

    MouseArea {
        id: dragArea
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton
        cursorShape: root.dragging ? Qt.ClosedHandCursor : Qt.OpenHandCursor

        property real pressX: 0
        property real pressY: 0
        property int lastTargetCol: root.col
        property int lastTargetRow: root.row

        onPressed: ev => {
            root.activated();
            pressX = ev.x;
            pressY = ev.y;
            lastTargetCol = root.col;
            lastTargetRow = root.row;
        }

        onPositionChanged: ev => {
            if (!(ev.buttons & Qt.LeftButton))
                return;
            const dx = ev.x - pressX;
            const dy = ev.y - pressY;
            if (!root.dragging) {
                if (Math.hypot(dx, dy) < root.dragThreshold)
                    return;
                root.dragging = true;
                root.dragStarted();
            }
            root.dragOffsetX = dx;
            root.dragOffsetY = dy;
            const nextCol = root.col + Math.round(dx / Math.max(1, root.cellStep));
            const nextRow = root.row + Math.round(dy / Math.max(1, root.cellStep));
            if (nextCol !== lastTargetCol || nextRow !== lastTargetRow) {
                lastTargetCol = nextCol;
                lastTargetRow = nextRow;
                root.dragMoved(nextCol, nextRow);
            }
        }

        onReleased: ev => {
            if (ev.button !== Qt.LeftButton || !root.dragging)
                return;
            const targetCol = lastTargetCol;
            const targetRow = lastTargetRow;
            root.dragging = false;
            root.dragOffsetX = 0;
            root.dragOffsetY = 0;
            root.dragFinished(targetCol, targetRow);
        }

        onCanceled: {
            if (!root.dragging)
                return;
            root.dragging = false;
            root.dragOffsetX = 0;
            root.dragOffsetY = 0;
            root.dragCancelled();
        }
    }

    // Center fallback label when a widget face file does not exist yet.
    ColumnLayout {
        anchors.centerIn: parent
        spacing: (Theme.space.unit ?? 4)
        visible: root.faceMissing

        Text {
            Layout.alignment: Qt.AlignHCenter
            text: root.widgetLabel
            textFormat: Text.PlainText
            color: Theme.color.text
            font.family: Theme.font.ui
            font.pixelSize: Theme.fontSizes.ui.body ?? 13
            font.weight: Font.Medium
        }

        Text {
            Layout.alignment: Qt.AlignHCenter
            text: root.widgetSize.replace("x", "×")
            textFormat: Text.PlainText
            color: Theme.color.textMuted
            font.family: Theme.font.mono
            font.pixelSize: Theme.fontSizes.mono.caption ?? 10
            font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
        }
    }

    // Compact top controls: name pill on left, size pills + remove button on right.
    RowLayout {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: root.pad
        spacing: root.controlGap

        Rectangle {
            Layout.preferredHeight: root.pillHeight
            Layout.preferredWidth: labelText.implicitWidth + root.pillPadX * 2
            Layout.maximumWidth: Math.max(0, root.width - root.pad * 2 - controlsRow.implicitWidth - root.controlGap)
            visible: root.width >= (Theme.component.desktopWidgets?.cell ?? 144) * 1.4
            radius: Theme.radius.pill ?? 999
            color: Theme.color.tile
            border.width: Theme.hairlineWidth
            border.color: Theme.color.hairlineFocus

            Text {
                id: labelText
                anchors.centerIn: parent
                width: Math.min(implicitWidth, parent.width - root.pillPadX)
                text: root.widgetLabel
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: Theme.color.text
                font.family: Theme.font.mono
                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                renderType: Text.NativeRendering
            }
        }

        Item { Layout.fillWidth: true }

        RowLayout {
            id: controlsRow
            spacing: (Theme.space.unit ?? 4)

            Repeater {
                model: root.allowedSizes.length > 1 ? root.allowedSizes : []

                delegate: Rectangle {
                    id: sizePill
                    required property string modelData
                    readonly property bool current: modelData === root.widgetSize
                    readonly property bool accentActive: current && root.selected

                    Layout.preferredHeight: root.pillHeight
                    Layout.preferredWidth: sizeText.implicitWidth + (Theme.space.unit ?? 4) * 3
                    radius: Theme.radius.pill ?? 999
                    color: accentActive
                        ? Theme.color.accent
                        : (current || sizeArea.containsMouse ? Theme.color.hover : Theme.color.tile)
                    border.width: Theme.hairlineWidth
                    border.color: accentActive ? Theme.color.accent : Theme.color.hairlineFocus

                    Text {
                        id: sizeText
                        anchors.centerIn: parent
                        text: sizePill.modelData.replace("x", "×")
                        textFormat: Text.PlainText
                        color: sizePill.accentActive
                            ? Theme.color.textOnAccent
                            : (sizePill.current ? Theme.color.text : Theme.color.textSecondary)
                        font.family: Theme.font.mono
                        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                        renderType: Text.NativeRendering
                    }

                    MouseArea {
                        id: sizeArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            root.activated();
                            if (!sizePill.current)
                                root.resizeRequested(sizePill.modelData);
                        }
                    }
                }
            }

            Rectangle {
                id: removeBtn
                Layout.preferredWidth: root.pillHeight
                Layout.preferredHeight: root.pillHeight
                radius: Theme.radius.pill ?? 999
                color: removeArea.containsMouse ? Theme.color.error : Theme.color.tile
                border.width: Theme.hairlineWidth
                border.color: removeArea.containsMouse ? Theme.color.error : Theme.color.hairlineFocus

                Icon {
                    anchors.centerIn: parent
                    name: "close"
                    size: Theme.iconSizes.menu ?? 16
                    color: removeArea.containsMouse ? Theme.color.textOnAccent : Theme.color.textSecondary
                }

                MouseArea {
                    id: removeArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        root.activated();
                        root.removeRequested();
                    }
                }
            }
        }
    }

    // Brief status feedback when a resize or move does not fit.
    Rectangle {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: root.pad
        visible: root.statusNote.length > 0
        height: root.pillHeight
        width: noteRow.implicitWidth + root.pillPadX * 2
        radius: Theme.radius.pill ?? 999
        color: Theme.color.tile
        border.width: Theme.hairlineWidth
        border.color: Theme.color.error

        RowLayout {
            id: noteRow
            anchors.centerIn: parent
            spacing: Theme.space.unit ?? 4

            Icon {
                name: "error"
                size: Theme.component.desktopWidgets?.smallIconSize ?? 14
                color: Theme.color.error
            }

            Text {
                id: noteText
                text: root.statusNote
                textFormat: Text.PlainText
                color: Theme.color.text
                font.family: Theme.font.mono
                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                renderType: Text.NativeRendering
            }
        }
    }
}
