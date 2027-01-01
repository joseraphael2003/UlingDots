import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules
import "../services/islandLayout.js" as IslandLayout

// Read-only proportional preview of the top bar for the selected screen.
// Runs the same IslandLayout.fit() engine as TopIslands.qml.
ColumnLayout {
    id: root

    required property var islands
    required property var itemMeta
    required property var inactiveReasons
    property string selectedZone: ""
    property int selectedAt: -1

    signal islandPicked(string zone, int at)

    readonly property var metrics: Theme.component.settings ?? ({})
    readonly property var screens: Quickshell.screens
    readonly property string effectiveScreenName: {
        if (chosenScreen && screens.some(s => s.name === chosenScreen))
            return chosenScreen;
        return Config.resolvedPrimaryScreen || (screens[0]?.name ?? "");
    }
    property string chosenScreen: ""
    readonly property var screenObj: screens.find(s => s.name === effectiveScreenName) ?? screens[0] ?? null
    readonly property real screenW: screenObj?.width ?? 1920

    // Islands that actually appear on the chosen preview screen.
    readonly property var screenEntries: {
        const primary = Config.resolvedPrimaryScreen;
        const counts = { left: 0, centre: 0, right: 0 };
        const out = [];
        for (let i = 0; i < islands.length; ++i) {
            const isl = islands[i];
            const at = counts[isl.zone] ?? 0;
            counts[isl.zone] = at + 1;
            const onThis = isl.screen === "both"
                || isl.screen === effectiveScreenName
                || (isl.screen === "primary" && effectiveScreenName === primary);
            if (onThis)
                out.push({ island: isl, zone: isl.zone, at: at });
        }
        return out;
    }
    readonly property var screenIslands: screenEntries.map(e => e.island)

    property var _widthCache: ({})
    property var _fitMemory: ({})

    readonly property var fitWidths: {
        const bar = ShellRegistry.islandsFor(effectiveScreenName);
        let source = bar?.widths ?? null;
        if (source && Object.keys(source).length > 0) {
            // Keep a copy so unplugged screens still fit from last known sizes.
            if (JSON.stringify(_widthCache[effectiveScreenName] ?? null) !== JSON.stringify(source)) {
                Qt.callLater(() => {
                    const next = Object.assign({}, root._widthCache);
                    next[root.effectiveScreenName] = Object.assign({}, source);
                    root._widthCache = next;
                });
            }
        } else {
            source = _widthCache[effectiveScreenName] ?? null;
            if (!source) {
                const other = ShellRegistry.islandInstances.find(b => b?.widths && Object.keys(b.widths).length > 0);
                source = other?.widths ?? ({});
            }
        }
        const out = {};
        for (let i = 0; i < IslandLayout.ITEMS.length; ++i) {
            const id = IslandLayout.ITEMS[i];
            if (inactiveReasons[id])
                out[id] = null;
            else if (Array.isArray(source[id]) && source[id].length > 0)
                out[id] = source[id];
            else
                out[id] = [40];
        }
        return out;
    }

    readonly property var fitResult: {
        const prev = _fitMemory[effectiveScreenName] ?? null;
        const result = IslandLayout.fit(screenIslands, fitWidths, screenW, ShellRegistry.islandMetrics, prev, 0);
        _fitMemory[effectiveScreenName] = result.state;
        return result;
    }

    readonly property string overflowText: {
        const over = fitResult.overflow ?? [];
        if (over.length === 0)
            return "";
        const names = over.map(id => itemMeta[id]?.label ?? id).join(", ");
        return over.length + " hidden at " + Math.round(screenW) + " px: " + names;
    }

    readonly property var screenChoices: screens.map(s => ({ label: s.name + " · " + Math.round(s.width) + " px", value: s.name }))

    spacing: metrics.navGap ?? 6

    RowLayout {
        Layout.fillWidth: true
        spacing: root.metrics.controlGap ?? 8

        Text {
            Layout.fillWidth: true
            text: "PREVIEW"
            textFormat: Text.PlainText
            color: Theme.color.textMuted
            font.family: Theme.font.mono
            font.pixelSize: Theme.fontSizes.mono.caption ?? 10
            font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
        }

        Text {
            visible: root.screens.length < 2
            text: Math.round(root.screenW) + " px"
            textFormat: Text.PlainText
            color: Theme.color.textSecondary
            font.family: Theme.font.mono
            font.pixelSize: Theme.fontSizes.mono.caption ?? 10
            font.features: ({ "tnum": 1 })
        }

        SettingsChoice {
            visible: root.screens.length >= 2
            label: "Preview screen"
            model: root.screenChoices
            selectedValue: root.effectiveScreenName
            onSelected: next => { root.chosenScreen = String(next); }
        }
    }

    Rectangle {
        id: strip
        Layout.fillWidth: true
        implicitHeight: 36
        radius: Theme.radius.control ?? 8
        color: Theme.color.well
        border.width: Theme.hairlineWidth
        border.color: Theme.color.hairline
        clip: true

        readonly property real padX: 6
        readonly property real innerW: Math.max(1, width - padX * 2)
        readonly property real barScale: innerW / Math.max(1, root.screenW)
        readonly property real barH: 24
        readonly property real barY: Math.round((height - barH) / 2)
        readonly property var m: ShellRegistry.islandMetrics

        function pillX(idx) {
            const entry = root.screenEntries[idx];
            if (!entry)
                return 0;
            const zone = entry.zone;
            const span = (from, to) => {
                let w = 0;
                for (let i = from; i < to; ++i) {
                    const shape = root.fitResult.islands[i];
                    if (root.screenEntries[i]?.zone === zone && shape && shape.width > 0)
                        w += shape.width + strip.m.islandGap;
                }
                return w;
            };
            if (zone === "left")
                return strip.m.side + span(0, idx);
            if (zone === "right")
                return root.screenW - strip.m.side - span(idx, root.screenEntries.length) + strip.m.islandGap;
            return (root.screenW - span(0, root.screenEntries.length) + strip.m.islandGap) / 2 + span(0, idx);
        }

        Repeater {
            model: root.screenEntries.length

            delegate: Rectangle {
                id: previewPill
                required property int index
                readonly property var entry: root.screenEntries[index]
                readonly property var shape: root.fitResult.islands[index]
                readonly property bool selected: !!(entry && entry.zone === root.selectedZone && entry.at === root.selectedAt)

                visible: !!(shape && shape.width > 0)
                x: Math.round(strip.padX + strip.pillX(index) * strip.barScale)
                y: strip.barY
                width: Math.max(8, Math.round((shape?.width ?? 0) * strip.barScale))
                height: strip.barH
                radius: Theme.radius.pill ?? 999
                color: selected ? Theme.accentAlpha(0.14) : Theme.color.tile
                border.width: Theme.hairlineWidth
                border.color: selected ? Theme.color.accent : Theme.color.hairlineFocus

                Accessible.role: Accessible.Button
                Accessible.name: entry ? ("Preview island " + (entry.at + 1) + ", " + entry.zone) : "Preview island"
                Accessible.onPressAction: if (entry) root.islandPicked(entry.zone, entry.at)

                Repeater {
                    model: previewPill.entry ? previewPill.entry.island.items : []

                    delegate: Item {
                        required property string modelData
                        readonly property var info: root.fitResult.items[modelData] ?? null
                        readonly property real itemW: info ? (root.fitWidths[modelData]?.[info.level] ?? 0) : 0

                        visible: info !== null
                        x: info ? Math.round(info.x * strip.barScale) : 0
                        y: 0
                        width: Math.max(3, Math.round(itemW * strip.barScale))
                        height: previewPill.height

                        Rectangle {
                            visible: info?.divider ?? false
                            x: -Math.max(1, Math.round((info?.gap ?? 0) * strip.barScale))
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.max(1, Theme.hairlineWidth)
                            height: Math.round(previewPill.height * 0.45)
                            color: Theme.color.divider
                        }

                        Rectangle {
                            visible: parent.width < 8
                            anchors.centerIn: parent
                            width: Math.max(2, Math.min(4, parent.width - 2))
                            height: Math.round(previewPill.height * 0.35)
                            radius: 1.5
                            color: previewPill.selected ? Theme.color.accent : Theme.color.textMuted
                        }

                        Icon {
                            visible: parent.width >= 8
                            anchors.centerIn: parent
                            name: root.itemMeta[modelData]?.icon ?? "widgets"
                            size: Math.min(12, Math.max(8, Math.round(parent.width)))
                            color: previewPill.selected ? Theme.color.accent : Theme.color.textSecondary
                        }
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: if (previewPill.entry) root.islandPicked(previewPill.entry.zone, previewPill.entry.at)
                }
            }
        }
    }

    RowLayout {
        Layout.fillWidth: true
        visible: root.overflowText.length > 0
        spacing: root.metrics.navGap ?? 4

        Icon {
            name: "warning"
            size: Theme.iconSizes.menu ?? 16
            color: Theme.color.warning
        }

        Text {
            Layout.fillWidth: true
            text: root.overflowText
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            color: Theme.color.warningText
            font.family: Theme.font.ui
            font.pixelSize: Theme.fontSizes.ui.caption ?? 11
            font.features: ({ "tnum": 1 })
        }
    }
}
