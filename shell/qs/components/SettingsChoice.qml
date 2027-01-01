import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as Basic
import qs.services

Basic.ComboBox {
    id: root
    required property string label
    required property var selectedValue
    // Appended to the shown value when it matches no model entry (e.g. "×" for a scale).
    property string valueSuffix: ""
    readonly property var metrics: Theme.component.settings ?? ({})
    signal selected(var value)

    // Models are plain { label, value } arrays; compare numbers with a tolerance so a
    // reported 1.0000001 still finds its "1×" entry.
    function _same(a, b) {
        if (typeof a === "number" && typeof b === "number")
            return Math.abs(a - b) < 0.0001;
        return a === b;
    }
    function _indexFor(val) {
        const items = root.model;
        if (!items || items.length === undefined)
            return -1;
        for (let i = 0; i < items.length; ++i) {
            if (_same(items[i].value, val))
                return i;
        }
        return -1;
    }
    function _labelFor(index) { return root.model[index].label; }
    function _valueFor(index) { return root.model[index].value; }

    textRole: "label"
    valueRole: "value"
    hoverEnabled: true
    currentIndex: _indexFor(selectedValue)
    // A new model (e.g. the monitor list arriving) resets currentIndex to 0 and
    // drops the binding; restore it once the ComboBox has settled.
    function _rebind() { currentIndex = Qt.binding(() => root._indexFor(root.selectedValue)); }
    displayText: currentIndex < 0 ? String(selectedValue) + valueSuffix : _labelFor(currentIndex)
    onActivated: index => {
        selected(_valueFor(index));
        _rebind();
    }
    Accessible.name: label
    property real _maxLabelWidth: 0
    TextMetrics {
        id: labelMetrics
        font: root.font
    }
    function _measureLabels() {
        let widest = 0;
        const items = root.model;
        if (items && items.length !== undefined) {
            for (let i = 0; i < items.length; ++i) {
                const item = items[i];
                const text = item && typeof item === "object" ? String(item.label ?? "") : String(item ?? "");
                labelMetrics.text = text;
                if (labelMetrics.advanceWidth > widest)
                    widest = labelMetrics.advanceWidth;
            }
        }
        labelMetrics.text = root.displayText;
        if (labelMetrics.advanceWidth > widest)
            widest = labelMetrics.advanceWidth;
        root._maxLabelWidth = widest;
    }
    Component.onCompleted: _measureLabels()
    onDisplayTextChanged: _measureLabels()
    onFontChanged: _measureLabels()
    onModelChanged: {
        Qt.callLater(_rebind);
        Qt.callLater(_measureLabels);
    }
    implicitWidth: Math.min(
        Math.round((metrics.sliderWidth ?? 200) * Theme.textScale),
        Math.max(
            Math.round((metrics.choiceWidth ?? 124) * Theme.textScale),
            Math.ceil(_maxLabelWidth) + (Theme.iconSizes.menu ?? 16) + (metrics.navPadX ?? 8) * 3
        )
    )
    implicitHeight: metrics.controlHeight ?? Theme.component.button?.height ?? 28
    font.family: Theme.font.ui
    font.pixelSize: Theme.fontSizes.ui.menu ?? 12
    palette.window: Theme.color.tile
    palette.base: Theme.color.well
    palette.button: Theme.color.well
    palette.buttonText: Theme.color.text
    palette.text: Theme.color.text
    palette.highlight: Theme.color.accent
    palette.highlightedText: Theme.color.textOnAccent

    HoverHandler { cursorShape: root.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor }

    rightPadding: 0 // the label below reserves the arrow; the base style would reserve it twice
    contentItem: Text {
        leftPadding: root.metrics.navPadX ?? 8
        rightPadding: (Theme.iconSizes.menu ?? 16) + (root.metrics.navPadX ?? 8) * 2
        text: root.displayText
        textFormat: Text.PlainText
        font: root.font
        color: !root.enabled ? Theme.color.textMuted
            : (root.currentIndex < 0 ? Theme.color.textSecondary : Theme.color.text)
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
    }

    background: Rectangle {
        radius: Theme.radius.control ?? 8
        color: root.hovered || root.down ? Theme.color.hover : Theme.color.well
        border.width: Theme.hairlineWidth
        border.color: root.activeFocus || root.popup.visible ? Theme.color.accent
            : (root.hovered ? Theme.color.hairlineFocus : Theme.color.hairline)
    }

    indicator: Icon {
        x: root.width - width - (root.metrics.navPadX ?? 8)
        y: (root.height - height) / 2
        width: implicitWidth
        height: implicitHeight
        name: "expand_more"
        size: Theme.iconSizes.menu ?? 16
        color: Theme.color.textSecondary
    }

    delegate: Basic.ItemDelegate {
        id: itemDel
        required property var modelData
        required property int index
        readonly property bool isCurrent: root.currentIndex === itemDel.index
        width: root.popup.contentItem ? root.popup.contentItem.width : root.width
        implicitHeight: root.metrics.choiceItemHeight ?? 28
        padding: 0
        leftPadding: root.metrics.navPadX ?? 8
        rightPadding: root.metrics.navPadX ?? 8
        hoverEnabled: true
        highlighted: root.highlightedIndex === itemDel.index

        HoverHandler { cursorShape: Qt.PointingHandCursor }

        contentItem: RowLayout {
            spacing: root.metrics.controlGap ?? 8

            Text {
                Layout.fillWidth: true
                text: itemDel.modelData?.label ?? String(itemDel.modelData ?? "")
                textFormat: Text.PlainText
                font: root.font
                color: itemDel.isCurrent || itemDel.hovered ? Theme.color.text : Theme.color.textSecondary
                verticalAlignment: Text.AlignVCenter
                elide: Text.ElideRight
            }

            Icon {
                visible: itemDel.isCurrent
                name: "check"
                size: Theme.iconSizes.menu ?? 16
                color: Theme.color.accent
            }
        }

        background: Rectangle {
            radius: Theme.component.controlCenter?.segRadius ?? 6
            color: itemDel.hovered || itemDel.highlighted || itemDel.down ? Theme.color.hover : "transparent"
        }
    }

    popup: Basic.Popup {
        y: root.height + (root.metrics.choicePopupGap ?? 4)
        width: root.width
        implicitHeight: Math.min(contentItem.implicitHeight + padding * 2, root.metrics.choicePopupMaxHeight ?? 240)
        padding: root.metrics.choicePopupPad ?? 4

        contentItem: ListView {
            clip: true
            implicitHeight: contentHeight
            model: root.popup.visible ? root.delegateModel : null
            currentIndex: root.highlightedIndex
            spacing: root.metrics.pickerListGap ?? 2
            boundsBehavior: Flickable.StopAtBounds
        }

        background: Rectangle {
            radius: Theme.radius.control ?? 8
            color: Theme.color.tile
            border.width: Theme.hairlineWidth
            border.color: Theme.color.hairlineFocus
        }
    }
}
