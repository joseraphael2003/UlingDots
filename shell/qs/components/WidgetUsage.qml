import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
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

    function _minMetric(a, b) {
        if (!a || a.leftPct < 0)
            return b;
        if (!b || b.leftPct < 0)
            return a;
        return a.leftPct <= b.leftPct ? a : b;
    }

    readonly property var serviceRows: {
        const m = AiUsage.metrics;
        const ag5h = _minMetric(m[4], m[6]);
        const ag7d = _minMetric(m[5], m[7]);
        return [
            {
                id: "claude",
                name: "Claude",
                icon: Qt.resolvedUrl("../assets/brand/claude.svg"),
                color: Theme.color?.aiUsage?.claude ?? "#D97757",
                m5: m[0],
                m7: m[1]
            },
            {
                id: "codex",
                name: "Codex",
                icon: Qt.resolvedUrl("../assets/brand/openai.svg"),
                color: Theme.color?.aiUsage?.codex ?? "#F5F5F7",
                m5: m[2],
                m7: m[3]
            },
            {
                id: "antigravity",
                name: "Antigravity",
                icon: Qt.resolvedUrl("../assets/brand/antigravity.svg"),
                color: Theme.color?.aiUsage?.antigravity ?? "#2EC4B6",
                m5: ag5h,
                m7: ag7d
            }
        ];
    }

    readonly property bool anyFresh: AiUsage.ompFresh || AiUsage.agyFresh
    readonly property bool anyFetched: AiUsage.ompFetchedAtMs > 0 || AiUsage.agyFetchedAtMs > 0
    readonly property bool isStale: anyFetched && !anyFresh
    readonly property string stateLabel: {
        if (isStale)
            return "STALE";
        if (!anyFresh && AiUsage.busy)
            return "LOADING";
        if (!anyFresh)
            return "UNAVAILABLE";
        return "5H · 7D LEFT";
    }

    function _valColor(metric) {
        if (!metric || metric.status === "unavailable")
            return Theme.color.textMuted;
        if (metric.status === "crit")
            return Theme.color.error;
        if (metric.status === "warn")
            return Theme.color.warning;
        return Theme.color.text;
    }

    function _valText(metric) {
        if (!metric || metric.status === "unavailable" || metric.leftPct < 0)
            return "–";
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
                    readonly property var m5: modelData.m5
                    readonly property var m7: modelData.m7

                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: root.tightGap

                    // Brand SVG icon
                    Item {
                        Layout.preferredWidth: root.iconSize
                        Layout.preferredHeight: root.iconSize
                        Layout.alignment: Qt.AlignVCenter

                        Image {
                            id: brandImg
                            readonly property real dpr: Screen.devicePixelRatio || 1
                            anchors.fill: parent
                            source: row.modelData.icon
                            sourceSize: Qt.size(Math.ceil(width * dpr), Math.ceil(height * dpr))
                            visible: false
                        }

                        MultiEffect {
                            anchors.fill: brandImg
                            source: brandImg
                            brightness: 1
                            colorization: 1
                            colorizationColor: row.modelData.color
                        }
                    }

                    // 5H
                    Text {
                        Layout.preferredWidth: root.tagWidth
                        text: "5H"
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
                        revision: (row.m5 && row.m5.leftPct >= 0) ? Math.round(row.m5.leftPct * cols / 100) : 0
                        lit: (x, y) => x < revision ? 1 : 0
                    }

                    Text {
                        Layout.preferredWidth: root.valueWidth
                        horizontalAlignment: Text.AlignRight
                        text: root._valText(row.m5)
                        textFormat: Text.PlainText
                        color: root._valColor(row.m5)
                        font.family: Theme.font.mono
                        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                        font.features: ({ "tnum": 1 })
                        renderType: Text.NativeRendering
                    }

                    // 7D
                    Text {
                        Layout.leftMargin: root.tightGap
                        Layout.preferredWidth: root.tagWidth
                        text: "7D"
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
                        revision: (row.m7 && row.m7.leftPct >= 0) ? Math.round(row.m7.leftPct * cols / 100) : 0
                        lit: (x, y) => x < revision ? 1 : 0
                    }

                    Text {
                        Layout.preferredWidth: root.valueWidth
                        horizontalAlignment: Text.AlignRight
                        text: root._valText(row.m7)
                        textFormat: Text.PlainText
                        color: root._valColor(row.m7)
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
