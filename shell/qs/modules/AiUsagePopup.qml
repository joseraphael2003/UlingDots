import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.components
import qs.services

// Details, below the AI usage item of the top bar.
PanelWindow {
    id: root

    property bool shown: false

    readonly property var tokens: Theme.component?.aiUsage
    readonly property real panelWidth: tokens?.popupWidth ?? 360
    readonly property real padX: tokens?.popupPadX ?? 12
    readonly property real padY: tokens?.popupPadY ?? 12
    readonly property real sectionGap: tokens?.popupSectionGap ?? 12
    readonly property real columnGap: tokens?.popupColumnGap ?? 8
    readonly property real brandIconSize: tokens?.popupBrandIconSize ?? 14
    readonly property real sideGap: Theme.layout?.island?.sideGap ?? 12
    readonly property real topOffset: (Theme.layout?.island?.topGap ?? 6)
        + (Theme.layout?.island?.height ?? 28)
        + (Theme.layout?.popup?.gapBelowIsland ?? 8)
    readonly property int shadowBlur: Theme.elevation?.popupShadow?.blur ?? 24
    readonly property int shadowOffsetY: Theme.elevation?.popupShadow?.y ?? 8
    readonly property int topShadowPad: Math.min(shadowBlur, Math.round(topOffset))
    readonly property int bottomShadowPad: shadowBlur + shadowOffsetY
    readonly property real panelMaxHeight: Math.max(1, (screen?.height ?? Infinity) - topOffset - bottomShadowPad)
    readonly property real targetX: {
        const anchorX = ShellRegistry.popupAnchorX("aiUsagePopup", sideGap);
        const screenW = root.screen?.width ?? 2560;
        const maxX = Math.max(sideGap, screenW - sideGap - panelWidth);
        return Math.round(Math.max(sideGap, Math.min(maxX, anchorX)));
    }

    function open() {
        shown = true;
    }

    function close() {
        shown = false;
    }

    function toggle() {
        if (shown)
            close();
        else
            open();
    }

    onShownChanged: {
        AiUsage.panelVisible = shown;
        if (shown) {
            AiUsage.refresh();
            Qt.callLater(() => {
                if (root.shown)
                    keyScope.forceActiveFocus();
            });
        }
    }

    Component.onCompleted: {
        ShellRegistry.aiUsagePopup = root;
        AiUsage.panelVisible = shown;
    }
    Component.onDestruction: {
        if (ShellRegistry.aiUsagePopup === root) {
            ShellRegistry.aiUsagePopup = null;
            AiUsage.panelVisible = false;
        }
    }

    visible: shown
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "uling-dots-popup-ai-usage"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: root.shown ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    anchors {
        top: true
        left: true
    }
    margins.top: Math.round(topOffset) - topShadowPad
    margins.left: targetX - shadowBlur
    implicitWidth: Math.ceil(panelWidth + shadowBlur * 2)
    implicitHeight: Math.ceil(panel.height + topShadowPad + bottomShadowPad)

    Region { id: emptyMask }
    Region { id: panelMask; item: panel }
    mask: root.visible ? panelMask : emptyMask

    HyprlandFocusGrab {
        active: root.visible && !Capture.active
        windows: [root]
        onCleared: {
            if (root.shown)
                root.close();
        }
    }

    Item {
        id: keyScope
        anchors.fill: parent
        focus: root.visible
        Keys.onEscapePressed: root.close()

        RectangularShadow {
            anchors.fill: panel
            offset: Qt.vector2d(0, root.shadowOffsetY)
            blur: root.shadowBlur
            radius: panel.radius
            color: Theme.popupShadowColor
        }

        Rectangle {
            id: panel
            x: root.shadowBlur
            y: root.topShadowPad
            width: root.panelWidth
            height: contentLoader.item ? Math.min(root.panelMaxHeight, Math.ceil(contentLoader.item.contentHeight)) : 1
            radius: Theme.radius?.outer ?? 20
            color: Theme.color.panel
            border.width: Theme.hairlineWidth
            border.color: Theme.color.hairline
            clip: true

            Loader {
                id: contentLoader
                anchors.fill: parent
                active: root.shown
                sourceComponent: usageContent
            }
        }
    }

    TextMetrics {
        id: resetMetrics
        text: "00d 00h 00m"
        font.family: Theme.font?.mono ?? "Space Mono"
        font.pixelSize: Theme.fontSizes?.mono?.caption ?? 10
    }

    component MonoLabel: Text {
        textFormat: Text.PlainText
        color: Theme.color.textSecondary
        font.family: Theme.font?.mono ?? "Space Mono"
        font.pixelSize: Theme.fontSizes?.mono?.caption ?? 10
        font.features: ({ "tnum": 1 })
        renderType: Text.NativeRendering
    }

    component UiLabel: Text {
        textFormat: Text.PlainText
        color: Theme.color.text
        font.family: Theme.font?.ui ?? "Space Grotesk"
        font.pixelSize: Theme.fontSizes?.ui?.menu ?? 12
        renderType: Text.NativeRendering
    }

    component ServiceHeading: RowLayout {
        id: heading
        required property var service

        Layout.fillWidth: true
        Layout.bottomMargin: root.tokens?.popupServiceHeadingGap ?? 8
        spacing: root.columnGap

        BrandIcon {
            Layout.alignment: Qt.AlignVCenter
            size: root.brandIconSize
            source: heading.service.icon
            color: heading.service.color
        }

        Item {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
            baselineOffset: Math.max(serviceName.baselineOffset, planName.visible ? planName.baselineOffset : 0)
            implicitHeight: baselineOffset + Math.max(
                serviceName.implicitHeight - serviceName.baselineOffset,
                planName.visible ? planName.implicitHeight - planName.baselineOffset : 0)

            UiLabel {
                id: serviceName
                anchors.left: parent.left
                anchors.baseline: parent.baseline
                text: heading.service.name
                font.pixelSize: root.tokens?.popupServiceFontSize ?? Theme.fontSizes?.ui?.body ?? 13
            }

            MonoLabel {
                id: planName
                anchors.left: serviceName.right
                anchors.leftMargin: root.columnGap
                anchors.right: parent.right
                anchors.baseline: serviceName.baseline
                text: heading.service.plan
                visible: text !== ""
                elide: Text.ElideRight
            }
        }
    }

    component ModelHeading: MonoLabel {
        Layout.bottomMargin: root.tokens?.popupGroupHeadingGap ?? 4
        color: Theme.color.textMuted
        font.letterSpacing: (Theme.fontSizes?.mono?.caption ?? 10) * (Theme.tracking?.label ?? 0.08)
    }

    component ServiceDivider: HDivider {
        Layout.topMargin: root.sectionGap
        Layout.bottomMargin: root.sectionGap
    }

    component MetricRow: RowLayout {
        id: metricRow
        required property var modelData
        required property color accent
        readonly property bool warn: modelData.status === "warn"
        readonly property bool critical: modelData.status === "crit"

        Layout.fillWidth: true
        spacing: root.columnGap

        MonoLabel {
            Layout.preferredWidth: Math.max(root.tokens?.popupTagWidth ?? 18, implicitWidth)
            text: metricRow.modelData.label
        }

        // A balance has no meter; its value sits on the right.
        Item {
            visible: metricRow.modelData.value !== ""
            Layout.fillWidth: true
        }

        Meter {
            visible: metricRow.modelData.value === ""
            Layout.fillWidth: true
            Layout.preferredWidth: 0
            implicitWidth: 0
            rows: root.tokens?.popupMeterRows ?? 3
            pitch: Theme.dots?.specs?.bar?.pitch ?? 4
            dotSize: Theme.dots?.specs?.bar?.size ?? 2
            fillColor: metricRow.accent
            value: Math.max(0, Math.min(1, metricRow.modelData.leftPct / 100))
        }

        MonoLabel {
            Layout.preferredWidth: Math.max(root.tokens?.popupValueWidth ?? 36, implicitWidth)
            horizontalAlignment: Text.AlignRight
            text: metricRow.modelData.value || `${metricRow.warn || metricRow.critical ? "!" : ""}${metricRow.modelData.leftPct}%`
            color: metricRow.critical ? Theme.color.errorText
                : metricRow.warn ? Theme.color.warningText
                : Theme.color.text
            font.pixelSize: Theme.fontSizes?.mono?.body ?? 12
        }

        MonoLabel {
            visible: metricRow.modelData.value === "" || metricRow.modelData.resetsAtMs > 0
            Layout.preferredWidth: Math.ceil(resetMetrics.advanceWidth)
            horizontalAlignment: Text.AlignRight
            text: AiUsage.resetLabel(metricRow.modelData.resetsAtMs)
        }
    }

    Component {
        id: usageContent

        Flickable {
            contentHeight: body.implicitHeight + root.padY * 2
            boundsBehavior: Flickable.StopAtBounds
            interactive: contentHeight > height
            clip: true

            ColumnLayout {
                id: body
                x: root.padX
                y: root.padY
                width: root.panelWidth - root.padX * 2
                spacing: 0

                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: root.tokens?.popupHeaderPadTop ?? 2
                    Layout.bottomMargin: root.tokens?.popupHeaderGap ?? 10
                    spacing: root.columnGap

                    UiLabel {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignBaseline
                        text: "AI usage"
                        font.pixelSize: Theme.fontSizes?.ui?.title ?? 15
                    }

                    MonoLabel {
                        Layout.alignment: Qt.AlignBaseline
                        text: "% left · Resets in"
                    }
                }

                Repeater {
                    model: AiUsage.services

                    ColumnLayout {
                        id: section
                        required property var modelData
                        required property int index
                        Layout.fillWidth: true
                        spacing: 0

                        ServiceDivider { Layout.topMargin: section.index > 0 ? root.sectionGap : 0 }
                        ServiceHeading { service: section.modelData }

                        MonoLabel {
                            visible: !section.modelData.fresh
                            Layout.fillWidth: true
                            wrapMode: Text.WordWrap
                            text: section.modelData.error || (AiUsage.busy ? "Loading…" : "Unavailable")
                        }

                        Repeater {
                            model: section.modelData.groups

                            ColumnLayout {
                                id: groupColumn
                                required property var modelData
                                required property int index
                                Layout.fillWidth: true
                                Layout.topMargin: index > 0 ? root.sectionGap : 0
                                spacing: root.tokens?.popupMetricGap ?? 4

                                ModelHeading {
                                    visible: text !== ""
                                    Layout.bottomMargin: 0
                                    text: groupColumn.modelData.title.toUpperCase()
                                }

                                Repeater {
                                    model: groupColumn.modelData.windows
                                    MetricRow { accent: section.modelData.color }
                                }
                            }
                        }
                    }
                }

                Item { implicitHeight: Theme.space?.unit ?? 4 }
            }
        }
    }
}
