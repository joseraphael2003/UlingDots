pragma Singleton
import QtQuick
import Quickshell

// User choices that are not design tokens.
Singleton {
    // Preferred screen for the islands and dock when connected; empty = first physical screen.
    readonly property string primaryScreen: SettingsSystem.previewPrimaryScreen || Settings.preferredPrimaryScreen

    function widgetScreenObject(widget) {
        const placement = Settings.widgetScreen(widget);
        const name = placement === "primary" ? resolvedPrimaryScreen : placement;
        return Quickshell.screens.find(screen => screen.name === name);
    }

    // The top islands of one screen, in order.
    function islandsOn(screenName) {
        return Settings.islands.filter(island => screenName && (island.screen === "both"
            || screenName === (island.screen === "primary" ? resolvedPrimaryScreen : island.screen)));
    }
    // At most one primary screen, reactive to monitor hotplug. Empty while only Hyprland's
    // invisible stand-in outputs exist, so nothing that follows it lands on them.
    readonly property string resolvedPrimaryScreen: {
        const names = Quickshell.screens.map(screen => screen.name)
            .filter(name => name !== "FALLBACK" && !name.startsWith("HEADLESS-"));
        return names.includes(primaryScreen) ? primaryScreen : (names[0] ?? "");
    }
    readonly property bool hasLocation: Settings.hasLocation
    readonly property string weatherCity: Settings.weatherCity
    readonly property real weatherLat: Settings.weatherLat
    readonly property real weatherLon: Settings.weatherLon
    readonly property string weatherRegionLabel: Settings.weatherRegionLabel
}
