import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.services

ColumnLayout {
    id: root

    property var guard: null // the window's leave-page guard (used by Advanced theme)
    property string subpage: "" // "" | "windows" | "theme"

    readonly property var sm: Theme.component.settings ?? ({})
    readonly property var am: Theme.component.appearance ?? ({})
    // Controls stay usable while the helper runs; edits queue up and the last one wins.
    readonly property bool canEdit: Settings.ready && !SettingsSystem.confirming

    readonly property var schemeIds: Object.keys(Theme.schemes)
    readonly property var surfaceIds: Object.keys(Theme.surfaces)
    readonly property var typoIds: Object.keys(Theme.typographies)
    readonly property var inlineAccents: Theme.accentPresets.slice(0, am.accentInlineCount ?? 4)
    readonly property bool activeInInline: inlineAccents.some(p => p.id === Theme.activeAccentPreset?.id)

    readonly property var installedFamilies: {
        const list = Qt.fontFamilies();
        const set = Object.create(null);
        for (let i = 0; i < list.length; ++i)
            set[list[i]] = true;
        return set;
    }

    // App icon theme state loaded from T5's scripts/settings-apps.py
    property var iconThemes: []
    property string iconThemeCurrent: ""
    property bool iconThemesAvailable: true
    property string iconThemeReason: ""
    property string iconThemeError: ""
    property bool iconThemeLoading: true

    // Lazy font picker state (fc-list runs only when a picker opens for the first time).
    property string openFontPicker: "" // "" or a role
    property bool fontsExpanded: false
    property var allFontFamilies: []
    property var monoFontFamilies: []
    property bool allFontsLoaded: false
    property bool monoFontsLoaded: false
    property bool allFontsLoading: false
    property bool monoFontsLoading: false
    property string allFontsError: ""
    property string monoFontsError: ""

    readonly property var ownFonts: Settings.appearance.fonts ?? ({})
    readonly property string activeTypographyId: Settings.appearance.typography ?? "uling"
    readonly property var activeSetFamilies: _typoFamilies(activeTypographyId)
    readonly property bool hasOwnFonts: _ownRoleNames().length > 0
    readonly property var fontRoles: [
        { role: "ui", label: "Interface" },
        { role: "hero", label: "Headings" },
        { role: "numeral", label: "Numbers" },
        { role: "mono", label: "Monospace" }
    ]

    readonly property string _appsHelper: Quickshell.shellDir + "/../../scripts/settings-apps.py"
    readonly property string _wallpaperPath: Wallpaper.pathFor(Config.resolvedPrimaryScreen)
    readonly property string _wallpaperSource: _wallpaperPath ? ("file://" + _wallpaperPath) : ""

    spacing: sm.sectionGap ?? 16

    function _previewFor(schemeId) {
        return Theme.preview({ scheme: schemeId, theme: null });
    }

    function _typoFamilies(id) {
        const entry = Theme.typographies[id];
        const baseFont = Theme.preview({ typography: id, fonts: {} }).font ?? ({});
        return {
            ui: entry?.tokens?.font?.ui?.family ?? baseFont.ui?.family ?? Theme.font.ui,
            mono: entry?.tokens?.font?.mono?.family ?? baseFont.mono?.family ?? Theme.font.mono,
            hero: entry?.tokens?.font?.hero?.family ?? baseFont.hero?.family ?? Theme.font.hero,
            numeral: entry?.tokens?.font?.numeral?.family ?? baseFont.numeral?.family ?? Theme.font.numeral,
            heading: entry?.tokens?.font?.hero?.title ?? baseFont.ui?.sizes?.title ?? 15
        };
    }

    function _typoInstalled(id) {
        if (id === "uling")
            return true;
        const f = _typoFamilies(id);
        return !!installedFamilies[f.ui] && !!installedFamilies[f.mono] && !!installedFamilies[f.hero] && !!installedFamilies[f.numeral];
    }

    function _plainFamilyName(name) {
        return String(name ?? "").replace(/\s+(?:Variable|Var)$/i, "").trim();
    }

    function _typoNote(id) {
        const f = _typoFamilies(id);
        const ui = _plainFamilyName(f.ui);
        const mono = _plainFamilyName(f.mono);
        const hero = _plainFamilyName(f.hero);
        const parts = [ui];
        if (hero && hero !== ui && id !== "uling")
            parts.unshift(hero);
        if (mono && mono !== ui && mono !== hero)
            parts.push(mono);
        if (!parts.includes(_plainFamilyName(f.numeral)))
            parts.push(_plainFamilyName(f.numeral));
        const label = parts.join(" + ");
        const base = _typoInstalled(id) ? label : (label + " · Not installed");
        if (id === activeTypographyId && hasOwnFonts)
            return base + " · Own fonts: " + _ownRoleNames().join(", ");
        return base;
    }

    function _ownRoleNames() {
        return fontRoles.filter(entry => ownFonts[entry.role]).map(entry => entry.label);
    }

    function _selectTypography(id) {
        if (id !== activeTypographyId || hasOwnFonts)
            SettingsSystem.applyLook({ appearance: { typography: id, fonts: {} } });
    }

    function _setOwnFont(role, family) {
        const next = Object.assign({}, ownFonts);
        if (!family)
            delete next[role];
        else
            next[role] = family;
        SettingsSystem.applyLook({ appearance: { fonts: next } });
    }

    function _parseFontFamilies(raw) {
        const validRe = /^[0-9A-Za-z\u00aa-\uffff ._+&'()-]{1,80}$/;
        const lines = String(raw ?? "").split(/\r?\n/);
        const seen = Object.create(null);
        const out = [];
        for (let i = 0; i < lines.length; ++i) {
            const name = lines[i].trim();
            if (!name || !validRe.test(name) || seen[name])
                continue;
            seen[name] = true;
            out.push(name);
        }
        out.sort((a, b) => a.localeCompare(b));
        return out;
    }

    function _ensureFontsLoaded(role) {
        if (role === "mono") {
            if (!monoFontsLoaded && !monoFontsLoading && !monoFontsProc.running) {
                monoFontsLoading = true;
                monoFontsError = "";
                monoFontsProc.running = true;
            }
        } else if (!allFontsLoaded && !allFontsLoading && !allFontsProc.running) {
            allFontsLoading = true;
            allFontsError = "";
            allFontsProc.running = true;
        }
    }

    function _toggleFontPicker(role) {
        if (openFontPicker === role) {
            openFontPicker = "";
            return;
        }
        openFontPicker = role;
        _ensureFontsLoaded(role);
    }

    readonly property var _styleWeatherPattern: [
        ".............",
        "......@......",
        "...#..@..#...",
        ".....@@@.....",
        ".@@.@@@@@.@@.",
        ".....@@@.....",
        "...#..@..#...",
        "......@......",
        "....+++++....",
        "...+++++++...",
        "..+++++++++..",
        "...+++++++...",
        "............."
    ]

    function _loadIconThemes() {
        if (!iconThemeListProc.running) {
            iconThemeLoading = true;
            iconThemeListProc.running = true;
        }
    }

    function _setIconTheme(id) {
        if (!id || id === iconThemeCurrent || !iconThemesAvailable)
            return;
        iconThemeError = "";
        iconThemeSetProc.command = ["python3", _appsHelper, "set-icon-theme", id];
        iconThemeSetProc.running = true;
    }

    Component.onCompleted: _loadIconThemes()

    // Subpage: Windows & title bars
    Loader {
        Layout.fillWidth: true
        active: root.subpage === "windows"
        visible: active
        sourceComponent: SettingsWindowsPage {
            onBackRequested: root.subpage = ""
        }
    }

    // Subpage: Advanced theme
    Loader {
        Layout.fillWidth: true
        active: root.subpage === "theme"
        visible: active
        sourceComponent: SettingsThemePage {
            guard: root.guard
            onBackRequested: root.subpage = ""
        }
    }

    // Main Appearance page sections
    ColumnLayout {
        Layout.fillWidth: true
        visible: root.subpage === ""
        spacing: root.sm.sectionGap ?? 16

    // Shell-only notice when our Hyprland config is not loaded.
    SettingsWarning {
        message: SettingsSystem.managed ? "" : "Shell only: changes apply to the shell, not other apps or windows."
    }

    SettingsError {
        message: SettingsSystem.appearanceError
    }

    // 1. Theme: scheme cards + accent row (Surface arrives in T11)
    SettingsSection {
        title: "Theme"

        // Colour scheme preview cards
        ColumnLayout {
            Layout.fillWidth: true
            Layout.topMargin: root.sm.rowPadY ?? 8
            Layout.bottomMargin: root.sm.rowPadY ?? 8
            spacing: root.am.schemeCardGap ?? 8

            Text {
                text: "Colour scheme"
                textFormat: Text.PlainText
                color: Theme.color.text
                font.family: Theme.font.ui
                font.pixelSize: Theme.fontSizes.ui.body ?? 13
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: root.am.schemeCardGap ?? 8

                Repeater {
                    model: root.schemeIds
                    delegate: Rectangle {
                        id: schemeCard
                        required property string modelData
                        readonly property var schemeInfo: Theme.schemes[modelData] ?? ({})
                        readonly property var prev: root._previewFor(modelData)
                        readonly property bool selected: !Theme.customName && Theme.scheme === modelData
                        readonly property bool hovered: schemeMouse.containsMouse

                        Layout.fillWidth: true
                        Layout.preferredHeight: Math.round((root.am.schemeCardHeight ?? 80) * Theme.textScale)
                        radius: root.am.schemeCardRadius ?? 10
                        color: Theme.c(prev.color?.surface ?? Theme.color.surface.toString())
                        border.width: (selected || activeFocus) ? (root.am.selectedBorderWidth ?? 2) : Theme.hairlineWidth
                        border.color: activeFocus ? Theme.color.text
                            : selected ? Theme.color.accent
                            : hovered ? Theme.color.hairlineFocus : Theme.color.hairline
                        opacity: root.canEdit ? 1.0 : 0.45

                        activeFocusOnTab: root.canEdit
                        Accessible.role: Accessible.RadioButton
                        Accessible.name: schemeInfo.name ?? modelData
                        Accessible.checked: selected
                        Accessible.onPressAction: if (root.canEdit) SettingsSystem.applyScheme(modelData)
                        Keys.onSpacePressed: if (root.canEdit && !event.isAutoRepeat) SettingsSystem.applyScheme(modelData)
                        Keys.onReturnPressed: if (root.canEdit && !event.isAutoRepeat) SettingsSystem.applyScheme(modelData)
                        Keys.onEnterPressed: if (root.canEdit && !event.isAutoRepeat) SettingsSystem.applyScheme(modelData)

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: root.am.schemeCardPad ?? 10
                            spacing: 6

                            // Mini preview card showing surface, tile, accent dot, and two text lines
                            Rectangle {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                radius: Theme.radius.control ?? 8
                                color: Theme.c(schemeCard.prev.color?.tile ?? Theme.color.tile.toString())
                                border.width: Theme.hairlineWidth
                                border.color: Theme.c(schemeCard.prev.hairline?.rest ?? Theme.color.hairline.toString())

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.margins: 6
                                    spacing: 6

                                    Rectangle {
                                        width: root.am.schemePreviewDotSize ?? 8
                                        height: width
                                        radius: width / 2
                                        color: Theme.c(schemeCard.prev.color?.accent ?? Theme.color.accent.toString())
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 3

                                        Rectangle {
                                            Layout.fillWidth: true
                                            Layout.preferredHeight: 4
                                            radius: 2
                                            color: Theme.c(schemeCard.prev.color?.text ?? Theme.color.text.toString())
                                        }

                                        Rectangle {
                                            Layout.fillWidth: true
                                            Layout.preferredWidth: 0
                                            Layout.maximumWidth: parent.width * 0.65
                                            Layout.preferredHeight: 3
                                            radius: 1.5
                                            color: Theme.c(schemeCard.prev.color?.textSecondary ?? Theme.color.textSecondary.toString())
                                        }
                                    }
                                }
                            }

                            Text {
                                Layout.fillWidth: true
                                text: schemeCard.schemeInfo.name ?? schemeCard.modelData
                                textFormat: Text.PlainText
                                color: Theme.c(schemeCard.prev.color?.text ?? Theme.color.text.toString())
                                font.family: Theme.font.ui
                                font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                                font.weight: Font.Medium
                                elide: Text.ElideRight
                            }
                        }

                        MouseArea {
                            id: schemeMouse
                            anchors.fill: parent
                            enabled: root.canEdit
                            hoverEnabled: true
                            cursorShape: root.canEdit ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: SettingsSystem.applyScheme(schemeCard.modelData)
                        }
                    }
                }
            }
        }

        // Accent colour row: first 4 of the active scheme + More popup
        SettingsRow {
            label: "Accent colour"
            readonly property bool fromTheme: Settings.appearance.theme !== ""
            id: accentRow
            note: (fromTheme ? "From your theme " + (Theme.customName || "(file not readable)") : Theme.activeAccentPreset?.name ?? "Custom") + " · " + Theme.accentHex.toUpperCase()

            SettingsAction {
                visible: accentRow.fromTheme
                text: "Themes"
                iconName: "chevron_right"
                onClicked: root.subpage = "theme"
            }

            RowLayout {
                visible: !accentRow.fromTheme
                spacing: root.sm.accentSwatchGap ?? 8

                Repeater {
                    model: root.inlineAccents
                    delegate: SettingsAccentSwatch {
                        required property var modelData
                        presetName: modelData.name
                        swatchColor: Theme.c(modelData.accent)
                        checkColor: Theme.c(modelData.onAccent)
                        selected: Theme.activeAccentPreset?.id === modelData.id
                        enabled: root.canEdit
                        onClicked: SettingsSystem.applyAccent(modelData.id)
                    }
                }

                SettingsAction {
                    id: moreBtn
                    text: root.activeInInline ? "More" : (Theme.activeAccentPreset?.name ?? "Custom")
                    iconName: "expand_more"
                    enabled: root.canEdit
                    onClicked: {
                        if (accentPopup.opened)
                            accentPopup.close();
                        else
                            accentPopup.open();
                    }

                    SettingsAccentPopup {
                        id: accentPopup
                        controlsEnabled: root.canEdit
                        x: Math.round(moreBtn.width - width)
                        y: moreBtn.height + (root.sm.choicePopupGap ?? 4)
                    }
                }
            }
        }
    }

    // 2. Visual style cards using real T2 Meter and WeatherGlyph with style override
    SettingsSection {
        title: "Visual style"

        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: root.sm.rowPadY ?? 8
            Layout.bottomMargin: root.sm.rowPadY ?? 8
            spacing: root.am.styleCardGap ?? 8

            Repeater {
                model: [
                    { id: "dots", name: "Dots" },
                    { id: "segmented", name: "Segmented" },
                    { id: "level", name: "Level" }
                ]
                delegate: Rectangle {
                    id: styleCard
                    required property var modelData
                    readonly property bool selected: Theme.style === modelData.id
                    readonly property bool hovered: styleMouse.containsMouse

                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.round((root.am.styleCardHeight ?? 74) * Theme.textScale)
                    radius: root.am.styleCardRadius ?? 10
                    color: hovered ? Theme.color.hover : Theme.color.well
                    border.width: (selected || activeFocus) ? (root.am.selectedBorderWidth ?? 2) : Theme.hairlineWidth
                    border.color: activeFocus ? Theme.color.text
                        : selected ? Theme.color.accent
                        : hovered ? Theme.color.hairlineFocus : Theme.color.hairline
                    opacity: root.canEdit ? 1.0 : 0.45

                    activeFocusOnTab: root.canEdit
                    Accessible.role: Accessible.RadioButton
                    Accessible.name: modelData.name + " visual style"
                    Accessible.checked: selected
                    Accessible.onPressAction: if (root.canEdit) SettingsSystem.applyLook({ appearance: { style: modelData.id } })
                    Keys.onSpacePressed: if (root.canEdit && !event.isAutoRepeat) SettingsSystem.applyLook({ appearance: { style: modelData.id } })
                    Keys.onReturnPressed: if (root.canEdit && !event.isAutoRepeat) SettingsSystem.applyLook({ appearance: { style: modelData.id } })
                    Keys.onEnterPressed: if (root.canEdit && !event.isAutoRepeat) SettingsSystem.applyLook({ appearance: { style: modelData.id } })

                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: root.am.styleCardPad ?? 10
                        spacing: root.am.styleCardGap ?? 8

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            spacing: root.am.stylePreviewRowGap ?? 6

                            Text {
                                Layout.fillWidth: true
                                text: styleCard.modelData.name
                                textFormat: Text.PlainText
                                color: Theme.color.text
                                font.family: Theme.font.ui
                                font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                                font.weight: Font.Medium
                                elide: Text.ElideRight
                            }

                            Meter {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 12
                                style: styleCard.modelData.id
                                rows: 3
                                tip: true
                                value: root.am.previewValue ?? 0.68
                            }
                        }

                        WeatherGlyph {
                            Layout.preferredWidth: 32
                            Layout.preferredHeight: 32
                            size: 32
                            pitch: 2
                            dotSize: 1.5
                            style: styleCard.modelData.id
                            iconName: "partly_cloudy_day"
                            pattern: root._styleWeatherPattern
                        }
                    }

                    MouseArea {
                        id: styleMouse
                        anchors.fill: parent
                        enabled: root.canEdit
                        hoverEnabled: true
                        cursorShape: root.canEdit ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: SettingsSystem.applyLook({ appearance: { style: styleCard.modelData.id } })
                    }
                }
            }
        }

        // Surface style row (Default, Solid, Frosted, Glass, Wallpaper tint)
        ColumnLayout {
            Layout.fillWidth: true
            Layout.topMargin: root.sm.rowPadY ?? 8
            Layout.bottomMargin: root.sm.rowPadY ?? 8
            spacing: root.am.schemeCardGap ?? 8

            Text {
                text: "Surface"
                textFormat: Text.PlainText
                color: Theme.color.text
                font.family: Theme.font.ui
                font.pixelSize: Theme.fontSizes.ui.body ?? 13
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: root.am.styleCardGap ?? 8

                Repeater {
                    model: root.surfaceIds
                    delegate: Item {
                        id: surfCard
                        required property string modelData
                        readonly property var surfInfo: Theme.surfaces[modelData] ?? ({})
                        readonly property var surfPrev: Theme.preview({ surface: modelData })
                        readonly property bool isCurrentSurf: (Settings.appearance.surface ?? "default") === modelData
                        readonly property bool isHovered: surfMouse.containsMouse

                        Layout.fillWidth: true
                        Layout.preferredHeight: Math.round((root.am.surfaceCardHeight ?? 68) * Theme.textScale)
                        opacity: root.canEdit ? 1.0 : 0.45

                        activeFocusOnTab: root.canEdit
                        Accessible.role: Accessible.RadioButton
                        Accessible.name: surfInfo.name ?? modelData
                        Accessible.checked: isCurrentSurf
                        Accessible.onPressAction: if (root.canEdit) SettingsSystem.applyLook({ appearance: { surface: modelData } })
                        Keys.onSpacePressed: if (root.canEdit && !event.isAutoRepeat) SettingsSystem.applyLook({ appearance: { surface: modelData } })
                        Keys.onReturnPressed: if (root.canEdit && !event.isAutoRepeat) SettingsSystem.applyLook({ appearance: { surface: modelData } })
                        Keys.onEnterPressed: if (root.canEdit && !event.isAutoRepeat) SettingsSystem.applyLook({ appearance: { surface: modelData } })

                        // Clipped wallpaper backdrop
                        Rectangle {
                            id: surfClip
                            anchors.fill: parent
                            radius: root.am.styleCardRadius ?? 10
                            color: Theme.color.well
                            clip: true

                            Image {
                                anchors.fill: parent
                                source: root._wallpaperSource
                                sourceSize.width: 180
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                visible: root._wallpaperSource.length > 0
                            }

                            // Simulated translucent panel over blurred wallpaper
                            Rectangle {
                                id: surfPanel
                                anchors.fill: parent
                                anchors.margins: root.am.surfaceCardPad ?? 8
                                radius: Math.max(4, (root.am.styleCardRadius ?? 10) - 4)
                                color: "transparent"
                                clip: true

                                Image {
                                    x: -surfPanel.x
                                    y: -surfPanel.y
                                    width: surfClip.width
                                    height: surfClip.height
                                    source: root._wallpaperSource
                                    sourceSize.width: 12
                                    smooth: true
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    visible: root._wallpaperSource.length > 0
                                }

                                Rectangle {
                                    anchors.fill: parent
                                    radius: parent.radius
                                    color: Theme.c(surfCard.surfPrev.color?.surface ?? Theme.color.surface.toString())
                                    border.width: Theme.hairlineWidth
                                    border.color: Theme.c(surfCard.surfPrev.hairline?.rest ?? Theme.color.hairline.toString())

                                    Text {
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.leftMargin: 6
                                        anchors.rightMargin: 6
                                        horizontalAlignment: Text.AlignHCenter
                                        text: surfCard.surfInfo.name ?? surfCard.modelData
                                        textFormat: Text.PlainText
                                        color: Theme.c(surfCard.surfPrev.color?.text ?? Theme.color.text.toString())
                                        font.family: Theme.font.ui
                                        font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                                        font.weight: Font.Medium
                                        elide: Text.ElideRight
                                    }
                                }
                            }
                        }

                        // Border & selection ring drawn above the image so corners stay crisp
                        Rectangle {
                            anchors.fill: parent
                            radius: root.am.styleCardRadius ?? 10
                            color: "transparent"
                            border.width: (surfCard.isCurrentSurf || surfCard.activeFocus) ? (root.am.selectedBorderWidth ?? 2) : Theme.hairlineWidth
                            border.color: surfCard.activeFocus ? Theme.color.text
                                : surfCard.isCurrentSurf ? Theme.color.accent
                                : surfCard.isHovered ? Theme.color.hairlineFocus : Theme.color.hairline
                        }

                        MouseArea {
                            id: surfMouse
                            anchors.fill: parent
                            enabled: root.canEdit
                            hoverEnabled: true
                            cursorShape: root.canEdit ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: SettingsSystem.applyLook({ appearance: { surface: surfCard.modelData } })
                        }
                    }
                }
            }
        }

        SettingsRow {
            label: "Dim behind popups"
            note: "Darkens the screen behind menus and popups"

            SettingsSwitch {
                label: "Dim behind popups"
                checked: !!Settings.appearance.dim
                enabled: root.canEdit
                onToggled: next => SettingsSystem.applyLook({ appearance: { dim: next } })
            }
        }
    }

    // 3. Typography rows, each rendered in its own fonts
    SettingsSection {
        title: "Typography"

        Repeater {
            model: root.typoIds
            delegate: SettingsRow {
                id: typoRow
                required property string modelData
                required property int index
                readonly property var typoInfo: Theme.typographies[modelData] ?? ({})
                readonly property var typoFams: root._typoFamilies(modelData)
                readonly property bool isInstalled: root._typoInstalled(modelData)
                readonly property bool isCurrentTypo: (Settings.appearance.typography ?? "uling") === modelData

                label: typoRow.typoInfo.name ?? typoRow.modelData
                note: root._typoNote(typoRow.modelData)
                divider: typoRow.index > 0
                opacity: typoRow.isInstalled ? 1.0 : 0.55

                RowLayout {
                    spacing: root.am.typoRowGap ?? 8

                    RowLayout {
                        visible: typoRow.isInstalled
                        spacing: 6

                        Text {
                            text: "09:42"
                            textFormat: Text.PlainText
                            color: Theme.color.text
                            font.family: typoRow.typoFams.numeral
                            font.pixelSize: Theme.fontSizes.display.bar ?? 15
                            font.weight: Theme.numeralWeight(Theme.fontSizes.display.bar ?? 15, typoRow.typoFams.numeral)
                        }

                        Text {
                            text: "Ag"
                            textFormat: Text.PlainText
                            color: Theme.color.text
                            font.family: typoRow.typoFams.hero
                            font.pixelSize: Math.round(typoRow.typoFams.heading * Theme.textScale)
                        }

                        Text {
                            text: "Aa"
                            textFormat: Text.PlainText
                            color: Theme.color.text
                            font.family: typoRow.typoFams.ui
                            font.pixelSize: Theme.fontSizes.ui.body ?? 13
                        }

                        Text {
                            text: "48%"
                            textFormat: Text.PlainText
                            color: Theme.color.textSecondary
                            font.family: typoRow.typoFams.mono
                            font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                            font.features: ({ "tnum": 1 })
                        }
                    }

                    SettingsAction {
                        Layout.minimumWidth: Math.round(62 * Theme.textScale)
                        text: typoRow.isCurrentTypo ? (root.hasOwnFonts ? "Use set" : "Active") : (typoRow.isInstalled ? "Use" : "Not installed")
                        variant: (typoRow.isCurrentTypo && !root.hasOwnFonts) ? "primary" : "default"
                        enabled: root.canEdit && typoRow.isInstalled
                        onClicked: root._selectTypography(typoRow.modelData)
                    }
                }
            }
        }

        SettingsDisclosure {
            label: "Advanced"
            note: "Choose the font of each part yourself"
            expanded: root.fontsExpanded
            onToggled: {
                root.fontsExpanded = !root.fontsExpanded;
                root.openFontPicker = "";
            }
        }

        Repeater {
            model: root.fontRoles
            delegate: SettingsFontPicker {
                required property var modelData
                readonly property string overrideValue: String(root.ownFonts[modelData.role] ?? "")
                readonly property bool isMonoRole: modelData.role === "mono"

                visible: root.fontsExpanded
                role: modelData.role
                label: modelData.label
                setFamily: String(root.activeSetFamilies[modelData.role] ?? "")
                overrideFamily: overrideValue
                isInstalled: overrideValue.length === 0 || !!root.installedFamilies[overrideValue]
                open: root.openFontPicker === modelData.role
                controlsEnabled: root.canEdit
                divider: true
                families: isMonoRole ? root.monoFontFamilies : root.allFontFamilies
                loading: isMonoRole ? root.monoFontsLoading : root.allFontsLoading
                loadError: isMonoRole ? root.monoFontsError : root.allFontsError

                onToggleRequested: root._toggleFontPicker(modelData.role)
                onCloseRequested: if (root.openFontPicker === modelData.role) root.openFontPicker = ""
                onChosen: family => {
                    root._setOwnFont(modelData.role, family);
                    root.openFontPicker = "";
                }
            }
        }
    }

    // 4. Icons: UI symbols Standard / Bold + App icon theme
    SettingsSection {
        title: "Icons"

        SettingsRow {
            label: "UI symbols"
            note: "How heavy the symbols in panels and menus look"
            divider: false

            SegmentedControl {
                Layout.preferredWidth: Math.round((root.sm.choiceWidth ?? 124) * 1.45 * Theme.textScale)
                model: [
                    { id: "standard", label: "Standard" },
                    { id: "bold", label: "Bold" }
                ]
                activeId: Settings.appearance.symbols ?? "standard"
                enabled: root.canEdit
                onSelected: id => SettingsSystem.applyLook({ appearance: { symbols: id } })
            }
        }

        SettingsRow {
            label: "App icon theme"
            note: root.iconThemesAvailable
                ? "Changes may need a shell restart to appear in the dock"
                : root.iconThemeReason

            SettingsChoice {
                label: "App icon theme"
                model: root.iconThemes.map(t => ({ label: t.name, value: t.id }))
                selectedValue: root.iconThemeCurrent
                enabled: root.canEdit && root.iconThemesAvailable && !root.iconThemeLoading && !iconThemeSetProc.running
                onSelected: value => root._setIconTheme(String(value))
            }
        }

        SettingsError {
            message: root.iconThemeError
        }
    }

    // 5. Subpages: Windows & title bars
    SettingsSection {
        title: "More"

        SettingsRow {
            label: "Windows & title bars"
            note: "Borders, corners, gaps and window buttons"
            divider: false

            SettingsAction {
                text: "Open"
                iconName: "chevron_right"
                enabled: root.canEdit
                onClicked: root.subpage = "windows"
            }
        }

        SettingsRow {
            label: "Advanced theme"
            note: Settings.appearance.theme ? ("Custom · " + Settings.appearance.theme) : "Create, edit, import and export themes"

            SettingsAction {
                text: "Open"
                iconName: "chevron_right"
                enabled: root.canEdit
                onClicked: root.subpage = "theme"
            }
        }
    }
    } // end main Appearance sections

    Process {
        id: iconThemeListProc
        command: ["python3", root._appsHelper, "icon-themes"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.iconThemeLoading = false;
                try {
                    const data = JSON.parse(text);
                    root.iconThemes = Array.isArray(data.themes) ? data.themes : [];
                    root.iconThemeCurrent = String(data.current ?? "");
                    root.iconThemesAvailable = data.available !== false;
                    root.iconThemeReason = String(data.reason ?? "");
                } catch (e) {
                    root.iconThemeError = "Could not read installed icon themes.";
                }
            }
        }
    }

    Process {
        id: iconThemeSetProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(text);
                    if (data.error)
                        root.iconThemeError = String(data.error);
                    else if (data.id)
                        root.iconThemeCurrent = String(data.id);
                } catch (e) {
                    root.iconThemeError = "Could not change the icon theme.";
                }
            }
        }
    }

    Process {
        id: allFontsProc
        command: ["fc-list", "--format", "%{family[0]}\n"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.allFontsLoading = false;
                root.allFontsLoaded = true;
                root.allFontFamilies = root._parseFontFamilies(text);
            }
        }
        onExited: code => {
            if (code !== 0) {
                root.allFontsLoading = false;
                root.allFontsError = "Could not read installed fonts.";
            }
        }
    }

    Process {
        id: monoFontsProc
        command: ["fc-list", ":spacing=100", "--format", "%{family[0]}\n"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.monoFontsLoading = false;
                root.monoFontsLoaded = true;
                root.monoFontFamilies = root._parseFontFamilies(text);
            }
        }
        onExited: code => {
            if (code !== 0) {
                root.monoFontsLoading = false;
                root.monoFontsError = "Could not read monospace fonts.";
            }
        }
    }
}
