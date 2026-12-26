pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Notifications

// Notification daemon (owns org.freedesktop.Notifications while the shell runs).
//
// API for the UI:
//   list            notifications kept in the centre, newest first (Notification objects)
//   popups          notifications currently shown as toasts, newest first
//   count           number in the centre
//   dnd             Quiet mode: no toasts except critical, still collected
//   setDnd(bool)    only for Quiet; everything else goes through Quiet.setEnabled()
//   dismiss(n), clearAll(), invoke(n, actionIdentifier), reply(n, text)
//   appKey(n)       what groups an app's notifications and keys Settings.notificationApps
//   knownApps       [{ key, name, icon, desktopEntry, lastSeen }], most recent first
//   hidePopup(n)    stop showing n as a toast (toast-only ones close; others stay in the centre)
//   holdPopup(n, bool)  pause/resume a toast's timeout while hovered
//   centerOpen      set by the notification-centre UI; while open, no toasts at all are shown
//
// Lifecycle:
//   - New ids arrive via NotificationServer.notification. Replacements (same id) are updated in
//     place by Quickshell without that signal, so summary/body changes re-present the toast.
//   - Transient notifications are toast-only: they never stay in the centre and close when
//     their toast goes away (or immediately, if toasts are suppressed).
//   - Per-app settings decide in _policy() for new, replaced and restored notifications, and
//     again for those on screen or in the centre when a setting changes.
//   - expireTimeout: > 0 that many ms, 0 never, < 0 server default (defaultTimeout).
//     Critical toasts never time out.
//   - At most maxHistory are kept; the oldest non-resident ones expire beyond that.
//   - On shell reload (keepOnReload) existing notifications are restored silently.
//
// Notification fields (Quickshell): id, appName, appIcon, desktopEntry, summary, body,
//   image, urgency (NotificationUrgency.Low/Normal/Critical), actions [{identifier, text}],
//   hasInlineReply, inlineReplyPlaceholder, hints, transient, resident.
//   Extra per-notification JS data: time(n) -> Date it arrived.
// All text is untrusted: render with Text.PlainText (body markup is not advertised).
Singleton {
    id: root

    property var list: []
    property var popups: []
    readonly property int count: list.length
    property bool dnd: false
    property bool stateLoaded: false
    property bool centerOpen: false
    property string loadError: "" // a state file is unreadable; it is left untouched
    property var knownApps: []

    property int defaultTimeout: 5000
    readonly property int maxPopups: 3
    readonly property int maxHistory: 50

    property var _arrived: ({})   // id -> Date
    property var _timers: ({})    // id -> Timer
    property bool _stateWritable: false
    property bool _appsWritable: false

    onCenterOpenChanged: {
        if (centerOpen) {
            for (const n of popups.slice())
                hidePopup(n);
        }
    }

    function time(n) {
        return _arrived[n.id] ?? new Date();
    }

    // appName first: OnyxLink sends its own desktopEntry for every phone app.
    function appKey(n) {
        return ((n?.appName || n?.desktopEntry || "System").trim()).toLowerCase();
    }

    // { toast, history, sound } for n under the current settings.
    function _policy(n) {
        const app = Settings.notificationApps[appKey(n)] ?? {};
        const critical = n.urgency === NotificationUrgency.Critical && app.critical !== false;
        const enabled = critical || app.enabled !== false;
        return {
            toast: enabled && (critical || app.banners !== false)
                && (!dnd || (critical && Settings.quietAllowCritical)) && !centerOpen,
            history: enabled && app.history !== false && !n.transient,
            sound: app.sound === true && n.hints?.["suppress-sound"] !== true
        };
    }

    function imageIsAppIcon(n) {
        if (!n)
            return false;
        const entry = String(n.desktopEntry ?? "").trim().toLowerCase();
        if (entry !== "onyxlink")
            return false;
        return n.hints?.["x-onyx-avatar"] !== true;
    }

    function dismiss(n) {
        n.dismiss();
    }
    function clearAll() {
        for (const n of list.slice())
            n.dismiss();
    }
    // Quickshell closes non-resident notifications itself when an action is invoked.
    function invoke(n, identifier) {
        n.actions.find(a => a.identifier === identifier)?.invoke();
    }
    function reply(n, text) {
        if (n.hasInlineReply && text.length)
            n.sendInlineReply(text);
    }
    function setDnd(on) {
        if (on === dnd)
            return;
        dnd = on;
        if (_stateWritable)
            state.setText(JSON.stringify({ dnd }));
        _reapplyPolicy();
    }

    // Takes away what the settings now suppress; never brings anything back.
    function _reapplyPolicy() {
        for (const n of list.slice()) {
            if (_policy(n).history)
                continue;
            list = list.filter(x => x !== n);
            if (!popups.includes(n))
                n.expire();
        }
        for (const n of popups.slice()) {
            if (!_policy(n).toast)
                hidePopup(n);
        }
    }

    function hidePopup(n) {
        _stopTimer(n.id);
        popups = popups.filter(p => p !== n);
        if (!list.includes(n))
            n.expire();
    }
    function holdPopup(n, held) {
        const t = _timers[n.id];
        if (t)
            held ? t.stop() : t.restart();
    }

    function _stopTimer(id) {
        const t = _timers[id];
        if (t) {
            t.stop();
            t.destroy();
            delete _timers[id];
        }
    }

    // New notification id (or one restored after a shell reload).
    function _add(n) {
        n.tracked = true;
        n.closed.connect(() => _remove(n));
        n.summaryChanged.connect(() => _present(n));
        n.bodyChanged.connect(() => _present(n));
        if (n.lastGeneration) {
            // Restored on reload: keep in the centre, don't show again.
            if (_policy(n).history)
                list = list.concat([n]);
            else
                n.expire();
            return;
        }
        _present(n);
    }

    // Show (or re-show after a replacement) as a toast, and file it in the centre.
    function _present(n) {
        _arrived[n.id] = new Date();
        _rememberApp(n);
        const policy = _policy(n);
        const others = list.filter(x => x !== n && x.id !== n.id);
        list = policy.history ? [n].concat(others) : others;
        _trimHistory();

        if (!policy.toast) {
            hidePopup(n); // a replacement may still be on screen
            return;
        }
        if (policy.sound)
            Quickshell.execDetached(["sh", "-c", 'cd /usr/share/sounds/freedesktop/stereo && for f in message-new-instant.oga message.oga; do [ -r "$f" ] && exec paplay "$f"; done']);
        popups = [n].concat(popups.filter(x => x !== n && x.id !== n.id));
        for (const extra of popups.slice(maxPopups))
            hidePopup(extra);

        _stopTimer(n.id);
        const ms = n.expireTimeout > 0 ? n.expireTimeout : n.expireTimeout === 0 ? 0 : defaultTimeout;
        if (n.urgency !== NotificationUrgency.Critical && ms > 0) {
            const t = timer.createObject(root, { interval: ms });
            t.triggered.connect(() => hidePopup(n));
            _timers[n.id] = t;
            t.start();
        }
    }

    function _rememberApp(n) {
        const key = appKey(n);
        const icon = (imageIsAppIcon(n) && n.image) || n.appIcon || "";
        const row = { key, name: (n.appName || n.desktopEntry || "System").trim(), icon,
            desktopEntry: n.desktopEntry ?? "", lastSeen: Date.now() };
        knownApps = [row].concat(knownApps.filter(app => app.key !== key)).slice(0, 100);
        if (_appsWritable)
            appsState.setText(JSON.stringify(knownApps));
    }

    function _trimHistory() {
        const snapshot = list.slice();   // expire() -> closed -> _remove() reassigns list
        let over = snapshot.length - maxHistory;
        for (let i = snapshot.length - 1; i >= 0 && over > 0; i--) {
            if (!snapshot[i].resident) {
                snapshot[i].expire();
                over--;
            }
        }
    }

    function _remove(n) {
        _stopTimer(n.id);
        delete _arrived[n.id];
        list = list.filter(x => x !== n);
        popups = popups.filter(x => x !== n);
    }

    Component {
        id: timer
        Timer {}
    }

    Connections {
        target: Settings
        function onNotificationAppsChanged() { root._reapplyPolicy(); }
        function onQuietAllowCriticalChanged() { root._reapplyPolicy(); }
    }

    // A missing file is a first run. Anything else that does not load is kept as it is.
    function _unreadable(file, reason) {
        loadError = "Notification settings could not be loaded. The file was left untouched.";
        console.warn(`Notifications: ${file} left untouched:`, reason);
    }

    NotificationServer {
        keepOnReload: true
        actionsSupported: true
        actionIconsSupported: false
        imageSupported: true
        inlineReplySupported: true
        persistenceSupported: true
        bodySupported: true
        bodyMarkupSupported: false
        bodyHyperlinksSupported: false
        bodyImagesSupported: false
        onNotification: n => root._add(n)
    }

    // Quiet mode survives restarts.
    FileView {
        id: state
        path: Quickshell.env("HOME") + "/.local/state/uling-dots/notifications.json"
        printErrors: false
        onLoaded: {
            try {
                const saved = JSON.parse(text());
                if (typeof saved?.dnd !== "boolean")
                    throw new Error("unexpected content");
                root.dnd = saved.dnd;
                root._stateWritable = true;
            } catch (e) {
                root._unreadable("notifications.json", e);
            }
            root.stateLoaded = true;
        }
        onLoadFailed: error => {
            root._stateWritable = error === FileViewError.FileNotFound;
            if (!root._stateWritable)
                root._unreadable("notifications.json", FileViewError.toString(error));
            root.stateLoaded = true;
        }
    }

    FileView {
        id: appsState
        path: Quickshell.env("HOME") + "/.local/state/uling-dots/notification-apps.json"
        printErrors: false
        onLoaded: {
            if (root._appsWritable)
                return;
            try {
                const saved = JSON.parse(text());
                if (!Array.isArray(saved) || saved.some(app => typeof app?.key !== "string" || typeof app.name !== "string"))
                    throw new Error("unexpected content");
                // Apps that sent something before this file loaded stay in front.
                root.knownApps = root.knownApps.concat(saved.filter(app => !root.knownApps.some(k => k.key === app.key))).slice(0, 100);
                root._appsWritable = true;
            } catch (e) {
                root._unreadable("notification-apps.json", e);
            }
        }
        onLoadFailed: error => {
            root._appsWritable = error === FileViewError.FileNotFound;
            if (!root._appsWritable)
                root._unreadable("notification-apps.json", FileViewError.toString(error));
        }
    }
}
