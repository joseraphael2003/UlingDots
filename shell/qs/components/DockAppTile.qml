import QtQuick
import qs.services

DockTile {
    id: tile

    required property var dock
    required property string modelData
    required property int index
    required property real slotPitch
    property real groupStart: 0

    appKey: modelData
    x: groupStart + index * slotPitch
    width: implicitWidth
    height: implicitHeight
    menuOpen: dock.menuOpen && dock.menuAppKey === appKey
    launching: !!dock.launchingKeys[appKey]
    forceHover: dock.hoverOverrideKey === appKey
    reordering: dock.dragTile === tile
    animateReorder: dock.dragging
    reorderOffset: dock.tileOffset(tile)

    onReorderStarted: (sceneX, grabX) => dock.beginReorder(tile, sceneX, grabX)
    onReorderMoved: sceneX => dock.updateReorder(tile, sceneX)
    onReorderFinished: dropped => dock.endReorder(tile, dropped)

    onHoveredChanged: {
        if (hovered) {
            dock.hoveredTile = tile;
            dock.hoveredAppKey = appKey;
        } else if (dock.hoveredTile === tile) {
            dock.hoveredTile = null;
            dock.hoveredAppKey = "";
        }
    }

    onLeftClicked: {
        dock.closeMenu();
        dock.closePreview();
        if (!Windows.toggleApp(appKey))
            dock.launchTile(tile);
    }

    onMiddleClicked: {
        dock.closeMenu();
        dock.closePreview();
        dock.launchTile(tile);
    }

    onRightClicked: dock.toggleMenuForTile(tile, appKey)
}
