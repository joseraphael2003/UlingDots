pragma Singleton
import QtQuick
import Quickshell

// User choices that are not design tokens.
Singleton {
    // Preferred screen for the islands and dock when connected; empty = first physical screen.
    readonly property string primaryScreen: SettingsSystem.previewPrimaryScreen || Settings.preferredPrimaryScreen

    function widgetOnScreen(widget, screenName) {
        return Settings.widgetOnScreen(widget, screenName, resolvedPrimaryScreen);
    }

    function widgetScreenObject(widget) {
        const placement = Settings.widgetScreen(widget);
        const name = placement === "primary" || placement === "both" ? resolvedPrimaryScreen : placement;
        return widgetOnScreen(widget, name) ? Quickshell.screens.find(screen => screen.name === name) : undefined;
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
