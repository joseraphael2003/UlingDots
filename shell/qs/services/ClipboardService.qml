pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Clipboard history service backed by cliphist + wl-copy.
// Loads on demand (zero background timers), passes data strictly via argv arrays (never
// shell-interpolated clipboard content), and lazily decodes thumbnails under $XDG_RUNTIME_DIR.
Singleton {
    id: root

    property var entries: []
    property bool loading: false
    property var thumbPaths: Object.create(null)
    property int thumbRevision: 0
    property var fullTextCache: Object.create(null)
    property int textRevision: 0

    readonly property int maxItems: Theme.component.clipboard?.maxItems ?? 100
    readonly property string cacheDir: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/uling-dots-clip"
    readonly property double cacheBudgetBytes: 64 * 1024 * 1024
    readonly property int textByteLimit: 65536
    readonly property int textDisplayLimit: 16000

    property var _thumbQueue: []
    property string _thumbActiveId: ""
    property string _thumbActiveExt: "png"
    property int _thumbActiveEpoch: 0
    property int _thumbEpoch: 0
    property string _pendingTextId: ""
    property string _textActiveId: ""
    property int _textActiveEpoch: 0
    property int _textEpoch: 0
    property var _deleteQueue: []
    property bool _wiping: false
    property int _listEpoch: 0
    property int _listStartEpoch: 0
    property bool _refreshAgain: false
    property bool _listStreamDone: false
    property bool _listExited: false
    property int _listExitCode: 0
    property var _listParsed: []
    property var _listIds: []
    property var _validIds: null
    property var _reconcilePendingIds: null

    readonly property string thumbScript: [
        'dir="$1"; id="$2"; ext="$3"',
        'mkdir -p -- "$dir" || exit 1',
        'out="$dir/$id.$ext"',
        '[ -s "$out" ] && exit 0',
        'tmp="$dir/.tmp-$id.$ext"',
        'rm -f -- "$tmp"',
        'if command -v magick >/dev/null 2>&1; then',
        '  if cliphist decode "$id" | magick - -thumbnail 256x256 "$tmp" 2>/dev/null && [ -s "$tmp" ]; then',
        '    mv -f -- "$tmp" "$out" && exit 0',
        '  fi',
        '  rm -f -- "$tmp"',
        'fi',
        'cliphist decode "$id" > "$tmp" && mv -f -- "$tmp" "$out"'
    ].join("\n")

    readonly property string reconcileScript: [
        'dir="$1"; budget="$2"; shift 2',
        'mkdir -p -- "$dir" || exit 0',
        'valid=" $* "',
        'tmp=$(mktemp) || exit 0',
        'total=0',
        'for f in "$dir"/*; do',
        '  [ -f "$f" ] || continue',
        '  base=${f##*/}',
        '  case "$base" in .*) continue ;; esac',
        '  id=${base%%.*}',
        '  case "$id" in ""|*[!0-9]*) rm -f -- "$f"; continue ;; esac',
        '  case "$valid" in *" $id "*) ;; *) rm -f -- "$f"; continue ;; esac',
        '  size=$(stat -c %s -- "$f" 2>/dev/null) || size=0',
        '  printf "%s %s %s\\n" "$id" "$size" "$f" >> "$tmp"',
        '  total=$((total + size))',
        'done',
        'if [ "$total" -gt "$budget" ]; then',
        '  while IFS=" " read -r id size f; do',
        '    [ "$total" -le "$budget" ] && break',
        '    rm -f -- "$f"',
        '    total=$((total - size))',
        '    printf "E%s\\n" "$id"',
        '  done <<EOF',
        '$(sort -n -k1,1 "$tmp")',
        'EOF',
        'fi',
        'find "$dir" -maxdepth 1 -type f -name ".tmp-*" -mmin +5 -delete 2>/dev/null',
        'rm -f -- "$tmp"',
        'exit 0'
    ].join("\n")

    function _cleanId(value) {
        return String(value ?? "").replace(/[^0-9]/g, "");
    }

    function _parseLine(line) {
        const tabIdx = line.indexOf("\t");
        if (tabIdx <= 0)
            return null;
        const id = line.slice(0, tabIdx).replace(/[^0-9]/g, "");
        if (!id)
            return null;
        const preview = line.slice(tabIdx + 1);
        const imgMatch = preview.match(/^\[\[\s*binary data\s+(.+?)\s+(png|jpe?g|webp|gif|bmp)(?:\s+(\d+x\d+))?\s*\]\]$/i);
        const binMatch = !imgMatch ? preview.match(/^\[\[\s*binary data\s+([^\]]+)\]\]$/i) : null;
        const isImage = imgMatch !== null;
        const format = imgMatch ? imgMatch[2].toUpperCase() : (binMatch ? "BINARY" : "");
        const ext = imgMatch ? imgMatch[2].toLowerCase().replace("jpeg", "jpg") : "png";
        const sizeLabel = imgMatch ? imgMatch[1].trim() : (binMatch ? binMatch[1].trim() : "");
        const dims = (imgMatch && imgMatch[3]) ? imgMatch[3] : "";
        return {
            id: id,
            rawLine: line,
            preview: preview,
            isImage: isImage,
            isBinary: !!(imgMatch || binMatch),
            format: format,
            ext: ext,
            sizeLabel: sizeLabel,
            dims: dims
        };
    }

    function refresh() {
        if (root._wiping)
            return;
        if (listProc.running) {
            root._refreshAgain = true;
            return;
        }
        root._listStreamDone = false;
        root._listExited = false;
        root._listExitCode = 0;
        root._listParsed = [];
        root._listIds = [];
        root._listStartEpoch = root._listEpoch;
        listProc.running = true;
    }

    function _finishList() {
        if (!root._listStreamDone || !root._listExited)
            return;
        root._listStreamDone = false;
        root._listExited = false;
        const code = root._listExitCode;
        const epochOk = root._listStartEpoch === root._listEpoch;
        const parsed = root._listParsed;
        const ids = root._listIds;
        root._listParsed = [];
        root._listIds = [];
        if (code === 0 && epochOk && !root._wiping) {
            root.entries = parsed;
            const valid = Object.create(null);
            for (let i = 0; i < ids.length; i++)
                valid[ids[i]] = true;
            root._validIds = valid;
            root._pruneRemoved(valid);
            root._startReconcile(ids);
        } else if (code === 0 && !epochOk && !root._wiping) {
            root._refreshAgain = true;
        }
        if (root._refreshAgain && !root._wiping) {
            root._refreshAgain = false;
            root.refresh();
        } else if (root._wiping) {
            root._refreshAgain = false;
        }
    }

    function _dropMemoryId(id, bumpRevisions) {
        let changed = false;
        if (root.thumbPaths[id] !== undefined) {
            const copyT = Object.assign(Object.create(null), root.thumbPaths);
            delete copyT[id];
            root.thumbPaths = copyT;
            changed = true;
            if (bumpRevisions)
                root.thumbRevision++;
        }
        if (root.fullTextCache[id] !== undefined) {
            const copyF = Object.assign(Object.create(null), root.fullTextCache);
            delete copyF[id];
            root.fullTextCache = copyF;
            changed = true;
            if (bumpRevisions)
                root.textRevision++;
        }
        return changed;
    }

    function _pruneRemoved(valid) {
        let changedT = false;
        const copyT = Object.assign(Object.create(null), root.thumbPaths);
        for (const k of Object.keys(copyT)) {
            if (!valid[k]) {
                delete copyT[k];
                changedT = true;
            }
        }
        if (changedT) {
            root.thumbPaths = copyT;
            root.thumbRevision++;
        }
        let changedF = false;
        const copyF = Object.assign(Object.create(null), root.fullTextCache);
        for (const k of Object.keys(copyF)) {
            if (!valid[k]) {
                delete copyF[k];
                changedF = true;
            }
        }
        if (changedF) {
            root.fullTextCache = copyF;
            root.textRevision++;
        }
        // Drop queued work and invalidate active jobs for entries no longer listed.
        if (root._thumbQueue.length > 0)
            root._thumbQueue = root._thumbQueue.filter(q => valid[q.id]);
        if (root._thumbActiveId && !valid[root._thumbActiveId]) {
            root._thumbEpoch++;
            _terminate(thumbProc);
        }
        if (root._pendingTextId && !valid[root._pendingTextId])
            root._pendingTextId = "";
        if (root._textActiveId && !valid[root._textActiveId]) {
            root._textEpoch++;
            _terminate(textProc);
        }
    }

    function _terminate(proc) {
        if (!proc || !proc.running)
            return;
        try {
            proc.signal(15);
        } catch (e) {
            try { proc["signal"](15); } catch (e2) {}
        }
    }

    function _startReconcile(ids) {
        if (root._wiping)
            return;
        if (reconcileProc.running) {
            root._reconcilePendingIds = ids;
            return;
        }
        root._reconcilePendingIds = null;
        const cmd = ["bash", "-c", root.reconcileScript, "_", root.cacheDir, String(Math.round(root.cacheBudgetBytes))];
        for (let i = 0; i < ids.length; i++)
            cmd.push(ids[i]);
        reconcileProc.command = cmd;
        reconcileProc.running = true;
    }

    function _consumeReconcileOutput(out) {
        let pos = 0;
        const len = out ? out.length : 0;
        while (pos < len) {
            let nl = out.indexOf("\n", pos);
            if (nl < 0)
                nl = len;
            const line = out.slice(pos, nl);
            pos = nl + 1;
            if (line.length > 1 && line.charAt(0) === "E") {
                const id = root._cleanId(line.slice(1));
                if (id)
                    root._dropMemoryId(id, true);
            }
        }
    }

    function thumbFor(entry) {
        if (!entry || !entry.isImage)
            return "";
        return thumbPaths[entry.id] ?? "";
    }

    function ensureThumbnail(entry) {
        if (!entry || !entry.isImage)
            return;
        const id = root._cleanId(entry.id);
        if (!id || thumbPaths[id] || _thumbActiveId === id)
            return;
        if (_thumbQueue.some(q => q.id === id))
            return;
        _thumbQueue.push({ id: id, ext: entry.ext || "png" });
        _drainThumbQueue();
    }

    function _drainThumbQueue() {
        if (root._wiping || thumbProc.running)
            return;
        while (root._thumbQueue.length > 0) {
            const next = root._thumbQueue.shift();
            const id = root._cleanId(next.id);
            if (!id || (root._validIds && !root._validIds[id]) || root.thumbPaths[id])
                continue;
            const ext = String(next.ext || "png").replace(/[^a-zA-Z0-9]/g, "") || "png";
            root._thumbActiveId = id;
            root._thumbActiveExt = ext;
            root._thumbActiveEpoch = root._thumbEpoch;
            thumbProc.command = ["sh", "-c", root.thumbScript, "_", root.cacheDir, id, ext];
            thumbProc.running = true;
            return;
        }
    }

    function textInfoFor(entry) {
        if (!entry || entry.isBinary)
            return null;
        return fullTextCache[entry.id] ?? null;
    }

    function ensureFullText(entry) {
        if (!entry || entry.isBinary)
            return;
        const id = root._cleanId(entry.id);
        if (!id || fullTextCache[id])
            return;
        _pendingTextId = id;
        _drainTextFetch();
    }

    function _drainTextFetch() {
        if (root._wiping || textProc.running || !root._pendingTextId)
            return;
        while (root._pendingTextId) {
            const id = root._cleanId(root._pendingTextId);
            root._pendingTextId = "";
            if (!id || (root._validIds && !root._validIds[id]) || root.fullTextCache[id])
                continue;
            root._textActiveId = id;
            root._textActiveEpoch = root._textEpoch;
            textProc.command = ["sh", "-c", 'cliphist decode "$1" | head -c 65536', "_", id];
            textProc.running = true;
            return;
        }
    }

    function copyEntry(entry) {
        if (!entry || !entry.id)
            return;
        const id = root._cleanId(entry.id);
        if (!id)
            return;
        Quickshell.execDetached(["sh", "-c", 'cliphist decode "$1" | wl-copy', "_", id]);
    }

    function deleteEntry(entry) {
        if (!entry)
            return;
        const id = root._cleanId(entry.id);
        if (!id)
            return;
        root.entries = root.entries.filter(e => e.id !== id);
        if (root._validIds)
            delete root._validIds[id];
        root._dropMemoryId(id, true);
        if (root._thumbQueue.length > 0)
            root._thumbQueue = root._thumbQueue.filter(q => q.id !== id);
        if (root._thumbActiveId === id) {
            root._thumbEpoch++;
            _terminate(thumbProc);
        }
        if (root._pendingTextId === id)
            root._pendingTextId = "";
        if (root._textActiveId === id) {
            root._textEpoch++;
            _terminate(textProc);
        }
        root._listEpoch++;
        root._deleteQueue.push(id);
        if (!deleteProc.running)
            root._runDelete();
    }

    function _runDelete() {
        if (deleteProc.running || root._deleteQueue.length === 0)
            return;
        const id = root._cleanId(root._deleteQueue.shift());
        if (!id) {
            root._runDelete();
            return;
        }
        deleteProc.command = [
            "sh", "-c",
            'rm -f -- "$1/$2".* 2>/dev/null; printf "%s\\n" "$2" | cliphist delete',
            "_", root.cacheDir, id
        ];
        deleteProc.running = true;
    }

    function clearAll() {
        if (root._wiping || wipeProc.running)
            return;
        root._wiping = true;
        root._listEpoch++;
        root._deleteQueue = [];
        root._thumbQueue = [];
        root._pendingTextId = "";
        root._thumbEpoch++;
        root._textEpoch++;
        _terminate(thumbProc);
        _terminate(textProc);
        _terminate(deleteProc);
        root._validIds = Object.create(null);
        entries = [];
        thumbPaths = Object.create(null);
        thumbRevision++;
        fullTextCache = Object.create(null);
        textRevision++;
        wipeProc.command = ["sh", "-c", 'cliphist wipe && rm -rf -- "$1"', "_", root.cacheDir];
        wipeProc.running = true;
    }

    function cancelPending() {
        root._thumbQueue = [];
        root._pendingTextId = "";
        root._thumbEpoch++;
        root._textEpoch++;
        _terminate(thumbProc);
        _terminate(textProc);
    }

    Process {
        id: listProc
        command: ["cliphist", "list"]
        onStarted: root.loading = true
        stdout: StdioCollector {
            onStreamFinished: {
                const raw = text;
                const parsed = [];
                const ids = [];
                let pos = 0;
                const len = raw.length;
                while (pos < len) {
                    let nl = raw.indexOf("\n", pos);
                    if (nl < 0)
                        nl = len;
                    const line = raw.slice(pos, nl);
                    pos = nl + 1;
                    if (!line)
                        continue;
                    const tabIdx = line.indexOf("\t");
                    if (tabIdx <= 0)
                        continue;
                    const id = line.slice(0, tabIdx).replace(/[^0-9]/g, "");
                    if (!id)
                        continue;
                    ids.push(id);
                    if (parsed.length < root.maxItems) {
                        const item = root._parseLine(line);
                        if (item)
                            parsed.push(item);
                    }
                }
                root._listParsed = parsed;
                root._listIds = ids;
                root._listStreamDone = true;
                root._finishList();
            }
        }
        onExited: (code) => {
            root.loading = false;
            root._listExitCode = code;
            root._listExited = true;
            root._finishList();
        }
    }

    Process {
        id: thumbProc
        onExited: (code) => {
            const id = root._thumbActiveId;
            const ext = root._thumbActiveExt || "png";
            const epochOk = root._thumbActiveEpoch === root._thumbEpoch;
            root._thumbActiveId = "";
            root._thumbActiveExt = "png";
            root._thumbActiveEpoch = 0;
            if (code === 0 && id && epochOk && !root._wiping
                    && (!root._validIds || root._validIds[id])) {
                const next = Object.assign(Object.create(null), root.thumbPaths);
                next[id] = `file://${root.cacheDir}/${id}.${ext}`;
                root.thumbPaths = next;
                root.thumbRevision++;
            }
            root._drainThumbQueue();
        }
    }

    Process {
        id: textProc
        stdout: StdioCollector {
            onStreamFinished: {
                const id = root._textActiveId;
                const epochOk = root._textActiveEpoch === root._textEpoch;
                root._textActiveId = "";
                root._textActiveEpoch = 0;
                if (!id || !epochOk || root._wiping)
                    return;
                const raw = text;
                const clipped = raw.length > root.textDisplayLimit ? raw.slice(0, root.textDisplayLimit) : raw;
                let lines = 0;
                if (raw.length > 0) {
                    lines = 1;
                    for (let i = 0; i < raw.length; i++) {
                        if (raw.charCodeAt(i) === 10)
                            lines++;
                    }
                }
                const next = Object.assign(Object.create(null), root.fullTextCache);
                next[id] = {
                    text: clipped,
                    truncated: raw.length > root.textDisplayLimit,
                    chars: raw.length,
                    lines: lines
                };
                root.fullTextCache = next;
                root.textRevision++;
            }
        }
        onExited: {
            root._textActiveId = "";
            root._textActiveEpoch = 0;
            root._drainTextFetch();
        }
    }

    Process {
        id: deleteProc
        onExited: {
            if (root._wiping)
                return;
            if (root._deleteQueue.length > 0)
                root._runDelete();
            else
                root.refresh();
        }
    }

    Process {
        id: wipeProc
        onExited: {
            root._wiping = false;
            root.refresh();
        }
    }

    Process {
        id: reconcileProc
        stdout: StdioCollector {
            onStreamFinished: root._consumeReconcileOutput(text)
        }
        onExited: {
            if (root._reconcilePendingIds && !root._wiping) {
                const pending = root._reconcilePendingIds;
                root._reconcilePendingIds = null;
                root._startReconcile(pending);
            } else {
                root._reconcilePendingIds = null;
            }
        }
    }
}
