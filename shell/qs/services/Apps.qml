pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Installed applications for the launcher and runner.
//
//   all                 visible desktop entries, sorted by name
//   categories          ["All", "Development", "Internet", "Media", "Graphics", "System"]
//   inCategory(name)    entries in a launcher category, sorted by name
//   search(query, max)  fuzzy-ranked entries (name, generic name, keywords, id), usage-boosted
//   managed             true when uwsm manages this session (checked once at start)
//   launch(entry)       start through uwsm when managed, else DesktopEntry.execute(); record usage
//   launchAction(entry, action)  run a desktop action the same way
//   run(argv)           start a command the same way
//   launchCommand(argv) argv as executed (prefixed by uwsm when managed)
//   dolphinAvailable, kcalcAvailable  whether those desktop entries are installed
//   frequent(max)       most-launched entries
Singleton {
    id: root

    readonly property var categories: ["All", "Development", "Internet", "Media", "Graphics", "System"]
    readonly property bool managed: _managed
    readonly property bool dolphinAvailable: _entryAvailable("org.kde.dolphin")
    readonly property bool kcalcAvailable: _entryAvailable("org.kde.kcalc")
    property bool _managed: false

    function _entryAvailable(id: string): bool {
        return DesktopEntries.applications.values.some(app => app && app.id === id);
    }

    // freedesktop main/additional categories -> launcher category
    readonly property var _map: ({
        Development: "Development", IDE: "Development", TextEditor: "Development", Building: "Development", Debugger: "Development",
        Network: "Internet", WebBrowser: "Internet", Email: "Internet", Chat: "Internet", InstantMessaging: "Internet", FileTransfer: "Internet", P2P: "Internet",
        AudioVideo: "Media", Audio: "Media", Video: "Media", Player: "Media", Music: "Media", Game: "Media",
        Graphics: "Graphics", Photography: "Graphics", "2DGraphics": "Graphics", "3DGraphics": "Graphics", RasterGraphics: "Graphics", VectorGraphics: "Graphics",
        System: "System", Settings: "System", Utility: "System", FileManager: "System", Monitor: "System", TerminalEmulator: "System", Office: "System"
    })

    property var usage: ({})   // desktop id -> launch count

    // Wine copies every installed Windows program's start-menu items (changelogs, manuals,
    // uninstallers) into ~/.local/share/applications/wine; keep them out of the launcher.
    // A ~/.local/share/applications file with the same id as a system one is an override
    // (e.g. the Kdenlive wrapper); list each id once, as the entry byId() resolves to.
    readonly property var all: [...new Set(DesktopEntries.applications.values.map(e => e.id))]
        .map(id => DesktopEntries.byId(id))
        .filter(e => e && !e.noDisplay && !e.id.startsWith("wine-") && !Settings.launcherHidden.includes(e.id))
        .sort((a, b) => a.name.localeCompare(b.name))

    function categoryOf(entry) {
        for (const c of entry.categories ?? []) {
            if (_map[c])
                return _map[c];
        }
        return "System";
    }

    function inCategory(name) {
        return name === "All" ? all : all.filter(e => categoryOf(e) === name);
    }

    // Subsequence fuzzy score: higher is better, -1 = no match. Prefix and word starts win.
    function _score(text, q) {
        if (!text)
            return -1;
        const t = text.toLowerCase();
        if (t === q)
            return 1000;
        if (t.startsWith(q))
            return 800 - t.length;
        const word = t.indexOf(" " + q);
        if (word !== -1)
            return 600 - word;
        const sub = t.indexOf(q);
        if (sub !== -1)
            return 400 - sub;
        let ti = 0, gaps = 0;
        for (const ch of q) {
            const at = t.indexOf(ch, ti);
            if (at === -1)
                return -1;
            gaps += at - ti;
            ti = at + 1;
        }
        return 200 - gaps;
    }

    function search(query, max) {
        const q = query.trim().toLowerCase();
        if (!q)
            return frequent(max ?? 8);
        const scored = [];
        for (const e of all) {
            const s = Math.max(_score(e.name, q), _score(e.genericName, q) - 50,
                (e.keywords ?? []).reduce((m, k) => Math.max(m, _score(k, q) - 80), -1), _score(e.id, q) - 100);
            if (s >= 0)
                scored.push({ e, s: s + Math.min(usage[e.id] ?? 0, 50) * 4 });
        }
        scored.sort((a, b) => b.s - a.s || a.e.name.localeCompare(b.e.name));
        return scored.slice(0, max ?? 20).map(x => x.e);
    }

    function frequent(max) {
        return all.filter(e => usage[e.id]).sort((a, b) => usage[b.id] - usage[a.id]).slice(0, max ?? 8);
    }

    function launchCommand(argv) {
        return managed ? ["uwsm", "app", "--", ...argv] : argv.slice();
    }

    function run(argv) {
        if (!argv || argv.length === 0)
            return;
        Quickshell.execDetached(launchCommand(argv));
    }

    function _validEntryId(entry) {
        return /^[A-Za-z0-9_][A-Za-z0-9_.-]*$/.test((entry?.id ?? "") + ".desktop");
    }

    function _validActionId(id) {
        return /^[A-Za-z0-9-]+$/.test(id ?? "");
    }

    // uwsm cannot take an id with spaces or a leading - or ., nor an action id
    // outside [A-Za-z0-9-]; run the parsed Exec line instead.
    function _runDesktop(entry, command) {
        if (!command || command.length === 0)
            return;
        const argv = ["uwsm", "app"];
        if (entry?.runInTerminal)
            argv.push("-T");
        argv.push("--", ...command);
        const workingDirectory = entry?.workingDirectory ?? "";
        if (workingDirectory)
            Quickshell.execDetached({ command: argv, workingDirectory: workingDirectory });
        else
            Quickshell.execDetached(argv);
    }

    function launch(entry) {
        if (!entry)
            return;
        if (managed) {
            if (_validEntryId(entry))
                run([entry.id + ".desktop"]);
            else
                _runDesktop(entry, entry.command);
        } else {
            entry.execute();
        }
        const u = Object.assign({}, usage);
        u[entry.id] = (u[entry.id] ?? 0) + 1;
        usage = u;
        store.setText(JSON.stringify(u));
    }

    function launchAction(entry, action) {
        if (!entry || !action)
            return;
        if (!managed) {
            action.execute();
            return;
        }
        if (_validEntryId(entry) && _validActionId(action.id))
            run([entry.id + ".desktop:" + action.id]);
        else
            _runDesktop(entry, action.command);
    }

    // Checked once at start; any failure (missing uwsm included) means direct launching.
    Process {
        id: uwsmCheck
        running: true
        command: ["sh", "-c", "command -v uwsm >/dev/null 2>&1 && uwsm check is-active compositor-only 2>/dev/null"]
        onExited: code => root._managed = code === 0
    }

    FileView {
        id: store
        path: Quickshell.env("HOME") + "/.local/state/uling-dots/app-usage.json"
        printErrors: false
        onLoaded: {
            try {
                root.usage = JSON.parse(text());
            } catch (e) {}
        }
    }
}
