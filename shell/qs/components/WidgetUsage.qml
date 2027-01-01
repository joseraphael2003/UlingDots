import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules

// Desktop AI Usage widget (2x1).
// Shows up to 3 services from AiUsage (real names, window labels, balances, resets).
// Click opens AiUsagePopup, or Settings -> AI usage when no tools are installed.
WidgetCard {
    id: root

    property string size: "2x1"
    property bool live: false

    readonly property bool compact: Theme.textScale >= 1.2
    readonly property var tok: Theme.component.desktopWidgets ?? ({})
    readonly property real pad: tok.pad ?? 14
    readonly property real innerGap: tok.innerGap ?? 8
    readonly property real tightGap: tok.tightGap ?? 4
    readonly property real iconSize: tok.usageIconSize ?? 14
    readonly property int meterRows: tok.usageMeterRows ?? 3
    readonly property real pctColWidth: Math.max(compact ? (tok.usagePctColCompact ?? 36) : (tok.usagePctCol ?? 30),
        _widest(entry => _valText(AiUsage.lowest(entry, 0))))
    readonly property real resetColWidth: _widest(entry => _resetText(AiUsage.lowest(entry, 0)))
    readonly property real d7ColWidth: _widest(entry => _secondText(AiUsage.lowest(entry, 1)))

    function _widest(textOf) {
        colMetrics.font; // measured again when the font or text size changes
        return Math.ceil(serviceRows.reduce((w, entry) => Math.max(w, colMetrics.advanceWidth(textOf(entry) || "")), 0));
    }

    FontMetrics {
        id: colMetrics
        font.family: Theme.font.mono
        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
        font.features: ({ "tnum": 1 })
    }

    // Three rows fit in 2x1; the popup lists every service.
    readonly property var serviceRows: AiUsage.services.slice(0, 3)
    readonly property bool anyFresh: AiUsage.services.some(s => s.fresh)
    readonly property bool isStale: !anyFresh && AiUsage.services.some(s => s.fetched)
    readonly property bool isUnavailable: AiUsage.available && !anyFresh && !isStale && !AiUsage.busy
    readonly property string stateLabel: {
        if (isStale)
            return "STALE";
        if (!anyFresh && AiUsage.busy)
            return "LOADING";
        if (!anyFresh)
            return "UNAVAILABLE";
        return "% LEFT";
    }

    function _valColor(metric) {
        if (!metric)
            return Theme.color.textMuted;
        if (metric.status === "crit")
            return Theme.color.errorText;
        if (metric.status === "warn")
            return Theme.color.warningText;
        return Theme.color.text;
    }

    function _valText(metric) {
        if (!metric)
            return "–";
        if (metric.value)
            return metric.value;
        const warn = metric.status === "warn" || metric.status === "crit";
        return (warn ? "!" : "") + metric.leftPct + "%";
    }

    function _resetText(metric) {
        if (!metric || !metric.resetsAtMs || metric.resetsAtMs <= 0)
            return "";
        return AiUsage.resetLabel(metric.resetsAtMs) || "";
    }

    function _secondText(metric) {
        if (!metric)
            return "";
        const label = metric.label ? metric.label + " " : "";
        return label + root._valText(metric);
    }

    onClicked: {
        if (!AiUsage.available)
            ShellRegistry.settingsWindow?.openPage("usage");
        else
            ShellRegistry.toggleFromIsland("aiUsagePopup", root.Window.window?.screen ?? null);
    }

    // Empty state: no AI tools installed
    ColumnLayout {
        visible: !AiUsage.available
        anchors {
            fill: parent
            margins: root.pad
        }
        spacing: root.tightGap

        Item { Layout.fillHeight: true }

        Icon {
            Layout.alignment: Qt.AlignHCenter
            name: "token"
            size: Theme.iconSizes.control ?? 20
            color: Theme.color.textSecondary
        }

        Text {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            text: "AI usage tools not found"
            textFormat: Text.PlainText
            color: Theme.color.text
            font.family: Theme.font.ui
            font.pixelSize: Theme.fontSizes.ui.menu ?? 12
            renderType: Text.NativeRendering
        }

        Text {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            text: "Click to open Settings"
            textFormat: Text.PlainText
            color: Theme.color.textSecondary
            font.family: Theme.font.mono
            font.pixelSize: Theme.fontSizes.mono.caption ?? 10
            renderType: Text.NativeRendering
        }

        Item { Layout.fillHeight: true }
    }

    // Unavailable state: single line + Refresh action
    ColumnLayout {
        visible: root.isUnavailable
        anchors {
            fill: parent
            margins: root.pad
        }
        spacing: root.innerGap

        WidgetHeader {
            title: "AI USAGE"
        }

        Item { Layout.fillHeight: true }

        Text {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            text: "Usage data unavailable"
            textFormat: Text.PlainText
            color: Theme.color.textSecondary
            font.family: Theme.font.ui
            font.pixelSize: Theme.fontSizes.ui.menu ?? 12
            renderType: Text.NativeRendering
        }

        PillButton {
            Layout.alignment: Qt.AlignHCenter
            buttonHeight: root.tok.focusBtnHeight ?? 24
            iconName: "refresh"
            text: "Refresh"
            variant: "default"
            onClicked: AiUsage.refreshNow()
        }

        Item { Layout.fillHeight: true }
    }

    // Data / Loading / Stale state
    ColumnLayout {
        visible: AiUsage.available && !root.isUnavailable
        anchors {
            fill: parent
            margins: root.pad
        }
        spacing: root.innerGap

        WidgetHeader {
            Layout.alignment: Qt.AlignTop
            title: "AI USAGE"
            meta: root.stateLabel
            metaColor: root.isStale ? Theme.color.warningText : Theme.color.textMuted
            statusIcon: root.isStale ? "warning" : ""
            statusColor: Theme.color.warning
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: root.tightGap

            Repeater {
                model: root.serviceRows

                RowLayout {
                    id: row
                    required property var modelData
                    readonly property var first: AiUsage.lowest(modelData, 0)
                    readonly property var second: AiUsage.lowest(modelData, 1)
                    readonly property bool isBalance: !!(first && first.value)
                    readonly property string resetStr: root._resetText(first)
                    readonly property string secondStr: root._secondText(second)

                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 6

                    BrandIcon {
                        Layout.alignment: Qt.AlignVCenter
                        size: root.iconSize
                        source: row.modelData.icon
                        color: row.modelData.color
                    }

                    // Plain balance or label when no meter applies
                    Text {
                        visible: row.isBalance
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: row.modelData.name || ""
                        textFormat: Text.PlainText
                        color: Theme.color.textSecondary
                        font.family: Theme.font.ui
                        font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                        renderType: Text.NativeRendering
                    }

                    Meter {
                        visible: !row.isBalance
                        Layout.fillWidth: true
                        Layout.preferredWidth: 0
                        implicitWidth: 0
                        rows: root.meterRows
                        pitch: Theme.dots.specs?.bar?.pitch ?? 4
                        dotSize: Theme.dots.specs?.bar?.size ?? 2
                        fillColor: row.modelData.color
                        hasData: (row.first?.leftPct ?? -1) >= 0
                        value: Math.max(0, Math.min(1, (row.first?.leftPct ?? 0) / 100))
                    }

                    Text {
                        Layout.preferredWidth: root.pctColWidth
                        horizontalAlignment: Text.AlignRight
                        text: root._valText(row.first)
                        textFormat: Text.PlainText
                        color: root._valColor(row.first)
                        font.family: Theme.font.mono
                        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                        font.features: ({ "tnum": 1 })
                        lineHeight: 1.0
                        renderType: Text.NativeRendering
                    }

                    Text {
                        visible: root.resetColWidth > 0
                        Layout.preferredWidth: root.resetColWidth
                        Layout.rightMargin: 4
                        horizontalAlignment: Text.AlignRight
                        text: row.resetStr
                        textFormat: Text.PlainText
                        color: Theme.color.textMuted
                        font.family: Theme.font.mono
                        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                        font.features: ({ "tnum": 1 })
                        lineHeight: 1.0
                        renderType: Text.NativeRendering
                    }

                    Text {
                        visible: root.d7ColWidth > 0
                        Layout.preferredWidth: root.d7ColWidth
                        horizontalAlignment: Text.AlignRight
                        text: row.secondStr
                        textFormat: Text.PlainText
                        color: row.second && (row.second.status === "warn" || row.second.status === "crit")
                            ? root._valColor(row.second)
                            : Theme.color.textSecondary
                        font.family: Theme.font.mono
                        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                        font.features: ({ "tnum": 1 })
                        lineHeight: 1.0
                        renderType: Text.NativeRendering
                    }
                }
            }
        }
    }
}
