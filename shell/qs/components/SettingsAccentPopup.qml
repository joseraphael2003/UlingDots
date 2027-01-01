import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as Basic
import qs.services

// Popup showing every accent preset for the active scheme (names + hex) and the Custom colour picker.
Basic.Popup {
    id: root

    property bool controlsEnabled: true
    property bool customOpen: false

    readonly property var am: Theme.component.appearance ?? ({})
    readonly property var sm: Theme.component.settings ?? ({})
    readonly property var presets: Theme.accentPresets
    readonly property string schemeName: Theme.schemes[Theme.scheme]?.name ?? Theme.scheme
    readonly property bool isCustomActive: String(Theme.activeAccentPreset?.id ?? "").startsWith("#")

    width: Math.round((am.accentPopupWidth ?? 340) * Theme.textScale)
    padding: am.accentPopupPad ?? 12
    modal: false
    focus: true
    closePolicy: Basic.Popup.CloseOnEscape | Basic.Popup.CloseOnPressOutside

    onOpened: {
        customOpen = isCustomActive;
    }

    onClosed: {
        SettingsSystem.cancelPreview();
    }

    background: Rectangle {
        radius: Theme.radius.panel ?? 14
        color: Theme.color.surface
        border.width: Theme.hairlineWidth
        border.color: Theme.color.hairlineFocus
    }

    contentItem: ColumnLayout {
        width: root.availableWidth
        spacing: root.am.accentPopupGap ?? 8

        RowLayout {
            Layout.fillWidth: true
            spacing: root.am.accentPopupGap ?? 8

            Text {
                Layout.fillWidth: true
                text: root.schemeName + " accents"
                textFormat: Text.PlainText
                color: Theme.color.text
                font.family: Theme.font.ui
                font.pixelSize: Theme.fontSizes.ui.body ?? 13
                font.weight: Font.Medium
                elide: Text.ElideRight
            }

            Text {
                text: Theme.accentHex.toUpperCase()
                textFormat: Text.PlainText
                color: Theme.color.textSecondary
                font.family: Theme.font.mono
                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                font.features: ({ "tnum": 1 })
            }
        }

        GridLayout {
            Layout.fillWidth: true
            columns: 2
            columnSpacing: root.am.accentPopupGap ?? 8
            rowSpacing: root.am.accentPopupGap ?? 8

            Repeater {
                model: root.presets
                delegate: Rectangle {
                    id: presetItem
                    required property var modelData
                    readonly property bool selected: Theme.activeAccentPreset?.id === modelData.id
                    readonly property bool hovered: presetMouse.containsMouse

                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    Layout.preferredHeight: Math.round((root.am.accentItemHeight ?? 36) * Theme.textScale)
                    radius: Theme.radius.control ?? 8
                    color: hovered ? Theme.color.hover : Theme.color.tile
                    border.width: (selected || activeFocus) ? (root.am.selectedBorderWidth ?? 2) : Theme.hairlineWidth
                    border.color: activeFocus ? Theme.color.text
                        : selected ? Theme.color.accent
                        : hovered ? Theme.color.hairlineFocus : Theme.color.hairline

                    activeFocusOnTab: root.controlsEnabled
                    Accessible.role: Accessible.RadioButton
                    Accessible.name: modelData.name + " " + modelData.accent
                    Accessible.checked: selected
                    Accessible.onPressAction: if (root.controlsEnabled) SettingsSystem.applyAccent(modelData.id)
                    Keys.onSpacePressed: if (root.controlsEnabled && !event.isAutoRepeat) SettingsSystem.applyAccent(modelData.id)
                    Keys.onReturnPressed: if (root.controlsEnabled && !event.isAutoRepeat) SettingsSystem.applyAccent(modelData.id)
                    Keys.onEnterPressed: if (root.controlsEnabled && !event.isAutoRepeat) SettingsSystem.applyAccent(modelData.id)

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: root.am.accentItemPadX ?? 10
                        anchors.rightMargin: anchors.leftMargin
                        spacing: root.am.accentPopupGap ?? 8

                        Rectangle {
                            readonly property real d: root.sm.accentSwatchSize ?? 24
                            Layout.preferredWidth: d
                            Layout.preferredHeight: d
                            radius: Theme.radius.pill ?? 999
                            color: Theme.c(presetItem.modelData.accent)
                            border.width: Theme.hairlineWidth
                            border.color: Theme.color.hairline

                            Icon {
                                anchors.centerIn: parent
                                visible: presetItem.selected
                                name: "check"
                                size: Theme.iconSizes.menu ?? 16
                                color: Theme.c(presetItem.modelData.onAccent)
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            spacing: 1

                            Text {
                                Layout.fillWidth: true
                                text: presetItem.modelData.name
                                textFormat: Text.PlainText
                                color: Theme.color.text
                                font.family: Theme.font.ui
                                font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                                elide: Text.ElideRight
                            }

                            Text {
                                Layout.fillWidth: true
                                text: String(presetItem.modelData.accent ?? "").toUpperCase()
                                textFormat: Text.PlainText
                                color: Theme.color.textSecondary
                                font.family: Theme.font.mono
                                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                                font.features: ({ "tnum": 1 })
                                elide: Text.ElideRight
                            }
                        }
                    }

                    MouseArea {
                        id: presetMouse
                        anchors.fill: parent
                        enabled: root.controlsEnabled
                        hoverEnabled: true
                        cursorShape: root.controlsEnabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: {
                            root.customOpen = false;
                            SettingsSystem.applyAccent(presetItem.modelData.id);
                        }
                    }
                }
            }
        }

        HDivider {
            Layout.fillWidth: true
            color: Theme.color.divider
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: root.am.accentPopupGap ?? 8

            Text {
                Layout.fillWidth: true
                text: "Custom colour"
                textFormat: Text.PlainText
                color: Theme.color.text
                font.family: Theme.font.ui
                font.pixelSize: Theme.fontSizes.ui.body ?? 13
            }

            SettingsAction {
                text: root.customOpen ? "Hide" : "Custom"
                iconName: root.customOpen ? "expand_less" : "tune"
                enabled: root.controlsEnabled
                onClicked: root.customOpen = !root.customOpen
            }
        }

        SettingsColorPicker {
            Layout.fillWidth: true
            visible: root.customOpen
            colorHex: Theme.accentHex
            surfaceHex: Theme.t.color?.surface ?? Theme.color.surface.toString()
            controlsEnabled: root.controlsEnabled
            onPreviewed: hex => {
                SettingsSystem.previewLook({
                    appearance: {
                        accents: Object.assign({}, Settings.appearance.accents, { [Theme.scheme]: hex })
                    }
                });
            }
            onCommitted: hex => {
                SettingsSystem.applyAccent(hex);
            }
            onCanceled: {
                SettingsSystem.cancelPreview();
            }
        }
    }
}
