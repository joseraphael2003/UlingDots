import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules

// Desktop AI Usage widget (2x1).
// Shows Claude, Codex and Antigravity 5h and 7d percent left with stale/loading states.
// Click opens AiUsagePopup on the current screen; right-click passes through.
Rectangle {
    id: root

    property string size: "2x1"
    property bool live: false

    readonly property var tok: Theme.component.desktopWidgets ?? ({})
    readonly property real pad: tok.pad ?? 14
    readonly property real innerGap: tok.innerGap ?? 8
    readonly property real tightGap: tok.tightGap ?? 4
    readonly property real iconSize: tok.usageIconSize ?? 14
    readonly property int meterRows: tok.usageMeterRows ?? 2
    readonly property real valueWidth: tok.usageValueWidth ?? 34
    readonly property real tagWidth: tok.usageTagWidth ?? 16

    // Three rows fit; the popup lists every service.
    readonly property var serviceRows: AiUsage.services.slice(0, 3)
    readonly property bool anyFresh: AiUsage.services.some(s => s.fresh)
    readonly property bool isStale: !anyFresh && AiUsage.services.some(s => s.fetched)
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
            return Theme.color.error;
        if (metric.status === "warn")
            return Theme.color.warning;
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

    radius: Theme.radius.outer ?? 20
    color: Theme.color.surface
    border.width: Theme.hairlineWidth
    border.color: Theme.color.hairline

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton
        cursorShape: Qt.PointingHandCursor
        onClicked: {
            if (!AiUsage.available)
                ShellRegistry.settingsWindow?.openPage("usage");
            else
                ShellRegistry.toggleFromIsland("aiUsagePopup", root.Window.window?.screen ?? null);
        }
    }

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
            wrapMode: Text.WordWrap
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

    ColumnLayout {
        visible: AiUsage.available
        anchors {
            fill: parent
            margins: root.pad
        }
        spacing: root.innerGap

        RowLayout {
            Layout.fillWidth: true
            spacing: root.tightGap

            Text {
                Layout.fillWidth: true
                elide: Text.ElideRight
                text: "AI USAGE"
                textFormat: Text.PlainText
                color: Theme.color.textMuted
                font.family: Theme.font.mono
                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                renderType: Text.NativeRendering
            }

            Icon {
                visible: root.isStale
                name: "warning"
                size: root.tok.smallIconSize ?? 14
                color: Theme.color.warning
            }

            Text {
                text: root.stateLabel
                textFormat: Text.PlainText
                color: root.isStale ? Theme.color.warning : Theme.color.textSecondary
                font.family: Theme.font.mono
                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                renderType: Text.NativeRendering
            }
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

                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: root.tightGap

                    BrandIcon {
                        Layout.alignment: Qt.AlignVCenter
                        size: root.iconSize
                        source: row.modelData.icon
                        color: row.modelData.color
                    }

                    // Shortest window
                    Text {
                        Layout.preferredWidth: Math.max(root.tagWidth, implicitWidth)
                        text: row.first?.label ?? ""
                        textFormat: Text.PlainText
                        color: Theme.color.textMuted
                        font.family: Theme.font.mono
                        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                        renderType: Text.NativeRendering
                    }

                    DotGrid {
                        Layout.fillWidth: true
                        Layout.preferredWidth: 0
                        implicitWidth: 0
                        cols: Math.max(1, Math.floor(width / pitch))
                        rows: root.meterRows
                        pitch: Theme.dots.specs?.bar?.pitch ?? 4
                        dotSize: Theme.dots.specs?.bar?.size ?? 2
                        round: false
                        accentColor: row.modelData.color
                        revision: Math.max(0, Math.round((row.first?.leftPct ?? -1) * cols / 100))
                        lit: (x, y) => x < revision ? 1 : 0
                    }

                    Text {
                        Layout.preferredWidth: Math.max(root.valueWidth, implicitWidth)
                        horizontalAlignment: Text.AlignRight
                        text: root._valText(row.first)
                        textFormat: Text.PlainText
                        color: root._valColor(row.first)
                        font.family: Theme.font.mono
                        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                        font.features: ({ "tnum": 1 })
                        renderType: Text.NativeRendering
                    }

                    // Next window
                    Text {
                        Layout.leftMargin: root.tightGap
                        Layout.preferredWidth: Math.max(root.tagWidth, implicitWidth)
                        text: row.second?.label ?? ""
                        textFormat: Text.PlainText
                        color: Theme.color.textMuted
                        font.family: Theme.font.mono
                        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                        renderType: Text.NativeRendering
                    }

                    DotGrid {
                        Layout.fillWidth: true
                        Layout.preferredWidth: 0
                        implicitWidth: 0
                        cols: Math.max(1, Math.floor(width / pitch))
                        rows: root.meterRows
                        pitch: Theme.dots.specs?.bar?.pitch ?? 4
                        dotSize: Theme.dots.specs?.bar?.size ?? 2
                        round: false
                        accentColor: row.modelData.color
                        revision: Math.max(0, Math.round((row.second?.leftPct ?? -1) * cols / 100))
                        lit: (x, y) => x < revision ? 1 : 0
                    }

                    Text {
                        Layout.preferredWidth: Math.max(root.valueWidth, implicitWidth)
                        horizontalAlignment: Text.AlignRight
                        text: root._valText(row.second)
                        textFormat: Text.PlainText
                        color: root._valColor(row.second)
                        font.family: Theme.font.mono
                        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                        font.features: ({ "tnum": 1 })
                        renderType: Text.NativeRendering
                    }
                }
            }
        }
    }
}
