#!/usr/bin/env python3
"""List this config's static bind declarations without executing Lua.

Also used as a library by desktop-settings.py (load_binds): each entry carries a self-contained
Lua dispatcher so a rebind can be emitted without the local helpers of the bind files.
"""

import json
from pathlib import Path
import re


ROOT = Path(__file__).resolve().parents[1] / "hypr"
LAUNCH_DEFAULT = "$HOME/.local/share/uling-dots/scripts/launch-default"
PART = re.compile(r'''("[^"\\]*(?:\\.[^"\\]*)*"|'[^'\\]*(?:\\.[^'\\]*)*'|[\w]+)''')


def resolve(expression, variables):
    out = []
    for match in PART.finditer(expression):
        part = match[0]
        if part[:1] in ('"', "'"):
            out.append(part[1:-1])
        elif part in variables:
            out.append(str(variables[part]))
        else:
            return ""
    return re.sub(r"\s*\+\s*", " + ", "".join(out)).strip()


# Plain names for dispatchers and launched programs; anything unlisted keeps its raw name.
NAMES = {
    "window.close": "Close window", "window.fullscreen": "Fullscreen", "window.float": "Toggle floating",
    "window.pin": "Pin window", "window.move": "Move window", "window.resize": "Resize window",
    "window.cycle_next": "Next window", "focus": "Focus", "workspace": "Go to workspace",
    "window.move_to_workspace": "Move window to workspace", "exit": "Quit Hyprland",
    "uwsm stop": "Log out",
    "dolphin": "Files (Dolphin)", "Controlcenter": "Control Center", "window.kill": "Force quit window",
    "launch-default browser": "Browser", "launch-default files": "Files",
    "launch-default terminal": "Terminal",
    "loginctl lock-session": "Lock screen", "window.drag": "Move window (drag)",
}

# Any terminal emulator gets the same neutral name.
TERMINALS = {"ghostty", "konsole", "kitty", "foot", "alacritty", "wezterm", "xterm",
             "com.mitchellh.ghostty", "org.kde.konsole"}

# Binds whose action has no readable name (Lua functions, helper closures).
KEYS = {
    "SUPER + SHIFT + P": "Cycle power profile", "SUPER + Next": "Minimize window",
    "SUPER + CTRL + A": "Focus urgent or last window", "SUPER + SHIFT + S": "Region screenshot (opens Spectacle)",
    "SUPER + Print": "Full-screen screenshot", "SUPER + mouse_down": "Next workspace",
    "SUPER + mouse_up": "Previous workspace",
}


COMMANDS = [
    (r"wpctl set-volume .*\+$", "Volume up"), (r"wpctl set-volume .*-$", "Volume down"),
    (r"wpctl set-mute @DEFAULT_AUDIO_SOURCE@", "Mute microphone"), (r"wpctl set-mute", "Mute"),
    (r"playerctl play-pause", "Play / pause"), (r"playerctl next", "Next track"),
    (r"playerctl previous", "Previous track"), (r"playerctl stop", "Stop playback"),
    (r"playerctl position \d+-", "Seek back"), (r"playerctl position \d+\+", "Seek forward"),
    (r"brightnessctl .*\+$", "Brightness up"), (r"brightnessctl .*-$", "Brightness down"),
]


def describe(action, variables):
    text = _describe(action, variables)
    for pattern, label in COMMANDS:
        if re.search(pattern, text):
            return label
    name, sep, rest = text.partition(" · ")
    if rest.isdigit() and name in ("focus", "window.move"):
        return ("Workspace " if name == "focus" else "Move window to workspace ") + rest
    if name.casefold().removesuffix(".desktop") in TERMINALS:
        return "Terminal" + sep + rest
    return NAMES.get(name, name) + sep + rest


def _describe(action, variables):
    if match := re.match(r'qs\("([\w-]+)",\s*"([\w-]+)"\)', action):
        return f"{match[1].replace('-', ' ').capitalize()} · {match[2]}"
    if match := re.match(r'launch_default\([\'\"](browser|files|terminal)[\'\"]\)', action):
        return "launch-default " + match[1]
    if match := re.match(r'(?:app|hl\.dsp\.exec_cmd)\([\'\"]([^\'\"]+)', action):
        return match[1]
    if re.search(r'hl\.dsp\.window\.fullscreen\(.*mode\s*=\s*"maximized"', action):
        return "Maximize"
    if match := re.search(r'hl\.dsp\.([.\w]+)', action):
        params = re.search(r'(?:direction|workspace)\s*=\s*("[^"]+"|\w+)', action)
        if params:
            value = resolve(params[1], variables) or params[1]
            return f"{match[1]} · {value}"
        return match[1]
    if match := re.match(r'switcher_step\("(\w+)"\)', action):
        return f"Window switcher · {match[1]}"
    if match := re.search(r'snap_keyboard\("(\w+)"\)', action):
        return f"Snap window · {match[1]}"
    return action.split("(", 1)[0] or "Custom action"



# --- key canonicalisation ----------------------------------------------------------------------

# Safety binds that can never be changed from Settings: Meta tap (launcher), leave session,
# fallback terminal and Settings itself.
LOCKED_CANONICAL = ("super_l", "super_r", "super + shift + escape", "super + shift + return", "super + comma")

MODIFIERS = {"super": "super", "meta": "super", "mod4": "super", "logo": "super", "win": "super",
             "ctrl": "ctrl", "control": "ctrl", "alt": "alt", "mod1": "alt", "shift": "shift"}
MODIFIER_ORDER = ("super", "ctrl", "alt", "shift")
KEY_ALIASES = {"enter": "return", "kp_enter": "return", "esc": "escape", "page_up": "prior", "pgup": "prior",
               "page_down": "next", "pgdn": "next", "pgdown": "next"}


def canonical_key(keys):
    """Order-, case- and alias-insensitive form of a Hyprland key combination (\"\" if empty)."""
    mods, key = [], []
    for part in re.split(r"\s*\+\s*", str(keys or "").strip()):
        part = part.strip().casefold()
        if not part:
            continue
        if part in MODIFIERS:
            if MODIFIERS[part] not in mods:
                mods.append(MODIFIERS[part])
        else:
            key.append(KEY_ALIASES.get(part, part))
    if not key:
        return ""
    return " + ".join([m for m in MODIFIER_ORDER if m in mods] + key)


# --- tiny Lua scanner (no evaluation of Lua) ---------------------------------------------------

TOKEN = re.compile(
    r"""(?P<ws>\s+)|(?P<comment>--\[(?P<cl>=*)\[.*?\](?P=cl)\]|--[^\n]*)"""
    r"""|(?P<string>"(?:[^"\\\n]|\\.)*"|'(?:[^'\\\n]|\\.)*'|\[(?P<sl>=*)\[.*?\](?P=sl)\])"""
    r"""|(?P<number>\d+(?:\.\d+)?)|(?P<name>[A-Za-z_]\w*)|(?P<op>\.\.\.|\.\.|==|~=|<=|>=|//|::|.)""",
    re.S)
OPEN_BLOCK = {"function", "if", "do", "repeat"}
CLOSE_BLOCK = {"end", "until"}


class Tok:
    __slots__ = ("kind", "text", "start", "end")

    def __init__(self, kind, text, start, end):
        self.kind, self.text, self.start, self.end = kind, text, start, end


def tokenize(source):
    out = []
    for m in TOKEN.finditer(source):
        if m.lastgroup in ("ws", "comment", "cl", "sl"):
            continue
        kind = "string" if m["string"] is not None else "number" if m["number"] is not None \
            else "name" if m["name"] is not None else "op"
        out.append(Tok(kind, m[0], m.start(), m.end()))
    return out


def string_value(text):
    if text.startswith("["):
        return re.sub(r"^\[=*\[\n?|\]=*\]$", "", text)
    return re.sub(r"\\(.)", lambda m: {"n": "\n", "t": "\t"}.get(m[1], m[1]), text[1:-1], flags=re.S)


def lua_quote(value):
    return '"' + "".join(f"\\{b:03d}" if b < 32 or b >= 127 else "\\" + chr(b) if b in (34, 92) else chr(b)
                         for b in str(value).encode()) + '"'


def is_open(tok):
    return tok.kind == "name" and tok.text in OPEN_BLOCK or tok.kind == "op" and tok.text in "({["


def is_close(tok):
    return tok.kind == "name" and tok.text in CLOSE_BLOCK or tok.kind == "op" and tok.text in ")}]"


def matching(toks, i):
    """Index of the token closing the bracket/block opened at toks[i]."""
    depth = 0
    for j in range(i, len(toks)):
        if is_open(toks[j]):
            depth += 1
        elif is_close(toks[j]):
            depth -= 1
            if depth == 0:
                return j
    raise ValueError("Unbalanced Lua block")


def call_args(toks, i):
    """Argument token ranges (lo, hi exclusive) of the call whose '(' is toks[i]; plus the ')' index."""
    close = matching(toks, i)
    args, depth, lo = [], 0, i + 1
    for j in range(i + 1, close):
        if is_open(toks[j]):
            depth += 1
        elif is_close(toks[j]):
            depth -= 1
        elif depth == 0 and toks[j].kind == "op" and toks[j].text == ",":
            args.append((lo, j))
            lo = j + 1
    if lo < close:
        args.append((lo, close))
    return args, close


class Unresolved(Exception):
    pass


class Eval:
    """Strings, integers, + - * / %, .., tostring(), names from env: all a bind key needs."""

    def __init__(self, toks, lo, hi, env):
        self.toks, self.pos, self.hi, self.env = toks, lo, hi, env

    def peek(self):
        return self.toks[self.pos].text if self.pos < self.hi else None

    def take(self):
        tok = self.toks[self.pos]
        self.pos += 1
        return tok

    def run(self):
        value = self.concat()
        if self.pos != self.hi:
            raise Unresolved()
        return value

    def concat(self):
        value = self.add()
        while self.peek() == "..":
            self.take()
            value = self.text(value) + self.text(self.add())
        return value

    def add(self):
        value = self.mul()
        while self.peek() in ("+", "-"):
            op = self.take().text
            right = self.mul()
            value = value + right if op == "+" else value - right
        return value

    def mul(self):
        value = self.primary()
        while self.peek() in ("*", "/", "%"):
            op = self.take().text
            right = self.primary()
            value = value * right if op == "*" else value // right if op == "/" else value % right
        return value

    @staticmethod
    def text(value):
        if not isinstance(value, (str, int)):
            raise Unresolved()
        return str(value)

    def primary(self):
        if self.pos >= self.hi:
            raise Unresolved()
        tok = self.take()
        if tok.kind == "string":
            return string_value(tok.text)
        if tok.kind == "number" and tok.text.isdigit():
            return int(tok.text)
        if tok.kind == "op" and tok.text == "(":
            value = self.concat()
            if self.peek() != ")":
                raise Unresolved()
            self.take()
            return value
        if tok.kind == "name" and tok.text == "tostring" and self.peek() == "(":
            self.take()
            value = self.concat()
            if self.peek() != ")":
                raise Unresolved()
            self.take()
            return self.text(value)
        if tok.kind == "name" and tok.text in self.env and isinstance(self.env[tok.text], (str, int)):
            return self.env[tok.text]
        raise Unresolved()


def evaluate(toks, lo, hi, env):
    try:
        return Eval(toks, lo, hi, env).run()
    except (Unresolved, ZeroDivisionError):
        return None


# --- bind collection --------------------------------------------------------------------------


def render(source, toks, lo, hi, env, consts):
    """Source text of toks[lo:hi] with loop variables and string constants replaced by literals."""
    out, cursor = [], toks[lo].start if lo < hi else 0
    for j in range(lo, hi):
        tok = toks[j]
        out.append(source[cursor:tok.start])
        cursor = tok.end
        text = tok.text
        if tok.kind == "name" and not (j > lo and toks[j - 1].text == ".") \
                and not (j + 1 < hi and toks[j + 1].text == "="):
            value = env.get(text, consts.get(text))
            if isinstance(value, bool) or value is None:
                value = None
            if isinstance(value, int):
                text = str(value)
            elif isinstance(value, str):
                text = lua_quote(value)
        out.append(text)
    return "".join(out)


def expand_dispatcher(source, toks, lo, hi, env, consts, dispatchers):
    """(self-contained Lua dispatcher, switcher direction or None)."""
    first = toks[lo]
    if first.kind == "name" and lo + 1 < hi and toks[lo + 1].text == "(" and matching(toks, lo + 1) == hi - 1:
        args, _ = call_args(toks, lo + 1)
        if first.text == "switcher_step":
            direction = evaluate(toks, args[0][0], args[0][1], env)
            return None, direction
        if first.text == "app" and len(args) == 1:
            return ('hl.dsp.exec_cmd("uwsm app -- " .. '
                    + render(source, toks, *args[0], env, consts) + ")"), None
        if first.text == "launch_default" and len(args) == 1:
            role = evaluate(toks, *args[0], dict(env, **consts))
            if role in ("browser", "files", "terminal"):
                return (f"hl.dsp.exec_cmd({lua_quote(LAUNCH_DEFAULT + ' ' + role)})"), None
        if first.text == "qs" and len(args) == 2 and "QS" in consts:
            return ("hl.dsp.exec_cmd(" + lua_quote(consts["QS"]) + " .. "
                    + render(source, toks, *args[0], env, consts) + ' .. " " .. '
                    + render(source, toks, *args[1], env, consts) + ")"), None
    if hi - lo == 1 and first.kind == "name" and first.text in dispatchers:
        return dispatchers[first.text], None
    return render(source, toks, lo, hi, env, consts), None


def for_header(toks, i, env):
    """Loop environments for `for i = a, b do` and `for _, v in ipairs({ ... }) do`, plus the `do` index."""
    do = next(j for j in range(i, len(toks)) if toks[j].text == "do")
    name = toks[i + 1].text
    if toks[i + 2].text == "=":
        comma = next(j for j in range(i + 3, do) if toks[j].text == ",")
        low, high = evaluate(toks, i + 3, comma, env), evaluate(toks, comma + 1, do, env)
        if isinstance(low, int) and isinstance(high, int):
            return [dict(env, **{name: n}) for n in range(low, high + 1)], do
    elif toks[i + 2].text == "," and toks[i + 4].text == "in" and toks[i + 5].text == "ipairs":
        name = toks[i + 3].text
        values = [string_value(t.text) for t in toks[i + 6:do] if t.kind == "string"]
        return [dict(env, **{name: v}) for v in values], do
    return None, do


def statement_end(toks, i, hi):
    """End (exclusive) of the expression starting at toks[i]: stops before a token that starts a statement."""
    j, depth = i, 0
    while j < hi:
        tok = toks[j]
        if is_open(tok):
            depth += 1
        elif is_close(tok):
            depth -= 1
        elif depth == 0 and j > i:
            prev = toks[j - 1]
            continues = prev.kind == "op" and prev.text not in ")}]" or tok.kind == "op" and tok.text in ("..", "+", "-", "*", "/", "%", "==", "~=", "<", ">") \
                or tok.kind == "name" and tok.text in ("and", "or") or prev.kind == "name" and prev.text in ("and", "or", "not")
            if tok.kind == "name" and not continues and prev.kind in ("name", "string", "number") or \
               tok.kind == "name" and tok.text in ("local", "for", "if", "hl", "end") and not continues:
                return j
            if prev.text in (")", "}", "]") and not continues and tok.kind in ("name", "string", "number"):
                return j
        j += 1
    return hi


WORKSPACE_CALL = re.compile(r"^hl\.dsp\.(?:focus|window\.move)\(\s*\{(?=[^}]*\bworkspace\s*=)")


def bind_group(dispatcher_lua):
    """Workspace focus/move binds form the `workspaces` group; everything else is ungrouped."""
    return "workspaces" if isinstance(dispatcher_lua, str) and WORKSPACE_CALL.match(dispatcher_lua.strip()) else ""


def scan(source, toks, lo, hi, env, consts, dispatchers, ops):
    i = lo
    while i < hi:
        tok = toks[i]
        if tok.kind == "name" and tok.text == "local":
            if toks[i + 1].text == "function":
                i = matching(toks, i + 1) + 1
                continue
            name = toks[i + 1].text
            if i + 2 < hi and toks[i + 2].text == "=":
                end = statement_end(toks, i + 3, hi)
                value = evaluate(toks, i + 3, end, dict(env, **consts))
                if value is not None:
                    if isinstance(value, str) and env is not None and not consts.get("_in_loop"):
                        consts[name] = value
                    env = dict(env, **{name: value})
                elif toks[i + 3].text == "hl":
                    dispatchers[name], _ = expand_dispatcher(source, toks, i + 3, end, env, consts, dispatchers)
                i = end
            else:
                i += 2
            continue
        if tok.kind == "name" and tok.text == "for":
            envs, do = for_header(toks, i, env)
            end = matching(toks, do)
            looped = []
            for loop_env in envs or []:
                inner = dict(consts, _in_loop=True)
                scan(source, toks, do + 1, end, loop_env, inner, dispatchers, looped)
            looped.sort(key=lambda op: op[3])  # statement-major, then iteration (stable)
            ops.extend(looped)
            i = end + 1
            continue
        if tok.kind == "name" and tok.text in ("function", "if", "do", "repeat", "while"):
            opener = next(j for j in range(i, hi) if toks[j].text == "do") if tok.text == "while" else i
            i = matching(toks, opener) + 1
            continue
        if tok.text == "hl" and i + 3 < hi and toks[i + 1].text == "." and toks[i + 2].text in ("bind", "unbind") \
                and toks[i + 3].text == "(":
            args, close = call_args(toks, i + 3)
            keys = evaluate(toks, *args[0], dict(env, **consts))
            if keys:
                keys = re.sub(r"\s*\+\s*", " + ", str(keys)).strip()
                canonical = canonical_key(keys)
                if toks[i + 2].text == "unbind":
                    ops.append(("unbind", canonical, None, i))
                else:
                    action = source[toks[args[1][0]].start:toks[args[1][1] - 1].end]
                    lua, direction = expand_dispatcher(source, toks, *args[1], env, consts, dispatchers)
                    ops.append(("bind", canonical, {
                        "keys": keys, "canonical": canonical,
                        "description": KEYS.get(keys) or describe(action, dict(env, **consts)),
                        "locked": canonical in LOCKED_CANONICAL, "dispatcher_lua": lua,
                        "group": bind_group(lua),
                        "opts_lua": source[toks[args[2][0]].start:toks[args[2][1] - 1].end] if len(args) > 2 else None,
                        "is_switcher": direction is not None, "switcher_dir": direction,
                    }, i))
            i = close + 1
            continue
        i += 1


def collect(path, rows):
    source = path.read_text()
    toks = tokenize(source)
    ops = []
    scan(source, toks, 0, len(toks), {"mod": "SUPER"}, {}, {}, ops)
    for op, canonical, row, _ in ops:
        if op == "unbind":
            rows.pop(canonical, None)
        else:
            rows[canonical] = row


def qs_prefix():
    """The `qs -p … ipc call ` prefix binds.lua uses (read from its `local QS = "…"`)."""
    match = re.search(r'^local\s+QS\s*=\s*"([^"\n]*)"', (ROOT / "binds.lua").read_text(), re.M)
    if not match:
        raise ValueError("binds.lua has no QS prefix")
    return match[1]


def load_binds():
    rows = {}
    for name in ("core_binds.lua", "binds.lua"):
        collect(ROOT / name, rows)
    return list(rows.values())


if __name__ == "__main__":
    print(json.dumps([{"keys": b["keys"], "description": b["description"], "locked": b["locked"],
                       "group": b["group"]}
                      for b in load_binds()]))
