pragma Singleton
import QtQuick
import Quickshell

Singleton {
    id: root

    function _pad2(value) {
        return String(value).padStart(2, "0");
    }

    // Seconds are opt-in for the island; UTC extraction is for shifted world-clock timestamps.
    function time(date, withSeconds, utc) {
        const hours = utc ? date.getUTCHours() : date.getHours();
        const minutes = utc ? date.getUTCMinutes() : date.getMinutes();
        const twelveHour = Settings.use12Hour;
        const hour = twelveHour ? (hours % 12 || 12) : _pad2(hours);
        let result = String(hour) + ":" + _pad2(minutes);
        if (withSeconds) {
            const seconds = utc ? date.getUTCSeconds() : date.getSeconds();
            result += ":" + _pad2(seconds);
        }
        if (twelveHour)
            result += (hours < 12 ? " AM" : " PM");
        return result;
    }
}
