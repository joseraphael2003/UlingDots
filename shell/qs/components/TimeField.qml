import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import QtQuick.Controls.Basic as Basic
import QtQuick.Templates as T
import qs.services

// Time input with 30-minute dropdown list, keyboard/wheel ±15 min stepping, and 12/24h display.
// Always accepts and emits 24-hour "HH:MM".
Item {
    id: root

    property string fieldName: "Time"
    property string value: "00:00"
    property Item bounds: null // the list stays inside this item; default: the window
    property bool enabled: true

    signal timeCommitted(string nextValue)
    signal invalidInput(string message)

    readonly property var metrics: Theme.component.settings ?? ({})
    readonly property string displayText: formatDisplay(value)
    readonly property var slots: {
        const list = [];
        for (let m = 0; m < 1440; m += 30)
            list.push(formatMinutes(m));
        return list;
    }
    property int _wheelAccum: 0

    implicitWidth: Math.ceil(widthMetrics.advanceWidth) + (Theme.iconSizes.menu ?? 16) + (metrics.navPadX ?? 8) * 3
    implicitHeight: metrics.controlHeight ?? Theme.component.button?.height ?? 28
    opacity: enabled ? 1.0 : 0.45

    function pad2(n) {
        return String(n).padStart(2, "0");
    }

    function valid24(str) {
        return typeof str === "string" && /^([01][0-9]|2[0-3]):[0-5][0-9]$/.test(str);
    }

    function formatMinutes(total) {
        const wrapped = ((Math.round(total) % 1440) + 1440) % 1440;
        return pad2(Math.floor(wrapped / 60)) + ":" + pad2(wrapped % 60);
    }

    function parseToMinutes(raw) {
        const text = String(raw ?? "").trim();
        if (!text)
            return -1;
        const m12 = text.match(/^([0-9]{1,2})(?::([0-5][0-9]))?\s*([ap]\.?m\.?)$/i);
        if (m12) {
            const hRaw = Number(m12[1]);
            const mins = m12[2] !== undefined ? Number(m12[2]) : 0;
            if (hRaw < 1 || hRaw > 12)
                return -1;
            const isPm = m12[3].toLowerCase().startsWith("p");
            const h24 = (hRaw % 12) + (isPm ? 12 : 0);
            return h24 * 60 + mins;
        }
        const m24 = text.match(/^([0-9]{1,2}):([0-5][0-9])$/);
        if (m24) {
            const h = Number(m24[1]);
            const mins = Number(m24[2]);
            if (h < 0 || h > 23)
                return -1;
            return h * 60 + mins;
        }
        return -1;
    }

    function formatDisplay(hhmm) {
        if (!valid24(hhmm))
            return String(hhmm ?? "");
        if (!Settings.use12Hour)
            return hhmm;
        const parts = hhmm.split(":").map(Number);
        const h = parts[0];
        const m = parts[1];
        return String(h % 12 || 12) + ":" + pad2(m) + (h < 12 ? " AM" : " PM");
    }

    function _rebind() {
        field.text = Qt.binding(() => root.displayText);
    }

    function _stepMinutes(delta) {
        if (!root.enabled)
            return;
        const cur = parseToMinutes(field.text);
        const base = cur >= 0 ? cur : (valid24(root.value) ? parseToMinutes(root.value) : 0);
        const next = formatMinutes(base + delta);
        invalidInput("");
        if (next !== root.value)
            timeCommitted(next);
        _rebind();
    }

    // False if the text is not a time.
    function _commitText() {
        if (field.text === root.displayText)
            return true;
        const mins = parseToMinutes(field.text);
        if (mins < 0) {
            invalidInput(Settings.use12Hour
                ? "Enter a valid time (e.g. 10:00 PM)."
                : "Use 24-hour HH:MM format (e.g. 22:00).");
            _rebind();
            return false;
        }
        const hhmm = formatMinutes(mins);
        invalidInput("");
        if (hhmm !== root.value)
            timeCommitted(hhmm);
        _rebind();
        return true;
    }

    function _nearestSlotIndex() {
        const mins = valid24(root.value) ? parseToMinutes(root.value) : 0;
        return Math.max(0, Math.min(root.slots.length - 1, Math.round(mins / 30) % root.slots.length));
    }

    function _focusCurrentSlot() {
        const idx = _nearestSlotIndex();
        slotList.forceLayout();
        slotList.currentIndex = idx;
        slotList.positionViewAtIndex(idx, ListView.Center);
    }

    function _togglePopup() {
        if (!root.enabled)
            return;
        if (listPopup.visible) {
            listPopup.close();
            field.forceActiveFocus();
        } else {
            field.forceActiveFocus();
            listPopup.open();
        }
    }

    TextMetrics {
        id: widthMetrics
        font: field.font
        text: Settings.use12Hour ? "12:30 PM" : "23:59"
    }

    T.TextField {
        id: field
        anchors.fill: parent
        enabled: root.enabled
        text: root.displayText
        leftPadding: root.metrics.navPadX ?? 8
        rightPadding: (Theme.iconSizes.menu ?? 16) + (root.metrics.navPadX ?? 8) * 2
        topPadding: 0
        bottomPadding: 0
        verticalAlignment: TextInput.AlignVCenter
        activeFocusOnTab: root.enabled
        hoverEnabled: true
        selectByMouse: true
        font.family: Theme.font.mono
        font.pixelSize: Theme.fontSizes.mono.body ?? 12
        font.features: ({ "tnum": 1 })
        color: root.enabled ? Theme.color.text : Theme.color.textMuted
        selectionColor: Theme.color.accent
        selectedTextColor: Theme.color.textOnAccent

        // Called by PillButton, which takes no focus.
        function commitTyped() { return root._commitText(); }

        Accessible.role: Accessible.ComboBox
        Accessible.name: root.fieldName
        Accessible.description: root.displayText

        Keys.onUpPressed: event => {
            event.accepted = true;
            if (listPopup.visible) {
                slotList.currentIndex = Math.max(0, slotList.currentIndex - 1);
                slotList.positionViewAtIndex(slotList.currentIndex, ListView.Contain);
            } else {
                root._stepMinutes(15);
            }
        }
        Keys.onDownPressed: event => {
            event.accepted = true;
            if (listPopup.visible) {
                slotList.currentIndex = Math.min(root.slots.length - 1, slotList.currentIndex + 1);
                slotList.positionViewAtIndex(slotList.currentIndex, ListView.Contain);
            } else {
                root._stepMinutes(-15);
            }
        }
        Keys.onEscapePressed: event => {
            event.accepted = true;
            if (listPopup.visible) {
                listPopup.close();
                field.forceActiveFocus();
                return;
            }
            root._rebind();
            root.invalidInput("");
            focus = false;
        }
        Keys.onReturnPressed: event => {
            if (listPopup.visible && slotList.currentIndex >= 0 && slotList.currentIndex < root.slots.length) {
                event.accepted = true;
                const chosen = root.slots[slotList.currentIndex];
                listPopup.close();
                root.invalidInput("");
                if (chosen !== root.value)
                    root.timeCommitted(chosen);
                root._rebind();
                return;
            }
            event.accepted = false;
        }
        Keys.onEnterPressed: event => {
            if (listPopup.visible && slotList.currentIndex >= 0 && slotList.currentIndex < root.slots.length) {
                event.accepted = true;
                const chosen = root.slots[slotList.currentIndex];
                listPopup.close();
                root.invalidInput("");
                if (chosen !== root.value)
                    root.timeCommitted(chosen);
                root._rebind();
                return;
            }
            event.accepted = false;
        }

        onEditingFinished: root._commitText()
        onActiveFocusChanged: {
            if (!activeFocus && !listPopup.visible)
                root._commitText();
        }

        background: Rectangle {
            radius: Theme.radius.control ?? 8
            color: Theme.color.well
            border.width: Theme.hairlineWidth
            border.color: field.activeFocus || listPopup.visible ? Theme.color.accent
                : (field.hovered || chevronMouse.containsMouse ? Theme.color.hairlineFocus : Theme.color.hairline)
        }
    }

    Item {
        id: chevronBtn
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: (Theme.iconSizes.menu ?? 16) + (root.metrics.navPadX ?? 8) * 1.5

        Icon {
            anchors.centerIn: parent
            name: listPopup.visible ? "expand_less" : "expand_more"
            size: Theme.iconSizes.menu ?? 16
            color: chevronMouse.containsMouse ? Theme.color.text : Theme.color.textSecondary
        }

        MouseArea {
            id: chevronMouse
            anchors.fill: parent
            enabled: root.enabled
            hoverEnabled: true
            cursorShape: root.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: root._togglePopup()
        }
    }

    Timer {
        id: wheelReset
        interval: 400
        repeat: false
        onTriggered: root._wheelAccum = 0
    }

    // Wheel only steps while focused so scrolling the page works everywhere else.
    WheelHandler {
        enabled: root.enabled && field.activeFocus
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onWheel: event => {
            const dy = event.angleDelta.y;
            if (dy === 0 || Math.abs(event.angleDelta.x) > Math.abs(dy)) {
                event.accepted = false;
                return;
            }
            event.accepted = true;
            if ((root._wheelAccum > 0 && dy < 0) || (root._wheelAccum < 0 && dy > 0))
                root._wheelAccum = 0;
            root._wheelAccum += dy;
            wheelReset.restart();
            while (Math.abs(root._wheelAccum) >= 120) {
                root._stepMinutes(root._wheelAccum > 0 ? 15 : -15);
                root._wheelAccum -= (root._wheelAccum > 0 ? 1 : -1) * 120;
            }
        }
    }

    Basic.Popup {
        id: listPopup
        readonly property real _gap: root.metrics.choicePopupGap ?? 4
        readonly property real _maxH: root.metrics.choicePopupMaxHeight ?? 240
        property real _roomBelow: _maxH
        property real _roomAbove: 0
        property bool _flipUp: false

        function _placePopup() {
            const y0 = root.mapToItem(null, 0, 0).y;
            const top = root.bounds?.mapToItem(null, 0, 0).y ?? 8;
            const bottom = root.bounds ? top + root.bounds.height : (root.Window.window?.height ?? 600) - 8;
            const below = bottom - (y0 + root.height + _gap);
            const above = y0 - _gap - top;
            _roomBelow = below;
            _roomAbove = above;
            _flipUp = below < _maxH && above > below;
        }

        y: _flipUp ? -(implicitHeight + _gap) : root.height + _gap
        width: Math.max(root.width, Math.ceil(widthMetrics.advanceWidth) + (Theme.iconSizes.menu ?? 16) + (root.metrics.navPadX ?? 8) * 3)
        implicitHeight: Math.min(slotList.contentHeight + padding * 2, _maxH, Math.max(120, _flipUp ? _roomAbove : _roomBelow))
        padding: root.metrics.choicePopupPad ?? 4
        focus: false
        closePolicy: Basic.Popup.CloseOnEscape | Basic.Popup.CloseOnPressOutsideParent
        onAboutToShow: _placePopup()
        onOpened: {
            _placePopup();
            root._focusCurrentSlot();
            Qt.callLater(root._focusCurrentSlot);
        }

        contentItem: ListView {
            id: slotList
            clip: true
            model: root.slots
            spacing: root.metrics.pickerListGap ?? 2
            boundsBehavior: Flickable.StopAtBounds
            Keys.onEscapePressed: event => {
                event.accepted = true;
                listPopup.close();
                field.forceActiveFocus();
            }

            Basic.ScrollBar.vertical: Basic.ScrollBar {
                id: slotBar
                policy: Basic.ScrollBar.AsNeeded
                visible: size < 0.999
                hoverEnabled: true
                contentItem: Rectangle {
                    implicitWidth: root.metrics.scrollBarWidth ?? 4
                    radius: Theme.radius.pill ?? 999
                    color: Theme.color.textMuted
                    opacity: slotBar.active || slotBar.hovered ? (root.metrics.scrollBarOpacity ?? 0.55) : 0.25
                    Behavior on opacity { NumberAnimation { duration: Theme.motion.quick ?? 140 } }
                }
                background: null
            }

            delegate: Basic.ItemDelegate {
                id: slotItem
                required property string modelData
                required property int index
                readonly property bool isCurrent: root.value === modelData

                width: slotList.width
                implicitHeight: root.metrics.choiceItemHeight ?? 28
                padding: 0
                leftPadding: root.metrics.navPadX ?? 8
                rightPadding: root.metrics.navPadX ?? 8
                hoverEnabled: true
                highlighted: slotList.currentIndex === index

                HoverHandler { cursorShape: Qt.PointingHandCursor }

                onClicked: {
                    listPopup.close();
                    root.invalidInput("");
                    if (slotItem.modelData !== root.value)
                        root.timeCommitted(slotItem.modelData);
                    root._rebind();
                    field.forceActiveFocus();
                }

                contentItem: RowLayout {
                    spacing: root.metrics.controlGap ?? 8

                    Text {
                        Layout.fillWidth: true
                        text: root.formatDisplay(slotItem.modelData)
                        textFormat: Text.PlainText
                        font.family: Theme.font.mono
                        font.pixelSize: Theme.fontSizes.mono.body ?? 12
                        font.features: ({ "tnum": 1 })
                        color: slotItem.isCurrent || slotItem.hovered ? Theme.color.text : Theme.color.textSecondary
                        verticalAlignment: Text.AlignVCenter
                        elide: Text.ElideRight
                    }

                    Icon {
                        visible: slotItem.isCurrent
                        name: "check"
                        size: Theme.iconSizes.menu ?? 16
                        color: Theme.color.accent
                    }
                }

                background: Rectangle {
                    radius: Theme.component.controlCenter?.segRadius ?? 6
                    color: slotItem.hovered || slotItem.highlighted || slotItem.down ? Theme.color.hover : "transparent"
                }
            }
        }

        background: Rectangle {
            radius: Theme.radius.control ?? 8
            color: Theme.color.tile
            border.width: Theme.hairlineWidth
            border.color: Theme.color.hairlineFocus
        }
    }
}
