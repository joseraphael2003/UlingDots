pragma Singleton
import QtQuick
import Quickshell

// Screen capture in progress (region snip: slurp). While true, popups drop their focus grab
// instead of closing, so slurp can take the pointer and the open popup ends up in the shot.
// Set over IPC by the snip bind: `qs ipc call capture begin` / `end`.
Singleton {
    property bool active: false
}
