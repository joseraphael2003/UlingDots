pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Type-first runner (KRunner replacement). Set `query`; `groups` updates as providers answer.
//
//   groups: [{ name, items: [{ kind, title, subtitle, icon, iconPath?, tag, data }] }]
//     group order: Calculator, Unit conversion, Applications, Windows, Files, Web search
//     kind: "calc" | "convert" | "app" | "window" | "file" | "web"
//     calc/convert items also carry: data.value (copyable result), data.hex/binary/octal when integer
//   activate(item)  default action (copy result / launch / focus / open / search)
//   secondary(item) alternate action (open KCalc / reveal file in Dolphin / copy URL)
//   showInFolderAvailable, calcAvailable  whether the alternate actions can run (apps installed)
//
// Calculator and conversion use `qalc` (libqalculate); files use `fd` in $HOME (depth 6,
// hidden files and .git excluded). All arguments go to processes as argv, never through a shell.
Singleton {
    id: root

    readonly property bool showInFolderAvailable: Apps.dolphinAvailable
    readonly property bool calcAvailable: Apps.kcalcAvailable
    property string query: ""
    readonly property var groups: {
        const g = [];
        if (calcItem)
            g.push({ name: calcItem.kind === "convert" ? "Unit conversion" : "Calculator", items: [calcItem] });
        const apps = Apps.search(query, 5).map(e => ({ kind: "app", title: e.name, subtitle: e.genericName || e.comment || "", icon: e.icon, tag: Apps.categoryOf(e).toUpperCase(), data: e }));
        if (apps.length)
            g.push({ name: "Applications", items: apps });
        const wins = _windows();
        if (wins.length)
            g.push({ name: "Windows", items: wins });
        if (fileItems.length)
            g.push({ name: "Files", items: fileItems });
        if (query.trim().length)
            g.push({ name: "Web search", items: [{ kind: "web", title: `Search DuckDuckGo for “${query.trim()}”`, subtitle: "", icon: "web-browser", tag: "ZEN", data: query.trim() }] });
        return g;
    }

    property var calcItem: null
    property var fileItems: []

    function _windows() {
        const q = query.trim().toLowerCase();
        if (q.length < 2)
            return [];
        return Windows.windows.filter(w => (w.title ?? "").toLowerCase().includes(q) || (w.appKey ?? "").includes(q)).slice(0, 4).map(w => {
            const e = Windows.desktopEntryFor(w.appKey);
            return { kind: "window", title: w.title, subtitle: e?.name ?? w.appId, icon: e?.icon ?? "", tag: "WINDOW", data: w };
        });
    }

    function activate(item) {
        switch (item.kind) {
        case "calc":
        case "convert":
            Quickshell.execDetached(["wl-copy", "--", item.data.value]);
            break;
        case "app":
            Apps.launch(item.data);
            break;
        case "window":
            Windows.activate(item.data.id);
            break;
        case "file":
            Apps.run(["xdg-open", item.data]);
            break;
        case "web":
            Apps.run(["xdg-open", "https://duckduckgo.com/?q=" + encodeURIComponent(item.data)]);
            break;
        }
    }

    function secondary(item) {
        switch (item.kind) {
        case "calc":
        case "convert":
            if (Apps.kcalcAvailable) {
                const entry = DesktopEntries.byId("org.kde.kcalc");
                if (entry)
                    Apps.launch(entry);
            }
            break;
        case "file":
            if (Apps.dolphinAvailable)
                Apps.run(["dolphin", "--select", item.data]);
            break;
        case "web":
            Quickshell.execDetached(["wl-copy", "--", "https://duckduckgo.com/?q=" + encodeURIComponent(item.data)]);
            break;
        default:
            activate(item);
        }
    }

    // Results always belong to the current query: clear on every change, and ignore output
    // from processes started for an older query (generation check).
    property int _generation: 0
    onQueryChanged: {
        _generation++;
        calcItem = null;
        fileItems = [];
        if (calc.running)
            calc.signal(15);
        if (files.running)
            files.signal(15);
        debounce.restart();
    }

    // Calculator input must be maths: numbers, operators, and only these words. Anything else
    // (e.g. Qalculate's command() function, which runs external programs) is never evaluated.
    readonly property var _calcWords: new Set([
        "to", "in", "mod", "rem", "sqrt", "cbrt", "abs", "round", "floor", "ceil", "log", "ln", "exp",
        "sin", "cos", "tan", "asin", "acos", "atan", "pi", "e", "deg", "rad", "percent",
        "m", "km", "cm", "mm", "mi", "ft", "yd", "inch", "nmi", "mph", "kph", "kmh", "knot", "knots",
        "kg", "g", "mg", "lb", "lbs", "oz", "t", "l", "ml", "gal", "c", "f", "k", "celsius", "fahrenheit", "kelvin",
        "s", "ms", "min", "h", "hr", "d", "day", "days", "hour", "hours", "minute", "minutes", "second", "seconds", "week", "weeks", "year", "years",
        "b", "kb", "mb", "gb", "tb", "kib", "mib", "gib", "tib", "byte", "bytes", "bit", "bits", "bps", "kbps", "mbps", "gbps",
        "w", "kw", "kwh", "wh", "j", "kj", "cal", "kcal", "v", "a", "hz", "khz", "mhz", "ghz",
        "usd", "eur", "php", "jpy", "gbp", "aud", "cad", "cny", "krw", "sgd", "hex", "bin", "oct", "dec"
    ])
    function _isMath(q) {
        if (!/[0-9]/.test(q) || !/^[0-9a-zA-Z\s.,+\-*\/^%()°$€£¥]+$/.test(q))
            return false;
        return (q.toLowerCase().match(/[a-z]+/g) ?? []).every(w => _calcWords.has(w));
    }

    Timer {
        id: debounce
        interval: 90
        onTriggered: {
            const q = root.query.trim();
            if (root._isMath(q)) {
                calc.gen = root._generation;
                calc.expr = q;
                calc.command = ["qalc", "-t", "--", q];
                calc.running = true;
            }
            if (q.length >= 3 && !q.includes("/")) {
                files.gen = root._generation;
                files.command = ["fd", "--print0", "--max-depth", "6", "--max-results", "4", "--ignore-case", "--fixed-strings", "--exclude", ".git", "--", q, Quickshell.env("HOME")];
                files.running = true;
            }
        }
    }

    Process {
        id: calc
        property int gen: -1
        property string expr: ""
        stdout: StdioCollector {
            onStreamFinished: {
                const out = text.trim();
                const q = calc.expr;
                if (calc.gen !== root._generation || !out || out === q || /error|warning/i.test(out))
                    return;
                const convert = /\b(to|in|->)\b/i.test(q);
                const item = { kind: convert ? "convert" : "calc", title: `${q} = ${out}`, subtitle: "", icon: "accessories-calculator", tag: convert ? "CONVERT" : "COPY", data: { expression: q, value: out } };
                if (/^-?\d+$/.test(out) && Number.isSafeInteger(Number(out))) {
                    const n = Number(out);
                    const neg = n < 0, a = Math.abs(n);
                    item.data.hex = (neg ? "-" : "") + "0x" + a.toString(16).toUpperCase();
                    item.data.binary = (neg ? "-" : "") + "0b" + a.toString(2);
                    item.data.octal = (neg ? "-" : "") + "0o" + a.toString(8);
                }
                root.calcItem = item;
            }
        }
    }

    Process {
        id: files
        property int gen: -1
        stdout: StdioCollector {
            onStreamFinished: {
                if (files.gen !== root._generation)
                    return;
                const home = Quickshell.env("HOME");
                // NUL-separated: newlines are legal in file names.
                root.fileItems = text.split("\0").filter(Boolean).map(p => {
                    const name = p.replace(/\/$/, "").split("/").pop();
                    const dir = p.replace(/\/?[^\/]*\/?$/, "").replace(home, "~");
                    return { kind: "file", title: name, subtitle: dir, icon: p.endsWith("/") ? "folder" : "text-x-generic", tag: dir.toUpperCase(), data: p };
                });
            }
        }
    }
}
