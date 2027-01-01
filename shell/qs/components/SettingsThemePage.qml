import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.services

// Drill-in subpage for Advanced theme: built-in schemes (read-only), own saved themes,
// 5-colour live editor with contrast checks & Fix, import/export (file or clipboard).
ColumnLayout {
    id: root

    property var guard: null
    signal backRequested()

    readonly property var sm: Theme.component.settings ?? ({})
    readonly property var am: Theme.component.appearance ?? ({})
    readonly property string themeScript: Quickshell.shellDir + "/../../scripts/theme.py"
    readonly property var schemeIds: Object.keys(Theme.schemes)
    readonly property var colorFields: [
        { key: "accent", label: "Accent", note: "Selected items and active controls" },
        { key: "surface", label: "Surface", note: "Panels, islands and popups" },
        { key: "tile", label: "Tile", note: "Raised cards and controls" },
        { key: "text", label: "Primary text", note: "Titles and body text" },
        { key: "textSecondary", label: "Secondary text", note: "Notes and muted labels" }
    ]

    // List state
    property var themes: []
    property var brokenIds: []
    property bool loading: true
    property string errorMessage: ""
    property string noticeMessage: ""
    property string confirmingDeleteId: ""

    // Editor state
    property bool editing: false
    property string editingId: "" // "" for new theme
    property string draftName: ""
    property string draftBase: "dark"
    property var draftColors: ({ accent: "#2F6AFF", surface: "#0D0D0F", tile: "#18181C", text: "#F5F5F7", textSecondary: "#A1A1AA" })
    property string initialSnapshot: ""
    property string openColorKey: ""

    readonly property bool isDirty: editing && JSON.stringify({ name: draftName, base: draftBase, colors: draftColors }) !== initialSnapshot
    readonly property string baseMode: Theme.schemes[draftBase]?.tokens?.mode ?? "dark"

    readonly property var contrastChecks: [
        { id: "textSurface", label: "Primary text on Surface", fgKey: "text", bgKey: "surface", minRatio: 4.5 },
        { id: "secSurface", label: "Secondary text on Surface", fgKey: "textSecondary", bgKey: "surface", minRatio: 4.5 },
        { id: "textTile", label: "Primary text on Tile", fgKey: "text", bgKey: "tile", minRatio: 4.5 },
        { id: "accentSurface", label: "Accent on Surface", fgKey: "accent", bgKey: "surface", minRatio: 3.0 },
        { id: "accentTile", label: "Accent on Tile", fgKey: "accent", bgKey: "tile", minRatio: 3.0 }
    ]

    spacing: sm.sectionGap ?? 16

    Component.onCompleted: loadThemes()
    Component.onDestruction: {
        Theme.themeDraft = null;
        guard?.clearDirtyDraft(root);
    }

    onIsDirtyChanged: {
        if (isDirty)
            guard?.registerDirtyDraft(root, cancelEdit);
        else
            guard?.clearDirtyDraft(root);
    }

    function _toHexColor(value, fallback) {
        const s = String(value ?? "").trim();
        if (/^#[0-9a-fA-F]{6}$/.test(s))
            return s.toUpperCase();
        const m = s.match(/^rgba?\(\s*([\d.]+)\s*,\s*([\d.]+)\s*,\s*([\d.]+)/);
        if (m) {
            const h2 = n => {
                const x = Math.max(0, Math.min(255, Math.round(Number(n)))).toString(16).toUpperCase();
                return x.length < 2 ? "0" + x : x;
            };
            return "#" + h2(m[1]) + h2(m[2]) + h2(m[3]);
        }
        return fallback;
    }

    function colorsFromScheme(schemeId) {
        const prev = Theme.preview({ scheme: schemeId, theme: null });
        const c = prev.color ?? ({});
        return {
            accent: _toHexColor(c.accent, "#2F6AFF"),
            surface: _toHexColor(c.surface, "#0D0D0F"),
            tile: _toHexColor(c.tile, "#18181C"),
            text: _toHexColor(c.text, "#F5F5F7"),
            textSecondary: _toHexColor(c.textSecondary, "#A1A1AA")
        };
    }

    function _pushDraft() {
        if (!editing) {
            Theme.themeDraft = null;
            return;
        }
        Theme.themeDraft = {
            version: 1,
            name: draftName.trim() || "Custom theme",
            base: draftBase,
            colors: Object.assign({}, draftColors)
        };
    }

    function openEditor(id, name, base, colors) {
        errorMessage = "";
        noticeMessage = "";
        confirmingDeleteId = "";
        editingId = id || "";
        draftName = String(name || "").slice(0, 40);
        nameField.text = draftName;
        draftBase = base || "dark";
        draftColors = Object.assign(colorsFromScheme(draftBase), colors); // a theme file may leave some out
        initialSnapshot = JSON.stringify({ name: draftName, base: draftBase, colors: draftColors });
        openColorKey = "";
        editing = true;
        _pushDraft();
    }

    function newFromCurrent() {
        const c = Theme.t.color ?? ({});
        openEditor("", "My Theme", Theme.scheme, {
            accent: _toHexColor(c.accent, "#2F6AFF"),
            surface: _toHexColor(c.surface, "#0D0D0F"),
            tile: _toHexColor(c.tile, "#18181C"),
            text: _toHexColor(c.text, "#F5F5F7"),
            textSecondary: _toHexColor(c.textSecondary, "#A1A1AA")
        });
    }

    function duplicateScheme(schemeId) {
        const info = Theme.schemes[schemeId] ?? ({});
        openEditor("", (info.name ?? schemeId) + " Copy", schemeId, colorsFromScheme(schemeId));
    }

    function duplicateTheme(themeObj) {
        openEditor("", themeObj.name + " Copy", themeObj.base, themeObj.colors);
    }

    function cancelEdit() {
        editing = false;
        editingId = "";
        openColorKey = "";
        Theme.themeDraft = null;
    }

    function goBack() {
        if (editing) {
            if (isDirty && guard)
                guard.requestLeave("editor");
            else
                cancelEdit();
        } else {
            backRequested();
        }
    }

    function setDraftColor(key, hex) {
        const next = Object.assign({}, draftColors);
        next[key] = String(hex).toUpperCase();
        draftColors = next;
        _pushDraft();
    }

    function fixContrast(fgKey, bgKey) {
        const fixed = Theme.readable(draftColors[fgKey], [draftColors[bgKey]], baseMode === "dark");
        if (fixed && /^#[0-9a-fA-F]{6}$/.test(fixed))
            setDraftColor(fgKey, fixed);
    }

    function resetToBase() {
        draftColors = colorsFromScheme(draftBase);
        _pushDraft();
    }

    function useTheme(themeObj) {
        errorMessage = "";
        SettingsSystem.applyLook({ appearance: { theme: themeObj.id, scheme: themeObj.base } });
    }

    function loadThemes() {
        if (listProc.running)
            return;
        loading = true;
        listProc.running = true;
    }

    function saveDraft() {
        const trimmed = draftName.trim();
        if (!trimmed) {
            errorMessage = "Enter a theme name before saving.";
            return;
        }
        errorMessage = "";
        const payload = JSON.stringify({
            version: 1,
            name: trimmed,
            base: draftBase,
            colors: draftColors
        });
        const args = editingId
            ? ["sh", "-c", 'printf "%s" "$2" | python3 "$1" save --id "$3"', "_", themeScript, payload, editingId]
            : ["sh", "-c", 'printf "%s" "$2" | python3 "$1" save', "_", themeScript, payload];
        saveProc.command = args;
        saveProc.running = true;
    }

    function deleteTheme(id, base) {
        errorMessage = "";
        confirmingDeleteId = "";
        deleteProc.propertyBase = base;
        deleteProc.targetId = id;
        deleteProc.command = ["python3", themeScript, "delete", id];
        deleteProc.running = true;
    }

    function importFromFile() {
        errorMessage = "";
        noticeMessage = "";
        importFileProc.running = true;
    }

    function importFromClipboard() {
        errorMessage = "";
        noticeMessage = "";
        importClipProc.running = true;
    }

    function exportToFile(themeObj) {
        errorMessage = "";
        noticeMessage = "";
        exportFileProc.targetId = themeObj.id;
        exportFileProc.command = ["kdialog", "--getsavefilename", Quickshell.env("HOME") + "/" + themeObj.id + ".json", "*.json|Theme JSON"];
        exportFileProc.running = true;
    }

    function exportToClipboard(themeObj) {
        errorMessage = "";
        noticeMessage = "";
        exportClipProc.command = ["sh", "-c", 'python3 "$1" export "$2" - | wl-copy', "_", themeScript, themeObj.id];
        exportClipProc.running = true;
    }

    PageHeader {
        Layout.fillWidth: true
        title: root.editing ? (root.editingId ? "Edit theme" : "New theme") : "Advanced theme"
        activeFocusOnTab: true
        backFocused: activeFocus
        Accessible.role: Accessible.Button
        Accessible.name: root.editing ? "Back to theme list" : "Back to Appearance"
        Accessible.onPressAction: root.goBack()
        Keys.onSpacePressed: root.goBack()
        Keys.onReturnPressed: root.goBack()
        Keys.onEnterPressed: root.goBack()
        onBackClicked: root.goBack()
    }

    SettingsError { message: root.errorMessage || SettingsSystem.appearanceError }
    SettingsWarning {
        message: root.brokenIds.length > 0 && !root.editing
            ? "Could not load theme files: " + root.brokenIds.join(", ") : ""
    }
    Text {
        Layout.fillWidth: true
        visible: text.length > 0
        text: root.noticeMessage
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        color: Theme.color.textSecondary
        font.family: Theme.font.ui
        font.pixelSize: Theme.fontSizes.ui.body ?? 13
    }

    // LIST VIEW
    ColumnLayout {
        Layout.fillWidth: true
        visible: !root.editing
        spacing: root.sm.sectionGap ?? 16

        RowLayout {
            Layout.fillWidth: true
            spacing: root.sm.controlGap ?? 8

            SettingsAction {
                text: "New theme"
                variant: "primary"
                iconName: "add"
                onClicked: root.newFromCurrent()
            }

            SettingsAction {
                text: "Import file"
                iconName: "upload_file"
                onClicked: root.importFromFile()
            }

            SettingsAction {
                text: "Paste"
                iconName: "content_paste"
                onClicked: root.importFromClipboard()
            }

            Item { Layout.fillWidth: true }
        }

        SettingsSection {
            title: "Your themes"

            SettingsRow {
                visible: root.themes.length === 0
                divider: false
                label: root.loading ? "Loading themes…" : "No saved themes yet"
                note: "Create a new theme or duplicate a built-in scheme below."
            }

            Repeater {
                model: root.themes
                delegate: SettingsRow {
                    id: ownRow
                    required property var modelData
                    required property int index
                    readonly property bool isActiveTheme: (Settings.appearance.theme ?? "") === modelData.id
                    readonly property var shownColors: Object.assign(root.colorsFromScheme(modelData.base), modelData.colors)
                    readonly property bool isConfirmingDel: root.confirmingDeleteId === modelData.id

                    label: ownRow.modelData.name
                    note: (Theme.schemes[ownRow.modelData.base]?.name ?? ownRow.modelData.base)
                        + (ownRow.isActiveTheme ? " · Active" : "")
                    divider: ownRow.index > 0

                    RowLayout {
                        spacing: root.sm.controlGap ?? 6

                        Row {
                            spacing: 3
                            Repeater {
                                model: ["accent", "surface", "tile", "text"]
                                Rectangle {
                                    required property string modelData
                                    width: 10
                                    height: 10
                                    radius: 5
                                    color: ownRow.shownColors[modelData]
                                    border.width: Theme.hairlineWidth
                                    border.color: Theme.color.hairline
                                }
                            }
                        }

                        SettingsAction {
                            text: ownRow.isActiveTheme ? "Active" : "Use"
                            variant: ownRow.isActiveTheme ? "primary" : "default"
                            onClicked: if (!ownRow.isActiveTheme) root.useTheme(ownRow.modelData)
                        }

                        SettingsAction {
                            text: "Edit"
                            variant: "ghost"
                            onClicked: root.openEditor(ownRow.modelData.id, ownRow.modelData.name, ownRow.modelData.base, ownRow.modelData.colors)
                        }

                        SettingsAction {
                            iconName: "content_copy"
                            variant: "ghost"
                            Accessible.name: "Duplicate " + ownRow.modelData.name
                            onClicked: root.duplicateTheme(ownRow.modelData)
                        }

                        SettingsAction {
                            iconName: "upload"
                            variant: "ghost"
                            Accessible.name: "Export " + ownRow.modelData.name + " to file"
                            onClicked: root.exportToFile(ownRow.modelData)
                        }

                        SettingsAction {
                            iconName: "content_paste_go"
                            variant: "ghost"
                            Accessible.name: "Copy " + ownRow.modelData.name + " JSON"
                            onClicked: root.exportToClipboard(ownRow.modelData)
                        }

                        SettingsAction {
                            text: ownRow.isConfirmingDel ? "Confirm" : "Delete"
                            variant: "ghost"
                            danger: true
                            onClicked: {
                                if (ownRow.isConfirmingDel)
                                    root.deleteTheme(ownRow.modelData.id, ownRow.modelData.base);
                                else
                                    root.confirmingDeleteId = ownRow.modelData.id;
                            }
                        }
                    }
                }
            }
        }

        SettingsSection {
            title: "Built-in schemes"

            Repeater {
                model: root.schemeIds
                delegate: SettingsRow {
                    id: builtInRow
                    required property string modelData
                    required property int index
                    readonly property var schemeInfo: Theme.schemes[modelData] ?? ({})
                    readonly property var sampleColors: root.colorsFromScheme(modelData)

                    label: builtInRow.schemeInfo.name ?? builtInRow.modelData
                    note: "Read-only"
                    divider: builtInRow.index > 0

                    RowLayout {
                        spacing: root.sm.controlGap ?? 8

                        Row {
                            spacing: 3
                            Repeater {
                                model: ["accent", "surface", "tile", "text"]
                                Rectangle {
                                    required property string modelData
                                    width: 10
                                    height: 10
                                    radius: 5
                                    color: builtInRow.sampleColors[modelData]
                                    border.width: Theme.hairlineWidth
                                    border.color: Theme.color.hairline
                                }
                            }
                        }

                        SettingsAction {
                            text: "Duplicate"
                            iconName: "content_copy"
                            onClicked: root.duplicateScheme(builtInRow.modelData)
                        }
                    }
                }
            }
        }
    }

    // EDITOR VIEW
    ColumnLayout {
        Layout.fillWidth: true
        visible: root.editing
        spacing: root.sm.sectionGap ?? 16

        SettingsSection {
            title: "Details"

            SettingsRow {
                label: "Theme name"
                divider: false

                SettingsField {
                    Layout.preferredWidth: Math.round(200 * Theme.textScale)
                    fieldName: "Theme name"
                    placeholderText: "My Theme"
                    id: nameField
                    maximumLength: 40
                    onTextEdited: root.draftName = text
                }
            }

            SettingsRow {
                label: "Base scheme"
                note: "Provides status colours, borders and fallback"

                SegmentedControl {
                    Layout.preferredWidth: Math.round((root.sm.choiceWidth ?? 124) * 2.2 * Theme.textScale)
                    model: root.schemeIds.map(id => ({ id: id, label: Theme.schemes[id]?.name ?? id }))
                    activeId: root.draftBase
                    onSelected: id => {
                        root.draftBase = id;
                        root._pushDraft();
                    }
                }
            }
        }

        SettingsSection {
            title: "Colours"

            Repeater {
                model: root.colorFields
                delegate: ColumnLayout {
                    id: colBlock
                    required property var modelData
                    required property int index
                    readonly property string hexVal: root.draftColors[modelData.key] ?? "#000000"
                    readonly property bool pickerOpen: root.openColorKey === modelData.key

                    Layout.fillWidth: true
                    spacing: 0

                    SettingsRow {
                        label: colBlock.modelData.label
                        note: colBlock.modelData.note
                        divider: colBlock.index > 0

                        RowLayout {
                            spacing: root.sm.controlGap ?? 8

                            Text {
                                text: colBlock.hexVal.toUpperCase()
                                textFormat: Text.PlainText
                                color: Theme.color.textSecondary
                                font.family: Theme.font.mono
                                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                                font.features: ({ "tnum": 1 })
                            }

                            Rectangle {
                                width: 28
                                height: 28
                                radius: Theme.radius.control ?? 8
                                color: colBlock.hexVal
                                border.width: Theme.hairlineWidth
                                border.color: Theme.color.hairlineFocus

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.openColorKey = colBlock.pickerOpen ? "" : colBlock.modelData.key
                                }
                            }

                            SettingsAction {
                                text: colBlock.pickerOpen ? "Done" : "Edit"
                                variant: "ghost"
                                onClicked: root.openColorKey = colBlock.pickerOpen ? "" : colBlock.modelData.key
                            }
                        }
                    }

                    Item {
                        Layout.fillWidth: true
                        Layout.leftMargin: root.sm.rowPadX ?? 12
                        Layout.rightMargin: root.sm.rowPadX ?? 12
                        Layout.bottomMargin: root.sm.rowPadY ?? 8
                        visible: colBlock.pickerOpen
                        implicitHeight: picker.implicitHeight

                        SettingsColorPicker {
                            id: picker
                            width: parent.width
                            colorHex: colBlock.hexVal
                            surfaceHex: root.draftColors.surface ?? "#0D0D0F"
                            onPreviewed: hex => root.setDraftColor(colBlock.modelData.key, hex)
                            onCommitted: hex => root.setDraftColor(colBlock.modelData.key, hex)
                        }
                    }
                }
            }
        }

        SettingsSection {
            title: "Contrast check"

            Repeater {
                model: root.contrastChecks
                delegate: SettingsRow {
                    id: chkRow
                    required property var modelData
                    required property int index
                    readonly property real ratio: Theme.contrast(
                        root.draftColors[modelData.fgKey] ?? "#000000",
                        root.draftColors[modelData.bgKey] ?? "#000000"
                    )
                    readonly property bool ok: ratio >= modelData.minRatio

                    label: chkRow.modelData.label
                    note: chkRow.ratio.toFixed(1) + ":1 (needs " + chkRow.modelData.minRatio.toFixed(1) + ":1)"
                    divider: chkRow.index > 0

                    RowLayout {
                        spacing: root.sm.controlGap ?? 8

                        Icon {
                            name: chkRow.ok ? "check_circle" : "warning"
                            size: Theme.iconSizes.menu ?? 16
                            color: chkRow.ok ? Theme.color.successText : Theme.color.warningText
                        }

                        SettingsAction {
                            visible: !chkRow.ok
                            text: "Fix"
                            onClicked: root.fixContrast(chkRow.modelData.fgKey, chkRow.modelData.bgKey)
                        }
                    }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: root.sm.controlGap ?? 8

            SettingsAction {
                text: "Reset to base"
                variant: "ghost"
                onClicked: root.resetToBase()
            }

            Item { Layout.fillWidth: true }

            SettingsAction {
                text: "Cancel"
                onClicked: root.cancelEdit()
            }

            SettingsAction {
                text: "Save"
                variant: "primary"
                onClicked: root.saveDraft()
            }
        }
    }

    // Backend processes (scripts/theme.py)
    Process {
        id: listProc
        command: ["python3", root.themeScript, "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.loading = false;
                try {
                    const data = JSON.parse(text);
                    if (data.error) {
                        root.errorMessage = String(data.error);
                        return;
                    }
                    root.themes = Array.isArray(data.themes) ? data.themes : [];
                    root.brokenIds = Array.isArray(data.broken) ? data.broken : [];
                } catch (e) {
                    root.errorMessage = "Could not load saved themes.";
                }
            }
        }
    }

    Process {
        id: saveProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(text);
                    if (data.error) {
                        root.errorMessage = String(data.error);
                        return;
                    }
                    root.editing = false;
                    root.editingId = "";
                    root.openColorKey = "";
                    SettingsSystem.applyLook({ appearance: { theme: data.id, scheme: data.base } });
                    Theme.themeDraft = null;
                    root.noticeMessage = "Saved: " + data.name;
                    root.loadThemes();
                } catch (e) {
                    root.errorMessage = "Could not save theme.";
                }
            }
        }
    }

    Process {
        id: deleteProc
        property string targetId: ""
        property string propertyBase: "dark"
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(text);
                    if (data.error) {
                        root.errorMessage = String(data.error);
                        return;
                    }
                    if ((Settings.appearance.theme ?? "") === deleteProc.targetId)
                        SettingsSystem.applyLook({ appearance: { theme: "", scheme: deleteProc.propertyBase } });
                    root.loadThemes();
                } catch (e) {
                    root.errorMessage = "Could not delete theme.";
                }
            }
        }
    }

    Process {
        id: importFileProc
        command: ["kdialog", "--getopenfilename", Quickshell.env("HOME"), "*.json|Theme JSON"]
        stdout: StdioCollector {
            onStreamFinished: {
                const path = String(text ?? "").replace(/\n$/, "");
                if (!path)
                    return;
                importRunProc.command = ["python3", root.themeScript, "import", path];
                importRunProc.running = true;
            }
        }
    }

    Process {
        id: importClipProc
        command: ["sh", "-c", 'wl-paste -n | python3 "$1" import -', "_", root.themeScript]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(text);
                    if (data.error) {
                        root.errorMessage = String(data.error);
                        return;
                    }
                    root.noticeMessage = "Imported \"" + data.name + "\".";
                    root.loadThemes();
                } catch (e) {
                    root.errorMessage = "Could not import theme from clipboard.";
                }
            }
        }
    }

    Process {
        id: importRunProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(text);
                    if (data.error) {
                        root.errorMessage = String(data.error);
                        return;
                    }
                    root.noticeMessage = "Imported \"" + data.name + "\".";
                    root.loadThemes();
                } catch (e) {
                    root.errorMessage = "Could not import theme file.";
                }
            }
        }
    }

    Process {
        id: exportFileProc
        property string targetId: ""
        stdout: StdioCollector {
            onStreamFinished: {
                const path = String(text ?? "").replace(/\n$/, "");
                if (!path)
                    return;
                exportRunProc.command = ["python3", root.themeScript, "export", exportFileProc.targetId, path, "--force"];
                exportRunProc.running = true;
            }
        }
    }

    Process {
        id: exportRunProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(text);
                    if (data.error)
                        root.errorMessage = String(data.error);
                    else
                        root.noticeMessage = "Exported to " + data.path;
                } catch (e) {
                    root.errorMessage = "Could not export theme.";
                }
            }
        }
    }

    Process {
        id: exportClipProc
        onExited: code => {
            if (code === 0)
                root.noticeMessage = "Copied. Paste it anywhere, or into this page on another PC.";
            else
                root.errorMessage = "Could not copy the theme.";
        }
    }
}
