import QtQuick
import QtQuick.Layouts
import qs.services

// Drill-in subpage for window borders, corners, gaps and hyprbars title bars.
ColumnLayout {
    id: root

    signal backRequested()

    readonly property var sm: Theme.component.settings ?? ({})
    readonly property var am: Theme.component.appearance ?? ({})
    readonly property var win: Settings.windows
    // The sliders compare with what is saved: `win` already follows their own preview.
    readonly property var saved: Object.assign({}, Settings.windows, { barHeight: 30, rounding: 12 }, Settings.savedLook.windows)
    readonly property bool canEdit: SettingsSystem.managed && Settings.ready && !SettingsSystem.confirming
    readonly property bool maxCollides: {
        const p = Theme.activeAccentPreset;
        return !!(p && (p.warnCollide || p.errCollide));
    }
    readonly property color barColor: {
        const c = Theme.color.surface;
        return Qt.rgba(c.r, c.g, c.b, 1.0);
    }
    readonly property var barButtonsLeft: [
        { glyph: "×", col: Theme.color.error },
        { glyph: "+", col: root.maxCollides ? Theme.color.text : Theme.color.accent },
        { glyph: "−", col: Theme.color.warning }
    ]
    readonly property var barButtonsRight: [
        { glyph: "−", col: Theme.color.warning },
        { glyph: "+", col: root.maxCollides ? Theme.color.text : Theme.color.accent },
        { glyph: "×", col: Theme.color.error }
    ]

    spacing: sm.sectionGap ?? 16

    function _gapPreviewPad(gaps) {
        switch (gaps) {
        case "none": return 0;
        case "tight": return 4;
        case "spacious": return 16;
        default: return 10;
        }
    }

    function _readableInk(bg) {
        const hex = "#"
            + Math.round(bg.r * 255).toString(16).padStart(2, "0")
            + Math.round(bg.g * 255).toString(16).padStart(2, "0")
            + Math.round(bg.b * 255).toString(16).padStart(2, "0");
        return Theme.contrast(hex, "#FFFFFF") >= 4.5 ? "#FFFFFF" : "#000000";
    }

    function _update(patch) {
        SettingsSystem.applyLook({ windows: patch });
    }

    Component.onDestruction: SettingsSystem.cancelPreview()

    PageHeader {
        Layout.fillWidth: true
        title: "Windows & title bars"
        activeFocusOnTab: true
        backFocused: activeFocus
        Accessible.role: Accessible.Button
        Accessible.name: "Back to Appearance"
        Accessible.onPressAction: root.backRequested()
        Keys.onSpacePressed: root.backRequested()
        Keys.onReturnPressed: root.backRequested()
        Keys.onEnterPressed: root.backRequested()
        onBackClicked: root.backRequested()
    }

    SettingsWarning {
        message: SettingsSystem.managed ? "" : SettingsSystem.managedReason
    }

    SettingsError {
        message: SettingsSystem.appearanceError
    }

    // One reusable button circle matching gen-look.py (dots 12 px, mono grey 12 px, glyphs 18 px)
    Component {
        id: barBtnComp
        Rectangle {
            required property var modelData
            readonly property bool isGlyph: root.win.buttonStyle === "glyphs"
            readonly property bool isMono: root.win.buttonStyle === "mono"
            readonly property color bg: isMono ? Theme.color.textMuted : modelData.col
            width: isGlyph ? 18 : 12
            height: width
            radius: width / 2
            color: bg

            Text {
                visible: parent.isGlyph
                anchors.centerIn: parent
                text: parent.modelData.glyph
                textFormat: Text.PlainText
                color: root._readableInk(parent.bg)
                font.family: Theme.font.ui
                font.pixelSize: 11
                font.weight: Font.Medium
                lineHeight: 1.0
                renderType: Text.NativeRendering
            }
        }
    }

    // Live window preview
    Rectangle {
        Layout.fillWidth: true
        Layout.preferredHeight: Math.round((root.am.windowPreviewHeight ?? 124) * Theme.textScale)
        radius: Theme.radius.panel ?? 14
        color: Theme.color.well
        border.width: Theme.hairlineWidth
        border.color: Theme.color.hairline
        clip: true

        Rectangle {
            id: previewWin
            anchors.fill: parent
            anchors.margins: root._gapPreviewPad(root.win.gaps) + (root.am.windowPreviewPad ?? 12)
            radius: root.win.rounding
            color: Theme.color.tile

            Rectangle {
                anchors.fill: parent
                z: 1
                radius: parent.radius
                color: "transparent"
                border.width: root.win.border
                border.color: root.win.accentBorder ? Theme.color.accent : Theme.color.hairlineFocus
            }

            Behavior on anchors.margins { NumberAnimation { duration: Theme.motion.quick ?? 140 } }
            Behavior on radius { NumberAnimation { duration: Theme.motion.quick ?? 140 } }

            ColumnLayout {
                anchors.fill: parent
                spacing: 0

                // Simulated hyprbars title bar
                Item {
                    id: previewBar
                    visible: !!root.win.titleBars
                    Layout.fillWidth: true
                    Layout.preferredHeight: root.win.barHeight

                    Rectangle {
                        anchors.fill: parent
                        color: root.barColor
                        topLeftRadius: previewWin.radius
                        topRightRadius: previewWin.radius
                    }

                    // Title centred over the whole window, or left-aligned clear of buttons
                    Text {
                        id: barTitle
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.horizontalCenter: root.win.titleAlign === "center" ? parent.horizontalCenter : undefined
                        anchors.left: root.win.titleAlign === "left" ? parent.left : undefined
                        anchors.leftMargin: root.win.titleAlign === "left"
                            ? (root.win.buttonSide === "left" ? (leftBtns.width + 20) : 12)
                            : 0
                        text: "Terminal"
                        textFormat: Text.PlainText
                        color: Theme.color.textSecondary
                        font.family: Theme.font.ui
                        font.pixelSize: 10
                        font.weight: Font.Medium
                        elide: Text.ElideRight
                    }

                    Row {
                        id: leftBtns
                        visible: root.win.buttonSide === "left"
                        anchors.left: parent.left
                        anchors.leftMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 6

                        Repeater {
                            model: root.barButtonsLeft
                            delegate: barBtnComp
                        }
                    }

                    Row {
                        id: rightBtns
                        visible: root.win.buttonSide === "right"
                        anchors.right: parent.right
                        anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 6

                        Repeater {
                            model: root.barButtonsRight
                            delegate: barBtnComp
                        }
                    }
                }

                HDivider {
                    visible: !!root.win.titleBars
                    Layout.fillWidth: true
                    color: Theme.color.divider
                }

                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    Text {
                        anchors.centerIn: parent
                        text: root.win.gaps.charAt(0).toUpperCase() + root.win.gaps.slice(1) + " gaps · "
                            + root.win.rounding + " px radius · " + root.win.border + " px border"
                        textFormat: Text.PlainText
                        color: Theme.color.textSecondary
                        font.family: Theme.font.mono
                        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                        font.features: ({ "tnum": 1 })
                    }
                }
            }
        }
    }

    SettingsSection {
        title: "Title bars"

        SettingsRow {
            label: "Show title bars"
            note: "The bar with a window's name and buttons"
            divider: false

            SettingsSwitch {
                label: "Show title bars"
                checked: !!root.win.titleBars
                enabled: root.canEdit
                onToggled: next => root._update({ titleBars: next })
            }
        }

        SettingsRow {
            label: "Bar height"
            note: "24 to 38 px"

            SettingsSlider {
                id: barHeightSlider
                label: "Title bar height"
                enabled: root.canEdit && !!root.win.titleBars
                value: root.saved.barHeight
                minimum: 24
                maximum: 38
                step: 2
                format: v => Math.round(v) + " px"
                error: SettingsSystem.appearanceError
                onShownValueChanged: {
                    if (barHeightSlider._drag !== null)
                        SettingsSystem.previewLook({ windows: { barHeight: Math.round(shownValue) } });
                }
                onCommitted: v => root._update({ barHeight: Math.round(v) })
                onCanceled: SettingsSystem.cancelPreview()
            }
        }

        SettingsRow {
            label: "Title alignment"

            SegmentedControl {
                Layout.preferredWidth: Math.round((root.sm.choiceWidth ?? 124) * 1.45 * Theme.textScale)
                model: [
                    { id: "left", label: "Left" },
                    { id: "center", label: "Centre" }
                ]
                activeId: root.win.titleAlign
                enabled: root.canEdit && !!root.win.titleBars
                onSelected: id => root._update({ titleAlign: id })
            }
        }

        SettingsRow {
            label: "Window buttons"

            SegmentedControl {
                Layout.preferredWidth: Math.round((root.sm.choiceWidth ?? 124) * 1.9 * Theme.textScale)
                model: [
                    { id: "right", label: "Right" },
                    { id: "left", label: "Left" },
                    { id: "hidden", label: "Hidden" }
                ]
                activeId: root.win.buttonSide
                enabled: root.canEdit && !!root.win.titleBars
                onSelected: id => root._update({ buttonSide: id })
            }
        }

        SettingsRow {
            label: "Button style"
            note: "Coloured dots, grey dots or symbols"

            SegmentedControl {
                Layout.preferredWidth: Math.round((root.sm.choiceWidth ?? 124) * 1.9 * Theme.textScale)
                model: [
                    { id: "dots", label: "Dots" },
                    { id: "mono", label: "Grey" },
                    { id: "glyphs", label: "Symbols" }
                ]
                activeId: root.win.buttonStyle
                enabled: root.canEdit && !!root.win.titleBars && root.win.buttonSide !== "hidden"
                onSelected: id => root._update({ buttonStyle: id })
            }
        }
    }

    SettingsSection {
        title: "Shape & spacing"

        SettingsRow {
            label: "Corner radius"
            note: "0 to 20 px"
            divider: false

            SettingsSlider {
                id: radiusSlider
                label: "Corner radius"
                enabled: root.canEdit
                value: root.saved.rounding
                minimum: 0
                maximum: 20
                step: 2
                format: v => Math.round(v) + " px"
                error: SettingsSystem.appearanceError
                onShownValueChanged: {
                    if (radiusSlider._drag !== null)
                        SettingsSystem.previewLook({ windows: { rounding: Math.round(shownValue) } });
                }
                onCommitted: v => root._update({ rounding: Math.round(v) })
                onCanceled: SettingsSystem.cancelPreview()
            }
        }

        SettingsRow {
            label: "Border width"

            SegmentedControl {
                Layout.preferredWidth: Math.round((root.sm.choiceWidth ?? 124) * 1.8 * Theme.textScale)
                model: [
                    { id: "0", label: "Off" },
                    { id: "1", label: "1 px" },
                    { id: "2", label: "2 px" }
                ]
                activeId: String(root.win.border)
                enabled: root.canEdit
                onSelected: id => root._update({ border: Number(id) })
            }
        }

        SettingsRow {
            label: "Accent active border"
            note: "Outline the focused window in the accent colour"

            SettingsSwitch {
                label: "Accent active border"
                checked: !!root.win.accentBorder
                enabled: root.canEdit && root.win.border > 0
                onToggled: next => root._update({ accentBorder: next })
            }
        }

        SettingsRow {
            label: "Gaps"
            note: "Inner and outer spacing around windows"

            SegmentedControl {
                Layout.preferredWidth: Math.round((root.sm.choiceWidth ?? 124) * 2.2 * Theme.textScale)
                model: [
                    { id: "none", label: "None" },
                    { id: "tight", label: "Tight" },
                    { id: "standard", label: "Standard" },
                    { id: "spacious", label: "Spacious" }
                ]
                activeId: root.win.gaps
                enabled: root.canEdit
                onSelected: id => root._update({ gaps: id })
            }
        }
    }
}
