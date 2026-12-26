pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Persistent Dock pinned application list, stored in ~/.local/state/uling-dots/pinned.json.
// On first run the pins default to the installed default browser, file manager and terminal.
// Pins whose app is not installed stay saved but are left out of `shown`.
Singleton {
    id: root

    readonly property string stateDir: Quickshell.env("HOME") + "/.local/state/uling-dots"
    readonly property string statePath: stateDir + "/pinned.json"
    property var list: []
    property bool loaded: false
    // Pins the dock draws and reorders, in order: installed and deduplicated by canonical key.
    readonly property var shown: {
        const out = [];
        const seen = Object.create(null);
        for (const raw of list) {
            const entry = _resolvePinEntry(raw);
            if (!entry || !entry.id)
                continue;
            const key = entry.id.toLowerCase();
            if (seen[key])
                continue;
            seen[key] = true;
            out.push(key);
        }
        return out;
    }
    readonly property var _defaultIds: _computeDefaultPins()
    property bool _usingDefault: false
    property var _probeText: null
    property var _probeExit: null
    property string _xdgBrowser: ""
    property string _xdgFiles: ""

    property bool _busy: false
    property bool _reloading: false
    property bool _saving: false
    property bool _drainScheduled: false
    property var _queue: []
    property var _op: null
    property var _rollback: null
    property bool _rollbackUsingDefault: false
    property string _pendingText: ""

    function _norm(appKey) {
        return Windows.canonicalAppKey(appKey) || String(appKey ?? "").trim().toLowerCase();
    }

    function _resolveDefault(candidates) {
        for (const id of candidates) {
            if (!id)
                continue;
            const entry = Windows.desktopEntryFor(String(id).replace(/\.desktop$/i, ""));
            if (entry && entry.id)
                return entry.id;
        }
        return "";
    }

    function _computeDefaultPins() {
        const browser = _resolveDefault([_xdgBrowser, "zen", "firefox", "chromium", "brave-browser"]);
        const files = _resolveDefault([_xdgFiles, "org.kde.dolphin", "org.gnome.Nautilus", "thunar"]);
        const terminal = _resolveDefault([Settings.terminalApp, "com.mitchellh.ghostty", "kitty", "foot", "Alacritty", "org.kde.konsole"]);
        return [browser, files, terminal].filter((id, index, all) => id.length > 0 && all.indexOf(id) === index);
    }

    function _seedList() {
        return _defaultIds.slice();
    }

    // Until pinned.json exists, the default pins follow what is installed.
    on_DefaultIdsChanged: if (_usingDefault) list = _defaultIds.slice();

    function _finishProbe() {
        if (_probeExit === null || _probeText === null)
            return;
        const lines = String(_probeText).split("\n");
        _xdgBrowser = (lines[0] ?? "").trim();
        _xdgFiles = (lines[1] ?? "").trim();
        _probeText = null;
        _probeExit = null;
    }

    function _parseList(raw) {
        try {
            const parsed = JSON.parse(raw);
            if (!Array.isArray(parsed))
                return null;
            return parsed.map(x => String(x)).filter(x => x.length > 0);
        } catch (e) {
            return null;
        }
    }

    // Resolve to the same desktop entry Dock.launchTile() needs. Null when the
    // dock would have no executable entry for the key.
    function _resolvePinEntry(appKey) {
        const raw = String(appKey ?? "").trim();
        if (!raw)
            return null;
        const k = _norm(raw);
        return Windows.desktopEntryFor(raw) || (k ? Windows.desktopEntryFor(k) : null);
    }

    function canPin(appKey: string): bool {
        return _resolvePinEntry(appKey) !== null;
    }

    function _isPinnedIn(items, k) {
        if (!k)
            return false;
        for (let i = 0; i < items.length; i++) {
            if (_norm(items[i]) === k)
                return true;
        }
        return false;
    }

    function isPinned(appKey) {
        return _isPinnedIn(list, _norm(appKey));
    }

    function pin(appKey) {
        _enqueue({ type: "pin", appKey: appKey });
    }

    function unpin(appKey) {
        _enqueue({ type: "unpin", appKey: appKey });
    }

    function togglePin(appKey) {
        _enqueue({ type: "toggle", appKey: appKey });
    }

    // toIndex is the final zero-based slot among distinct canonical dock keys.
    function move(appKey, toIndex) {
        _enqueue({ type: "move", appKey: appKey, toIndex: toIndex });
    }

    // Installed pins in saved order, with every raw entry that resolves to the same key grouped.
    function _shownGroups(base) {
        const groups = [];
        const byKey = Object.create(null);
        for (let i = 0; i < base.length; i++) {
            const entry = _resolvePinEntry(base[i]);
            if (!entry || !entry.id)
                continue;
            const key = entry.id.toLowerCase();
            if (!byKey[key]) {
                byKey[key] = { key: key, indices: [] };
                groups.push(byKey[key]);
            }
            byKey[key].indices.push(i);
        }
        return groups;
    }

    // toIndex is a slot in `shown`. Hidden pins keep their saved position.
    function _movedList(base, key, toIndex) {
        if (!key || !Number.isInteger(toIndex))
            return null;
        const groups = _shownGroups(base);
        const fromIndex = groups.findIndex(group => group.key === key);
        if (fromIndex < 0)
            return null;
        const target = Math.max(0, Math.min(groups.length - 1, toIndex));
        if (target === fromIndex)
            return null;

        const positions = [];
        for (const group of groups) {
            for (const index of group.indices)
                positions.push(index);
        }
        positions.sort((a, b) => a - b);
        const ordered = groups.slice();
        ordered.splice(target, 0, ordered.splice(fromIndex, 1)[0]);
        const raw = [];
        for (const group of ordered) {
            for (const index of group.indices)
                raw.push(base[index]);
        }
        const next = base.slice();
        for (let i = 0; i < positions.length; i++)
            next[positions[i]] = raw[i];
        return next;
    }

    function _enqueue(op) {
        if (op.appKey === undefined || op.appKey === null)
            return;
        const next = _queue.slice();
        next.push(op);
        _queue = next;
        _drain();
    }

    function _drain() {
        if (_drainScheduled)
            return;
        _drainScheduled = true;
        Qt.callLater(root._dequeue);
    }

    function _dequeue() {
        _drainScheduled = false;
        if (!loaded || _busy || _queue.length === 0)
            return;
        const op = _queue[0];
        _queue = _queue.slice(1);
        _busy = true;
        _op = op;
        _reloading = true;
        store.reload();
    }

    function _applyFresh(raw) {
        _usingDefault = raw === null;
        let base = raw === null ? _seedList() : _parseList(raw);
        if (base === null) {
            _usingDefault = false;
            console.warn("[PinnedApps] invalid state in " + statePath + "; keeping current list");
            base = list.slice();
        }

        const op = _op;
        if (!op) {
            _finishOp();
            return;
        }

        const k = _norm(op.appKey);
        let next = null;

        if (op.type === "move") {
            next = _movedList(base, k, op.toIndex);
        } else if (k) {
            const pinned = _isPinnedIn(base, k);
            if (pinned && (op.type === "unpin" || op.type === "toggle")) {
                next = base.filter(x => _norm(x) !== k);
            } else if (!pinned && (op.type === "pin" || op.type === "toggle")) {
                const entry = _resolvePinEntry(op.appKey);
                if (entry) {
                    const rawKey = entry.id || String(op.appKey ?? "").trim() || k;
                    next = base.concat(rawKey);
                } else {
                    console.warn("[PinnedApps] refusing to pin unresolved app: " + String(op.appKey ?? ""));
                }
            }
        }

        if (next === null) {
            if (base.length !== list.length || base.some((item, i) => item !== list[i]))
                list = base;
            _finishOp();
            return;
        }

        _rollbackUsingDefault = _usingDefault;
        _usingDefault = false;
        _rollback = base;
        list = next;
        _pendingText = JSON.stringify(next, null, 2);
        _saving = true;
        mkdirProc.command = ["mkdir", "-p", stateDir];
        mkdirProc.running = true;
    }

    function _finishOp() {
        _busy = false;
        _op = null;
        _drain();
    }

    function _failSave(message) {
        _saving = false;
        if (_rollback !== null)
            list = _rollback.slice();
        _rollback = null;
        _usingDefault = _rollbackUsingDefault;
        _rollbackUsingDefault = false;
        console.warn("[PinnedApps] failed to save " + statePath + ": " + message);
        _finishOp();
    }

    function _onLoaded() {
        const raw = store.text();
        if (_reloading) {
            _reloading = false;
            _applyFresh(raw);
            return;
        }
        if (loaded)
            return;
        const parsed = _parseList(raw);
        if (parsed !== null) {
            _usingDefault = false;
            list = parsed;
        } else {
            console.warn("[PinnedApps] invalid state in " + statePath + "; using default pins");
            _usingDefault = true;
            list = _seedList();
        }
        loaded = true;
        _drain();
    }

    function _onLoadFailed(error) {
        if (_reloading) {
            _reloading = false;
            if (error === FileViewError.FileNotFound) {
                _applyFresh(null);
            } else {
                console.warn("[PinnedApps] failed to read " + statePath + ": " + FileViewError.toString(error));
                _finishOp();
            }
            return;
        }
        if (loaded)
            return;
        if (error !== FileViewError.FileNotFound)
            console.warn("[PinnedApps] failed to read " + statePath + ": " + FileViewError.toString(error));
        _usingDefault = true;
        list = _seedList();
        loaded = true;
        _drain();
    }

    function _onSaved() {
        if (!_saving)
            return;
        _saving = false;
        _rollback = null;
        _rollbackUsingDefault = false;
        _finishOp();
    }

    function _onSaveFailed(error) {
        if (!_saving)
            return;
        _failSave(FileViewError.toString(error));
    }

    Process {
        id: defaultProbe
        running: true
        command: ["sh", "-c",
            'printf "%s\\n" "$(xdg-mime query default x-scheme-handler/https 2>/dev/null)" '
            + '"$(xdg-mime query default inode/directory 2>/dev/null)"']
        stdout: StdioCollector {
            onStreamFinished: {
                root._probeText = text;
                root._finishProbe();
            }
        }
        onExited: code => {
            root._probeExit = code;
            root._finishProbe();
        }
    }

    FileView {
        id: store
        path: root.statePath
        printErrors: false
        atomicWrites: true
        onLoaded: root._onLoaded()
        onLoadFailed: error => root._onLoadFailed(error)
        onSaved: root._onSaved()
        onSaveFailed: error => root._onSaveFailed(error)
    }

    Process {
        id: mkdirProc
        onExited: exitCode => {
            if (!root._saving)
                return;
            if (exitCode !== 0) {
                root._failSave("mkdir -p failed for " + root.stateDir + " (exit code " + exitCode + ")");
                return;
            }
            store.setText(root._pendingText);
        }
    }
}
