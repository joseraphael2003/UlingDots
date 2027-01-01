import QtQuick
import QtQuick.Layouts
import qs.services

// In-flow city search with keyboard-accessible result list.
// Designed as the reusable pattern for searchable pickers inside Settings sections.
ColumnLayout {
    id: root

    property string label: "City"
    property string note: ""
    property string savedText: ""
    property bool divider: false
    property string placeholderText: "Search city…"
    property bool fieldEnabled: Settings.ready
    property var results: []
    property string searchState: "idle" // "idle" | "searching" | "empty" | "error"
    property string statusError: ""

    property bool _open: false
    property int _highlightIndex: -1

    signal searchEdited(string text)
    signal resultChosen(var result)
    signal searchCancelled()

    readonly property var metrics: Theme.component.settings ?? ({})
    readonly property bool _showList: _open && results.length > 0
    readonly property bool _showSearching: _open && searchState === "searching"
    readonly property bool _showEmpty: _open && searchState === "empty" && results.length === 0
    readonly property bool _showError: _open && searchState === "error" && statusError.length > 0

    Layout.fillWidth: true
    spacing: 0

    function _syncFromSaved() {
        if (!_open)
            field.text = root.savedText;
    }

    function _moveHighlight(delta) {
        if (results.length === 0)
            return;
        if (_highlightIndex < 0)
            _highlightIndex = delta > 0 ? 0 : results.length - 1;
        else
            _highlightIndex = (_highlightIndex + delta + results.length) % results.length;
    }

    function _pick(index) {
        if (index < 0 || index >= results.length)
            return;
        const item = results[index];
        _open = false;
        _highlightIndex = -1;
        resultChosen(item);
        field.text = item?.name ?? root.savedText;
    }

    function _cancel() {
        _open = false;
        _highlightIndex = -1;
        field.text = root.savedText;
        searchCancelled();
    }

    onSavedTextChanged: _syncFromSaved()
    onResultsChanged: {
        if (results.length === 0)
            _highlightIndex = -1;
        else if (_highlightIndex >= results.length)
            _highlightIndex = results.length - 1;
    }

    Component.onCompleted: _syncFromSaved()

    SettingsRow {
        label: root.label
        note: root.note
        divider: root.divider

        SettingsField {
            id: field
            fieldName: root.label
            iconName: "search"
            clearable: true
            enabled: root.fieldEnabled
            placeholderText: root.placeholderText

            onTextEdited: {
                root._open = text.trim().length > 0;
                root._highlightIndex = -1;
                root.searchEdited(text);
            }

            onTextChanged: {
                if (text.length === 0 && activeFocus && root._open) {
                    root._open = false;
                    root._highlightIndex = -1;
                    root.searchCancelled();
                }
            }

            Keys.onDownPressed: event => {
                if (root._showList) {
                    root._moveHighlight(1);
                    event.accepted = true;
                }
            }

            Keys.onUpPressed: event => {
                if (root._showList) {
                    root._moveHighlight(-1);
                    event.accepted = true;
                }
            }

            Keys.onReturnPressed: event => {
                if (root._showList && root._highlightIndex >= 0)
                    root._pick(root._highlightIndex);
                event.accepted = true;
            }

            Keys.onEnterPressed: event => {
                if (root._showList && root._highlightIndex >= 0)
                    root._pick(root._highlightIndex);
                event.accepted = true;
            }

            Keys.onEscapePressed: event => {
                root._cancel();
                event.accepted = true;
            }
        }
    }

    Item {
        Layout.fillWidth: true
        Layout.bottomMargin: root.metrics.controlGap ?? 8
        visible: root._showSearching || root._showEmpty
        implicitHeight: statusText.implicitHeight

        Text {
            id: statusText
            width: parent.width
            text: root._showSearching ? "Searching…" : root.statusError
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            color: Theme.color.textSecondary
            font.family: Theme.font.ui
            font.pixelSize: Theme.fontSizes.ui.caption ?? 11
            Accessible.role: Accessible.StatusBar
            Accessible.name: text
        }
    }

    SettingsError {
        Layout.bottomMargin: root.metrics.controlGap ?? 8
        message: root._showError ? root.statusError : ""
    }

    Rectangle {
        id: listFrame
        Layout.fillWidth: true
        Layout.bottomMargin: root.metrics.controlGap ?? 8
        visible: root._showList
        implicitHeight: listCol.implicitHeight + 2 * (root.metrics.choicePopupPad ?? 4)
        radius: Theme.radius.control ?? 8
        color: Theme.color.well
        border.width: Theme.hairlineWidth
        border.color: Theme.color.hairline
        Accessible.role: Accessible.List
        Accessible.name: root.label + " search results"

        ColumnLayout {
            id: listCol
            anchors.fill: parent
            anchors.margins: root.metrics.choicePopupPad ?? 4
            spacing: root.metrics.pickerListGap ?? 2

            Repeater {
                model: root.results
                delegate: Item {
                    id: option
                    required property var modelData
                    required property int index

                    readonly property bool highlighted: root._highlightIndex === index
                    readonly property bool hovered: optionMouse.containsMouse
                    readonly property string entryName: String(modelData?.name ?? "")
                    readonly property string entrySubtitle: String(modelData?.subtitle ?? "")
                    readonly property string entryCoords: String(modelData?.coords ?? "")
                    readonly property bool showCoords: !!modelData?.showCoords

                    Layout.fillWidth: true
                    implicitHeight: Math.max(root.metrics.pickerRowHeight ?? 32, rowLayout.implicitHeight + 2 * (root.metrics.navGap ?? 4))

                    Accessible.role: Accessible.ListItem
                    Accessible.name: entryName
                        + (entrySubtitle ? ", " + entrySubtitle : "")
                        + (showCoords && entryCoords ? ", " + entryCoords : "")
                    Accessible.selected: highlighted
                    Accessible.onPressAction: root._pick(index)

                    Rectangle {
                        anchors.fill: parent
                        radius: Theme.radius.control ?? 8
                        color: (option.highlighted || option.hovered) ? Theme.color.hover : "transparent"
                        border.width: option.highlighted ? Theme.hairlineWidth : 0
                        border.color: Theme.color.accent
                    }

                    RowLayout {
                        id: rowLayout
                        anchors.fill: parent
                        anchors.leftMargin: root.metrics.navPadX ?? 8
                        anchors.rightMargin: root.metrics.navPadX ?? 8
                        spacing: root.metrics.controlGap ?? 8

                        Column {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            spacing: 1

                            Text {
                                width: parent.width
                                text: option.entryName
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                color: Theme.color.text
                                font.family: Theme.font.ui
                                font.pixelSize: Theme.fontSizes.ui.body ?? 13
                            }

                            Text {
                                width: parent.width
                                visible: option.entrySubtitle.length > 0
                                text: option.entrySubtitle
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                color: Theme.color.textSecondary
                                font.family: Theme.font.ui
                                font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                            }
                        }

                        Text {
                            visible: option.showCoords && option.entryCoords.length > 0
                            text: option.entryCoords
                            textFormat: Text.PlainText
                            color: Theme.color.textMuted
                            font.family: Theme.font.mono
                            font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                            font.features: ({ "tnum": 1 })
                        }
                    }

                    MouseArea {
                        id: optionMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root._pick(option.index)
                    }
                }
            }
        }
    }
}
