import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Layouts
import qs.services

// In-flow searchable font picker using a virtualized ListView.
// Follows the SettingsWeatherSearch pattern: hover only colours a row,
// Up/Down select for Enter, Esc closes without applying.
ColumnLayout {
    id: root

    required property string role // "ui" | "hero" | "numeral" | "mono"
    required property string label
    property string setFamily: ""
    property string overrideFamily: ""
    property bool isInstalled: true
    property bool open: false
    property bool controlsEnabled: Settings.ready
    property bool divider: true
    property var families: []
    property bool loading: false
    property string loadError: ""

    property string _query: ""
    property int _highlightIndex: -1

    signal toggleRequested()
    signal chosen(string family)
    signal closeRequested()

    readonly property var metrics: Theme.component.settings ?? ({})
    readonly property string plainSetFamily: String(setFamily ?? "").replace(/\s+(?:Variable|Var)$/i, "").trim()
    readonly property bool hasOverride: overrideFamily.length > 0
    readonly property bool missingOverride: hasOverride && !isInstalled

    readonly property string summaryNote: {
        if (!hasOverride)
            return plainSetFamily ? ("From set · " + plainSetFamily) : "From set";
        if (!isInstalled)
            return overrideFamily + " is not installed";
        return overrideFamily;
    }

    readonly property var filteredEntries: {
        const q = _query.trim().toLowerCase();
        const out = [];
        const defaultMatches = !q
            || "from set".indexOf(q) >= 0
            || plainSetFamily.toLowerCase().indexOf(q) >= 0;
        if (defaultMatches) {
            out.push({
                value: "",
                label: "From set",
                sublabel: plainSetFamily,
                isDefault: true,
                isSymbol: false
            });
        }
        const list = Array.isArray(families) ? families : [];
        for (let i = 0; i < list.length; ++i) {
            const name = list[i];
            if (typeof name !== "string" || !name)
                continue;
            if (q && name.toLowerCase().indexOf(q) < 0)
                continue;
            out.push({
                value: name,
                label: name,
                sublabel: "",
                isDefault: false,
                isSymbol: _isSymbolFont(name)
            });
        }
        return out;
    }

    Layout.fillWidth: true
    spacing: 0

    function _isSymbolFont(name) {
        return /\b(?:symbol|symbols|emoji|dingbat|dingbats|icon|icons|awesome|material|wingdings|webdings|braille|music|math|glyph|glyphs|devicons|octicons|codicon|weather)\b/i.test(name);
    }

    function _moveHighlight(delta) {
        const count = filteredEntries.length;
        if (count === 0)
            return;
        if (_highlightIndex < 0)
            _highlightIndex = delta > 0 ? 0 : count - 1;
        else
            _highlightIndex = (_highlightIndex + delta + count) % count;
        fontList.positionViewAtIndex(_highlightIndex, ListView.Contain);
    }

    function _applyEntry(index) {
        if (index < 0 || index >= filteredEntries.length)
            return;
        const entry = filteredEntries[index];
        _query = "";
        _highlightIndex = -1;
        chosen(entry.value);
    }

    onOpenChanged: {
        if (open) {
            _query = "";
            _highlightIndex = -1;
            searchField.text = "";
            Qt.callLater(() => searchField.forceActiveFocus());
        } else {
            _query = "";
            _highlightIndex = -1;
        }
    }

    onFilteredEntriesChanged: {
        if (filteredEntries.length === 0)
            _highlightIndex = -1;
        else if (_highlightIndex >= filteredEntries.length)
            _highlightIndex = filteredEntries.length - 1;
    }

    SettingsRow {
        label: root.label
        note: root.summaryNote
        divider: root.divider

        SettingsAction {
            visible: root.missingOverride
            text: "From set"
            enabled: root.controlsEnabled
            onClicked: root.chosen("")
        }

        SettingsAction {
            text: root.open ? "Close" : "Change"
            iconName: root.open ? "expand_less" : "expand_more"
            enabled: root.controlsEnabled
            onClicked: root.toggleRequested()
        }
    }

    ColumnLayout {
        Layout.fillWidth: true
        Layout.bottomMargin: root.metrics.controlGap ?? 8
        visible: root.open
        spacing: root.metrics.pickerListGap ?? 2

        SettingsField {
            id: searchField
            Layout.fillWidth: true
            Layout.bottomMargin: root.metrics.navGap ?? 4
            fieldName: root.label + " font search"
            iconName: "search"
            clearable: true
            enabled: root.controlsEnabled
            placeholderText: "Filter fonts…"

            onTextEdited: {
                root._query = text;
                root._highlightIndex = -1;
                fontList.contentY = fontList.originY;
            }

            onTextChanged: {
                if (text.length === 0 && root._query.length > 0) {
                    root._query = "";
                    root._highlightIndex = -1;
                    fontList.contentY = fontList.originY;
                }
            }

            Keys.onDownPressed: event => {
                if (root.filteredEntries.length > 0) {
                    root._moveHighlight(1);
                    event.accepted = true;
                }
            }

            Keys.onUpPressed: event => {
                if (root.filteredEntries.length > 0) {
                    root._moveHighlight(-1);
                    event.accepted = true;
                }
            }

            Keys.onReturnPressed: event => {
                if (root._highlightIndex >= 0 && root._highlightIndex < root.filteredEntries.length)
                    root._applyEntry(root._highlightIndex);
                event.accepted = true;
            }

            Keys.onEnterPressed: event => {
                if (root._highlightIndex >= 0 && root._highlightIndex < root.filteredEntries.length)
                    root._applyEntry(root._highlightIndex);
                event.accepted = true;
            }

            Keys.onEscapePressed: event => {
                root.closeRequested();
                event.accepted = true;
            }
        }

        Item {
            Layout.fillWidth: true
            visible: root.loading || (root.loadError.length === 0 && root.filteredEntries.length === 0)
            implicitHeight: statusText.implicitHeight + (root.metrics.navGap ?? 4)

            Text {
                id: statusText
                width: parent.width
                text: root.loading ? "Loading installed fonts…" : "No matching fonts found."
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
            message: root.loadError
        }

        Rectangle {
            Layout.fillWidth: true
            visible: !root.loading && root.filteredEntries.length > 0
            readonly property real pad: root.metrics.choicePopupPad ?? 4
            readonly property real maxH: Math.round((root.metrics.pickerMaxHeight ?? 202) * Theme.textScale)
            implicitHeight: Math.min(maxH, fontList.contentHeight) + 2 * pad
            radius: Theme.radius.control ?? 8
            color: Theme.color.well
            border.width: Theme.hairlineWidth
            border.color: Theme.color.hairline
            clip: true

            Accessible.role: Accessible.List
            Accessible.name: root.label + " font options"

            ListView {
                id: fontList
                anchors.fill: parent
                anchors.margins: parent.pad
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                spacing: root.metrics.pickerListGap ?? 2
                model: root.filteredEntries

                Controls.ScrollBar.vertical: Controls.ScrollBar {
                    id: listBar
                    policy: Controls.ScrollBar.AsNeeded
                    visible: size < 0.999
                    hoverEnabled: true
                    contentItem: Rectangle {
                        implicitWidth: root.metrics.scrollBarWidth ?? 4
                        radius: Theme.radius.pill ?? 999
                        color: Theme.color.textMuted
                        opacity: listBar.active || listBar.hovered ? (root.metrics.scrollBarOpacity ?? 0.55) : 0.25
                        Behavior on opacity { NumberAnimation { duration: Theme.motion.quick ?? 140 } }
                    }
                    background: null
                }

                delegate: Item {
                    id: option
                    required property var modelData
                    required property int index

                    readonly property bool highlighted: root._highlightIndex === index
                    readonly property bool hovered: optionMouse.containsMouse
                    readonly property bool selected: modelData.isDefault
                        ? !root.hasOverride
                        : root.overrideFamily === modelData.value
                    readonly property string entryLabel: String(modelData.label ?? "")
                    readonly property string entrySublabel: String(modelData.sublabel ?? "")
                    readonly property bool isSymbol: !!modelData.isSymbol

                    width: ListView.view.width - (listBar.visible ? (root.metrics.scrollBarWidth ?? 4) + (root.metrics.navGap ?? 4) : 0)
                    height: Math.max(root.metrics.pickerRowHeight ?? 32, Math.round((Theme.fontSizes.ui.body ?? 13) + 2 * (root.metrics.navGap ?? 4) + 6))

                    Accessible.role: Accessible.ListItem
                    Accessible.name: entryLabel + (entrySublabel ? " (" + entrySublabel + ")" : "")
                    Accessible.selected: highlighted || selected
                    Accessible.onPressAction: root._applyEntry(index)

                    Rectangle {
                        anchors.fill: parent
                        radius: Theme.radius.control ?? 8
                        color: (option.highlighted || option.hovered) ? Theme.color.hover : "transparent"
                        border.width: option.highlighted ? Theme.hairlineWidth : 0
                        border.color: Theme.color.accent
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: root.metrics.navPadX ?? 8
                        anchors.rightMargin: root.metrics.navPadX ?? 8
                        spacing: root.metrics.controlGap ?? 8

                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: option.entryLabel
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            color: Theme.color.text
                            font.family: (option.modelData.isDefault || option.isSymbol)
                                ? Theme.font.ui
                                : option.modelData.value
                            font.pixelSize: Theme.fontSizes.ui.body ?? 13
                        }

                        Text {
                            visible: option.entrySublabel.length > 0
                            text: option.entrySublabel
                            textFormat: Text.PlainText
                            color: Theme.color.textMuted
                            font.family: Theme.font.ui
                            font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                            elide: Text.ElideRight
                            Layout.maximumWidth: Math.round(parent.width * 0.4)
                        }

                        Text {
                            visible: option.isSymbol
                            text: "Aa"
                            textFormat: Text.PlainText
                            color: Theme.color.textSecondary
                            font.family: option.modelData.value
                            font.pixelSize: Theme.fontSizes.ui.body ?? 13
                        }

                        Icon {
                            visible: option.selected
                            name: "check"
                            size: Theme.iconSizes.menu ?? 16
                            color: Theme.color.accent
                        }
                    }

                    MouseArea {
                        id: optionMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root._applyEntry(option.index)
                    }
                }
            }
        }
    }
}
