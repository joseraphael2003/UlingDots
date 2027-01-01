import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.services
import "../services/islandLayout.js" as IslandLayout

// Flat inspector for the currently selected island or item in the Top islands editor.
// Intentionally holds no per-item options beyond visibility, Move to, and parent island's Show on.
ColumnLayout {
    id: root

    required property var islands
    required property var selection // { kind: "island", zone, at } | { kind: "item", item } | null
    required property var itemMeta
    required property var inactiveReasons

    signal changeRequested(var change)
    signal showItemRequested(string item)

    property string zoneError: ""
    property string moveError: ""
    property string visibleError: ""

    readonly property var metrics: Theme.component.settings ?? ({})

    function _clearErrors() {
        zoneError = "";
        moveError = "";
        visibleError = "";
    }

    function _limitText(code, targetZone) {
        if (code === "zone")
            return "Max " + IslandLayout.LIMITS[targetZone] + " islands";
        if (code === "total")
            return "Max " + IslandLayout.LIMITS.total + " islands";
        return code ? "Could not apply change" : "";
    }

    onSelectionChanged: _clearErrors()
    onIslandsChanged: _clearErrors()
    readonly property var zoneLabels: ({ left: "Left", centre: "Centre", right: "Right" })
    readonly property var zoneChoices: [
        { label: "Left", value: "left" },
        { label: "Centre", value: "centre" },
        { label: "Right", value: "right" }
    ]
    readonly property var screenChoices: {
        const list = [
            { label: "Primary", value: "primary" },
            { label: "Both", value: "both" }
        ];
        const screens = Quickshell.screens;
        for (let i = 0; i < screens.length; ++i)
            list.push({ label: screens[i].name, value: screens[i].name });
        return list;
    }

    readonly property bool isIsland: selection?.kind === "island"
    readonly property bool isItem: selection?.kind === "item"
    readonly property var selectedIsland: {
        if (!isIsland)
            return null;
        return islands.filter(i => i.zone === selection.zone)[selection.at] ?? null;
    }
    readonly property var itemIslandInfo: {
        if (!isItem)
            return null;
        const counts = { left: 0, centre: 0, right: 0 };
        for (let i = 0; i < islands.length; ++i) {
            const isl = islands[i];
            const at = counts[isl.zone] ?? 0;
            counts[isl.zone] = at + 1;
            const idx = isl.items.indexOf(selection.item);
            if (idx >= 0)
                return { island: isl, zone: isl.zone, at: at, index: idx };
        }
        return null;
    }
    readonly property string selectedItemId: isItem ? String(selection.item ?? "") : ""
    readonly property string selectedItemReason: isItem ? (inactiveReasons[selectedItemId] ?? "") : ""

    readonly property var moveToChoices: {
        if (!isItem)
            return [];
        const choices = [];
        for (let z = 0; z < IslandLayout.ZONES.length; ++z) {
            const zone = IslandLayout.ZONES[z];
            const zLabel = zoneLabels[zone] ?? zone;
            choices.push({ label: "New island · " + zLabel, value: "new:" + zone });
        }
        const counts = { left: 0, centre: 0, right: 0 };
        for (let i = 0; i < islands.length; ++i) {
            const isl = islands[i];
            const at = counts[isl.zone] ?? 0;
            counts[isl.zone] = at + 1;
            const first = itemMeta[isl.items[0]]?.label ?? isl.items[0];
            choices.push({
                label: (zoneLabels[isl.zone] ?? isl.zone) + " " + (at + 1) + " (" + first + ")",
                value: isl.zone + ":" + at
            });
        }
        return choices;
    }
    readonly property string currentMoveValue: itemIslandInfo
        ? (itemIslandInfo.zone + ":" + itemIslandInfo.at)
        : ""

    visible: (isIsland && selectedIsland !== null) || isItem
    Layout.fillWidth: true
    spacing: metrics.navGap ?? 6

    Text {
        Layout.fillWidth: true
        text: root.isIsland ? "SELECTED ISLAND" : "SELECTED ITEM"
        textFormat: Text.PlainText
        color: Theme.color.textMuted
        font.family: Theme.font.mono
        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
        font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
    }

    Rectangle {
        Layout.fillWidth: true
        implicitHeight: body.implicitHeight
        radius: Theme.radius.tile ?? 12
        color: Theme.c(root.metrics.sectionPanelFill)

        ColumnLayout {
            id: body
        anchors.fill: parent
        anchors.leftMargin: root.metrics.rowPadX ?? 12
        anchors.rightMargin: anchors.leftMargin
        spacing: 0

        // ---- Selected island ----
        ColumnLayout {
            Layout.fillWidth: true
            visible: root.isIsland && root.selectedIsland !== null
            spacing: 0

            SettingsRow {
                label: "Show on"
                note: root.selectedIsland
                    ? ("Island " + (root.selection.at + 1) + " in " + (root.zoneLabels[root.selection.zone] ?? root.selection.zone))
                    : ""
                divider: false

                SettingsChoice {
                    label: "Show island on"
                    model: root.screenChoices
                    selectedValue: root.selectedIsland?.screen ?? "primary"
                    onSelected: next => root.changeRequested({
                        island: { zone: root.selection.zone, at: root.selection.at },
                        screen: String(next)
                    })
                }
            }

            SettingsRow {
                label: "Zone"
                note: root.zoneError

                SettingsChoice {
                    label: "Island zone"
                    model: root.zoneChoices
                    selectedValue: root.selection?.zone ?? "left"
                    onSelected: next => {
                        const target = String(next);
                        if (target === root.selection.zone)
                            return;
                        root._clearErrors();
                        const count = root.islands.filter(i => i.zone === target).length;
                        const change = {
                            island: { zone: root.selection.zone, at: root.selection.at },
                            to: target,
                            index: count
                        };
                        const res = IslandLayout.move(root.islands, change);
                        if (res.error)
                            root.zoneError = root._limitText(res.error, target);
                        else
                            root.changeRequested(change);
                    }
                }
            }

            SettingsRow {
                label: "Hide all"
                note: "Move every item in this island to Hidden"

                SettingsAction {
                    text: "Hide all"
                    onClicked: root.changeRequested({
                        island: { zone: root.selection.zone, at: root.selection.at },
                        hide: true
                    })
                }
            }
        }

        // ---- Selected item ----
        ColumnLayout {
            Layout.fillWidth: true
            visible: root.isItem
            spacing: 0

            SettingsRow {
                label: root.itemMeta[root.selectedItemId]?.label ?? root.selectedItemId
                note: root.visibleError || root.selectedItemReason
                divider: false

                SettingsSwitch {
                    label: "Show " + (root.itemMeta[root.selectedItemId]?.label ?? root.selectedItemId)
                    checked: root.itemIslandInfo !== null
                    onToggled: next => {
                        root._clearErrors();
                        if (next) {
                            const res = IslandLayout.show(root.islands, root.selectedItemId);
                            if (res.error)
                                root.visibleError = root._limitText(res.error, "");
                            else
                                root.showItemRequested(root.selectedItemId);
                        } else {
                            const res = IslandLayout.move(root.islands, { item: root.selectedItemId });
                            if (res.error)
                                root.visibleError = root._limitText(res.error, "");
                            else
                                root.changeRequested({ item: root.selectedItemId });
                        }
                    }
                }
            }

            SettingsRow {
                label: "Move to"
                note: root.moveError

                SettingsChoice {
                    label: "Move item to"
                    model: root.moveToChoices
                    selectedValue: root.currentMoveValue
                    onSelected: next => {
                        root._clearErrors();
                        const token = String(next);
                        let change = null;
                        let targetZone = "";
                        if (token.startsWith("new:")) {
                            targetZone = token.slice(4);
                            const count = root.islands.filter(i => i.zone === targetZone).length;
                            change = { item: root.selectedItemId, zone: targetZone, at: count, fresh: true };
                        } else {
                            const parts = token.split(":");
                            targetZone = parts[0];
                            const at = Number(parts[1]);
                            const target = root.islands.filter(i => i.zone === targetZone)[at];
                            if (!target)
                                return;
                            change = { item: root.selectedItemId, zone: targetZone, at: at, index: target.items.length };
                        }
                        const res = IslandLayout.move(root.islands, change);
                        if (res.error)
                            root.moveError = root._limitText(res.error, targetZone);
                        else
                            root.changeRequested(change);
                    }
                }
            }

            SettingsRow {
                visible: root.itemIslandInfo !== null
                label: "Show on"
                note: "Applies to this item's island"

                SettingsChoice {
                    label: "Show item's island on"
                    model: root.screenChoices
                    selectedValue: root.itemIslandInfo?.island.screen ?? "primary"
                    onSelected: next => {
                        if (!root.itemIslandInfo)
                            return;
                        root.changeRequested({
                            island: { zone: root.itemIslandInfo.zone, at: root.itemIslandInfo.at },
                            screen: String(next)
                        });
                    }
                }
            }
        }
    }
    }
}
