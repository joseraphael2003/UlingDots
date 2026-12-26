import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.components
import qs.services

// Primary-screen details anchored under the AI usage island.
PanelWindow {
    id: root

    property bool shown: false

    readonly property var tokens: Theme.component?.aiUsage
    readonly property var anchorIslands: ShellRegistry.islandsFor(root.screen?.name ?? "")
    readonly property bool anchorShown: anchorIslands?.aiUsageShown ?? false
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
    readonly property real targetX: {
        const anchorX = anchorIslands?.aiUsageLeftX ?? sideGap;
        const screenW = root.screen?.width ?? 2560;
        const maxX = Math.max(sideGap, screenW - sideGap - panelWidth);
        return Math.round(Math.max(sideGap, Math.min(maxX, anchorX)));
    }

    function open() {
        if (anchorShown)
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

    onAnchorShownChanged: {
        if (!anchorShown)
            close();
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
            color: Theme.popupShadowColor ?? Theme.c("rgba(0,0,0,0.40)")
        }

        Rectangle {
            id: panel
            x: root.shadowBlur
            y: root.topShadowPad
            width: root.panelWidth
            height: contentLoader.item ? Math.ceil(contentLoader.item.desiredHeight) : 1
            radius: Theme.radius?.outer ?? 20
            color: Theme.color?.surface ?? Theme.c("rgba(13,13,15,0.90)")
            border.width: Theme.hairlineWidth ?? 1
            border.color: Theme.color?.hairline ?? Theme.c("rgba(255,255,255,0.09)")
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
        id: unavailableLabel
        text: "unavailable"
        font.family: Theme.font?.mono ?? "Space Mono"
        font.pixelSize: Theme.fontSizes?.mono?.caption ?? 10
    }

    component MonoLabel: Text {
        textFormat: Text.PlainText
        color: Theme.color?.textSecondary ?? "#A1A1AA"
        font.family: Theme.font?.mono ?? "Space Mono"
        font.pixelSize: Theme.fontSizes?.mono?.caption ?? 10
        font.features: ({ "tnum": 1 })
        renderType: Text.NativeRendering
    }

    component UiLabel: Text {
        textFormat: Text.PlainText
        color: Theme.color?.text ?? "#F5F5F7"
        font.family: Theme.font?.ui ?? "Space Grotesk"
        font.pixelSize: Theme.fontSizes?.ui?.menu ?? 12
        renderType: Text.NativeRendering
    }

    component ServiceHeading: RowLayout {
        id: heading
        required property string service
        required property url brandIcon
        required property color brandColor
        property string plan: ""

        Layout.fillWidth: true
        Layout.bottomMargin: root.tokens?.popupServiceHeadingGap ?? 8
        spacing: root.columnGap

        Item {
            implicitWidth: root.brandIconSize
            implicitHeight: root.brandIconSize
            Layout.alignment: Qt.AlignVCenter

            Image {
                id: brandMask
                readonly property real dpr: Screen.devicePixelRatio || 1
                anchors.fill: parent
                source: heading.brandIcon
                sourceSize: Qt.size(Math.ceil(width * dpr), Math.ceil(height * dpr))
                visible: false
            }

            MultiEffect {
                anchors.fill: brandMask
                source: brandMask
                // Raise the black SVG to white before tinting; keep its alpha.
                brightness: 1
                colorization: 1
                colorizationColor: heading.brandColor
            }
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
                text: heading.service
                font.pixelSize: root.tokens?.popupServiceFontSize ?? Theme.fontSizes?.ui?.body ?? 13
            }

            MonoLabel {
                id: planName
                anchors.left: serviceName.right
                anchors.leftMargin: root.columnGap
                anchors.right: parent.right
                anchors.baseline: serviceName.baseline
                text: heading.plan
                visible: text !== ""
                elide: Text.ElideRight
            }
        }
    }

    component ModelHeading: MonoLabel {
        Layout.bottomMargin: root.tokens?.popupGroupHeadingGap ?? 4
        color: Theme.color?.textMuted ?? "#6E6E76"
        font.letterSpacing: (Theme.fontSizes?.mono?.caption ?? 10) * (Theme.tracking?.label ?? 0.08)
    }

    component ServiceDivider: HDivider {
        Layout.topMargin: root.sectionGap
        Layout.bottomMargin: root.sectionGap
    }

    component MetricPair: ColumnLayout {
        id: pair
        required property int firstMetric

        Layout.fillWidth: true
        spacing: root.tokens?.popupMetricGap ?? 4

        Repeater {
            model: 2

            RowLayout {
                id: metricRow
                required property int index
                readonly property var metric: AiUsage.metrics[pair.firstMetric + index]
                readonly property bool unavailable: metric.status === "unavailable"
                readonly property bool warn: metric.status === "warn"
                readonly property bool critical: metric.status === "crit"

                Layout.fillWidth: true
                spacing: root.columnGap

                MonoLabel {
                    Layout.preferredWidth: root.tokens?.popupTagWidth ?? 18
                    text: metricRow.index === 0 ? "5H" : "7D"
                }

                DotGrid {
                    Layout.fillWidth: true
                    // Use the space left by the labels, not the grid's content width.
                    Layout.preferredWidth: 0
                    implicitWidth: 0 // width comes from the layout; cols follow it
                    cols: Math.floor(width / pitch)
                    rows: root.tokens?.popupMeterRows ?? 3
                    pitch: Theme.dots?.specs?.bar?.pitch ?? 4
                    dotSize: Theme.dots?.specs?.bar?.size ?? 2
                    round: false
                    accentColor: Theme.color?.aiUsage?.[metricRow.metric.service] ?? Theme.color.accent
                    revision: metricRow.unavailable ? 0 : Math.round(metricRow.metric.leftPct * cols / 100)
                    lit: (x, y) => x < revision ? 1 : 0
                }

                MonoLabel {
                    Layout.preferredWidth: root.tokens?.popupValueWidth ?? 36
                    horizontalAlignment: Text.AlignRight
                    text: metricRow.unavailable ? "–" : `${metricRow.warn || metricRow.critical ? "!" : ""}${metricRow.metric.leftPct}%`
                    color: metricRow.critical ? (Theme.color?.error ?? "#FF3B30")
                        : metricRow.warn ? (Theme.color?.warning ?? "#FFB000")
                        : (Theme.color?.text ?? "#F5F5F7")
                    font.pixelSize: Theme.fontSizes?.mono?.body ?? 12
                }

                MonoLabel {
                    Layout.preferredWidth: Math.ceil(unavailableLabel.advanceWidth)
                    horizontalAlignment: Text.AlignRight
                    text: metricRow.unavailable ? unavailableLabel.text : AiUsage.resetLabel(metricRow.metric.resetsAtMs)
                }
            }
        }
    }

    Component {
        id: usageContent

        Item {
            readonly property real desiredHeight: body.implicitHeight + root.padY * 2

            ColumnLayout {
                id: body
                anchors {
                    fill: parent
                    leftMargin: root.padX
                    rightMargin: root.padX
                    topMargin: root.padY
                    bottomMargin: root.padY
                }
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

                ServiceDivider { Layout.topMargin: 0 }

                ServiceHeading {
                    service: "Claude"
                    brandIcon: Qt.resolvedUrl("../assets/brand/claude.svg")
                    brandColor: Theme.color?.aiUsage?.claude ?? "#D97757"
                    plan: AiUsage.metrics[0].subtitle.replace(/^Claude(?: |$)/, "")
                }
                MetricPair { firstMetric: 0 }

                ServiceDivider {}

                ServiceHeading {
                    service: "Codex"
                    brandIcon: Qt.resolvedUrl("../assets/brand/openai.svg")
                    brandColor: Theme.color?.aiUsage?.codex ?? "#F5F5F7"
                    plan: AiUsage.metrics[2].subtitle
                }
                MetricPair { firstMetric: 2 }

                ServiceDivider {}

                ServiceHeading {
                    service: "Antigravity"
                    brandIcon: Qt.resolvedUrl("../assets/brand/antigravity.svg")
                    brandColor: Theme.color?.aiUsage?.antigravity ?? "#2EC4B6"
                }
                ModelHeading { text: AiUsage.metrics[4].subtitle.toUpperCase() }
                MetricPair { firstMetric: 4 }

                ModelHeading {
                    Layout.topMargin: root.sectionGap
                    text: AiUsage.metrics[6].subtitle.toUpperCase()
                }
                MetricPair {
                    Layout.bottomMargin: Theme.space?.unit ?? 4
                    firstMetric: 6
                }
            }
        }
    }
}
