import QtQuick
import QtQuick.Layouts
import qs.services

// Well-backed segmented control matching .seg-group / .seg-btn in shared.css.
// Model: [{ id: string, label: string, icon?: string, dot?: bool, enabled?: bool }]
Rectangle {
    id: root

    property var model: []
    property string activeId: ""
    property bool enabled: true

    signal selected(string id)

    property bool _quietFocus: false // focus came from a click or from opening a popup: no ring until a key is used
    readonly property real pad: Theme.component.controlCenter?.segPad ?? 3
    readonly property real segH: Theme.component.controlCenter?.segHeight ?? 26

    function focusActive() {
        _quietFocus = true;
        let fallback = null;
        for (let i = 0; i < segRepeater.count; ++i) {
            const item = segRepeater.itemAt(i);
            if (!item || !item.segEnabled)
                continue;
            if (item.modelData.id === activeId) {
                item.forceActiveFocus();
                return;
            }
            if (!fallback)
                fallback = item;
        }
        if (fallback)
            fallback.forceActiveFocus();
    }

    function moveFocus(fromIndex, delta) {
        const count = segRepeater.count;
        if (count === 0)
            return;
        for (let step = 1; step <= count; ++step) {
            const idx = (fromIndex + delta * step + count * step) % count;
            const item = segRepeater.itemAt(idx);
            if (item && item.segEnabled) {
                item.forceActiveFocus();
                root.selected(item.modelData.id);
                return;
            }
        }
    }

    implicitHeight: segH + pad * 2
    radius: Theme.radius.control ?? 8
    color: Theme.color.well
    border.width: Theme.hairlineWidth
    border.color: Theme.color.divider

    RowLayout {
        anchors {
            fill: parent
            margins: root.pad
        }
        spacing: 4

        Repeater {
            id: segRepeater
            model: root.model

            Rectangle {
                id: segBtn
                required property var modelData
                required property int index
                readonly property bool isActive: modelData.id === root.activeId
                readonly property bool segEnabled: root.enabled && (modelData.enabled !== false)
                readonly property bool hovered: segMouse.containsMouse

                Layout.fillWidth: true
                implicitHeight: root.segH
                radius: Theme.component.controlCenter?.segRadius ?? 6
                opacity: 1.0
                activeFocusOnTab: segEnabled
                color: !segEnabled
                    ? "transparent"
                    : isActive
                        ? Theme.color.accent
                        : (hovered ? Theme.color.hover : "transparent")
                border.width: (segBtn.activeFocus && !root._quietFocus) ? Theme.hairlineWidth : 0
                border.color: segBtn.isActive ? Theme.color.text : Theme.color.accent

                Keys.onTabPressed: event => { root._quietFocus = false; event.accepted = false; }
                Keys.onBacktabPressed: event => { root._quietFocus = false; event.accepted = false; }
                Accessible.role: Accessible.PageTab
                Accessible.name: modelData.label ?? ""
                Accessible.selected: isActive
                Accessible.onPressAction: if (segEnabled) root.selected(modelData.id)

                Keys.onLeftPressed: event => {
                    event.accepted = true;
                    root._quietFocus = false;
                    root.moveFocus(segBtn.index, -1);
                }
                Keys.onRightPressed: event => {
                    event.accepted = true;
                    root._quietFocus = false;
                    root.moveFocus(segBtn.index, 1);
                }
                Keys.onReturnPressed: event => {
                    if (!event.isAutoRepeat && segBtn.segEnabled) {
                        event.accepted = true;
                        root._quietFocus = false;
                        root.selected(segBtn.modelData.id);
                    }
                }
                Keys.onEnterPressed: event => {
                    if (!event.isAutoRepeat && segBtn.segEnabled) {
                        event.accepted = true;
                        root._quietFocus = false;
                        root.selected(segBtn.modelData.id);
                    }
                }
                Keys.onSpacePressed: event => {
                    if (!event.isAutoRepeat && segBtn.segEnabled) {
                        event.accepted = true;
                        root._quietFocus = false;
                        root.selected(segBtn.modelData.id);
                    }
                }

                Behavior on color {
                    ColorAnimation {
                        duration: Theme.motion.instant ?? 80
                    }
                }

                RowLayout {
                    anchors.centerIn: parent
                    spacing: 6

                    Icon {
                        visible: !!(segBtn.modelData.icon && segBtn.modelData.icon.length > 0)
                        name: segBtn.modelData.icon ?? ""
                        size: 14
                        fill: segBtn.isActive && segBtn.segEnabled ? 1 : 0
                        color: !segBtn.segEnabled ? Theme.color.textMuted
                            : segBtn.isActive ? Theme.color.textOnAccent : Theme.color.textSecondary
                    }

                    LedDot {
                        visible: segBtn.modelData.dot === true
                        active: segBtn.segEnabled
                        activeColor: segBtn.isActive ? Theme.color.textOnAccent : Theme.color.accent
                    }

                    Text {
                        text: segBtn.modelData.label ?? ""
                        textFormat: Text.PlainText
                        color: !segBtn.segEnabled ? Theme.color.textMuted
                            : segBtn.isActive ? Theme.color.textOnAccent : Theme.color.textSecondary
                        font.family: Theme.font.ui
                        font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                        lineHeight: 1.0
                        renderType: Text.NativeRendering
                    }
                }

                MouseArea {
                    id: segMouse
                    anchors.fill: parent
                    enabled: segBtn.segEnabled
                    hoverEnabled: true
                    cursorShape: segBtn.segEnabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: {
                        root._quietFocus = true;
                        segBtn.forceActiveFocus();
                        root.selected(segBtn.modelData.id);
                    }
                }
            }
        }
    }
}
