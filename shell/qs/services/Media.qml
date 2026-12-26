pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Services.Mpris

// Tracks active MPRIS players, exposes playback metadata/controls, and updates track
// position strictly while playing and visible (`trackPosition` or `widgetVisible`).
Singleton {
    id: root

    readonly property var players: Mpris.players.values ?? []
    readonly property bool hasPlayer: players.length > 0

    property string preferredDbusName: ""
    property bool trackPosition: false // set by MediaPill
    property bool widgetVisible: false // set by DesktopWidgets
    readonly property bool _tracking: trackPosition || widgetVisible
    property real positionSec: 0
    property var _lastActiveSeq: Object.create(null)
    property int _seq: 0
    property int eqPhase: 0

    Instantiator {
        model: root.players
        delegate: Connections {
            id: playerConn
            required property var modelData
            target: modelData
            function onIsPlayingChanged() {
                if (playerConn.modelData && playerConn.modelData.isPlaying && playerConn.modelData.dbusName)
                    root._lastActiveSeq[playerConn.modelData.dbusName] = ++root._seq;
            }
            Component.onCompleted: {
                if (playerConn.modelData && playerConn.modelData.isPlaying && playerConn.modelData.dbusName)
                    root._lastActiveSeq[playerConn.modelData.dbusName] = ++root._seq;
            }
        }
    }

    readonly property var activePlayer: {
        if (!players.length)
            return null;
        if (preferredDbusName) {
            const pref = players.find(p => p && p.dbusName === preferredDbusName);
            if (pref)
                return pref;
        }
        const playing = players.find(p => p && p.isPlaying);
        if (playing)
            return playing;
        let best = players[0];
        let bestSeq = _lastActiveSeq[best?.dbusName ?? ""] ?? 0;
        for (let i = 1; i < players.length; i++) {
            const p = players[i];
            const s = _lastActiveSeq[p?.dbusName ?? ""] ?? 0;
            if (s > bestSeq) {
                best = p;
                bestSeq = s;
            }
        }
        return best ?? null;
    }

    readonly property bool isPlaying: !!(activePlayer && activePlayer.isPlaying)
    readonly property string title: (activePlayer?.trackTitle || "").trim() || (activePlayer?.identity || "Playing")
    readonly property string artist: (activePlayer?.trackArtist || "").trim()
    readonly property string album: (activePlayer?.trackAlbum || "").trim()
    readonly property string artUrl: activePlayer?.trackArtUrl ?? ""
    readonly property string identity: (activePlayer?.identity || "Media").trim()
    readonly property string desktopEntry: activePlayer?.desktopEntry ?? ""
    readonly property bool canTogglePlaying: !!(activePlayer && activePlayer.canTogglePlaying)
    readonly property bool canGoNext: !!(activePlayer && activePlayer.canGoNext)
    readonly property bool canGoPrevious: !!(activePlayer && activePlayer.canGoPrevious)
    readonly property bool canSeek: !!(activePlayer && activePlayer.canSeek)
    readonly property bool shuffleSupported: !!(activePlayer && activePlayer.shuffleSupported)
    readonly property bool shuffle: !!(activePlayer && activePlayer.shuffle)
    readonly property bool loopSupported: !!(activePlayer && activePlayer.loopSupported)
    readonly property int loopState: activePlayer?.loopState ?? MprisLoopState.None
    readonly property real lengthSec: (activePlayer && activePlayer.lengthSupported && activePlayer.length > 0)
        ? activePlayer.length
        : 0
    readonly property real progress: lengthSec > 0 ? Math.max(0, Math.min(1, positionSec / lengthSec)) : 0

    readonly property string playerIconSource: {
        const de = desktopEntry || identity.toLowerCase();
        if (!de)
            return "";
        return Quickshell.iconPath(de, "");
    }

    function playerLabel(p) {
        if (!p)
            return "Media";
        return (p.identity || p.desktopEntry || "Media").trim();
    }

    function formatTime(sec) {
        if (!sec || sec < 0 || isNaN(sec))
            return "0:00";
        const total = Math.floor(sec);
        const h = Math.floor(total / 3600);
        const m = Math.floor((total % 3600) / 60);
        const s = total % 60;
        const ss = s < 10 ? ("0" + s) : String(s);
        if (h > 0) {
            const mm = m < 10 ? ("0" + m) : String(m);
            return `${h}:${mm}:${ss}`;
        }
        return `${m}:${ss}`;
    }

    function syncPosition() {
        if (!activePlayer || !activePlayer.positionSupported) {
            positionSec = 0;
            return;
        }
        const p = activePlayer.position;
        positionSec = (typeof p === "number" && !isNaN(p) && p >= 0) ? p : 0;
    }

    function togglePlaying() {
        if (activePlayer && activePlayer.canTogglePlaying)
            activePlayer.togglePlaying();
    }

    function next() {
        if (activePlayer && activePlayer.canGoNext)
            activePlayer.next();
    }

    function previous() {
        if (activePlayer && activePlayer.canGoPrevious)
            activePlayer.previous();
    }

    function seekTo(sec) {
        if (!activePlayer || !activePlayer.canSeek || lengthSec <= 0)
            return;
        const clamped = Math.max(0, Math.min(lengthSec, sec));
        positionSec = clamped;
        activePlayer.position = clamped;
    }

    function toggleShuffle() {
        if (activePlayer && activePlayer.shuffleSupported)
            activePlayer.shuffle = !activePlayer.shuffle;
    }

    function cycleLoop() {
        if (!activePlayer || !activePlayer.loopSupported)
            return;
        if (activePlayer.loopState === MprisLoopState.None)
            activePlayer.loopState = MprisLoopState.Playlist;
        else if (activePlayer.loopState === MprisLoopState.Playlist)
            activePlayer.loopState = MprisLoopState.Track;
        else
            activePlayer.loopState = MprisLoopState.None;
    }

    function selectPlayer(p) {
        if (p)
            preferredDbusName = p.dbusName ?? "";
    }

    onPlayersChanged: {
        const alive = Object.create(null);
        for (const p of players) {
            if (p && p.dbusName)
                alive[p.dbusName] = true;
        }
        for (const key of Object.keys(_lastActiveSeq)) {
            if (!alive[key])
                delete _lastActiveSeq[key];
        }
        if (preferredDbusName && !alive[preferredDbusName])
            preferredDbusName = "";
        syncPosition();
    }

    onActivePlayerChanged: syncPosition()
    on_TrackingChanged: {
        if (_tracking)
            syncPosition();
    }

    Connections {
        target: root.activePlayer
        function onPositionChanged() {
            if (root._tracking)
                root.syncPosition();
        }
        function onTrackTitleChanged() {
            root.syncPosition();
        }
        function onIsPlayingChanged() {
            if (root._tracking)
                root.syncPosition();
        }
    }

    Timer {
        interval: 1000
        repeat: true
        running: root._tracking && root.isPlaying && root.hasPlayer
        onTriggered: {
            if (!root.activePlayer)
                return;
            const cur = root.activePlayer.position;
            if (typeof cur === "number" && !isNaN(cur) && cur >= 0) {
                if (Math.abs(cur - root.positionSec) > 1.5 || cur > root.positionSec)
                    root.positionSec = cur;
                else
                    root.positionSec = Math.min(root.lengthSec > 0 ? root.lengthSec : cur + 1, root.positionSec + 1);
            }
        }
    }

    Timer {
        interval: 220
        repeat: true
        running: root.trackPosition && root.isPlaying && root.hasPlayer
        onTriggered: root.eqPhase = (root.eqPhase + 1) % 12
    }
}
