#!/usr/bin/env python3
"""Pure-Python checks for the Settings backend (no Hyprland, no reloads, no real HOME).

Run: python3 scripts/test_desktop_settings.py
"""

import importlib.util
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

SCRIPTS = Path(__file__).resolve().parent
REPO = SCRIPTS.parent


def load(name, filename):
    spec = importlib.util.spec_from_file_location(name, SCRIPTS / filename)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


shortcuts = load("settings_shortcuts", "settings-shortcuts.py")
settings = load("desktop_settings", "desktop-settings.py")


def lua_syntax_ok(source):
    result = subprocess.run(["luac", "-p", "-"], input=source.encode(), capture_output=True)
    return result.returncode == 0, result.stderr.decode()


class Shortcuts(unittest.TestCase):
    def test_parse_and_lock(self):
        binds = shortcuts.load_binds()
        locked = sorted(b["keys"] for b in binds if b["locked"])
        self.assertEqual(locked, sorted(["Super_L", "Super_R", "SUPER + SHIFT + Escape",
                                         "SUPER + SHIFT + Return", "SUPER + comma"]))
        for bind in binds:
            if bind["is_switcher"]:
                self.assertIn(bind["switcher_dir"], ("next", "prev"))
            else:
                self.assertTrue(bind["dispatcher_lua"].startswith(("hl.dsp.", "function")), bind)
                self.assertNotRegex(bind["dispatcher_lua"].replace('"', ""), r"(?<![.\w])(app|qs|snip)\(")

    def test_canonical(self):
        c = shortcuts.canonical_key
        self.assertEqual(c("shift + SUPER + Enter"), c("SUPER+SHIFT+Return"))
        self.assertEqual(c("SUPER + PgUp"), c("super + prior"))
        self.assertNotEqual(c("Super_L"), c("Super_R"))
        self.assertEqual(c(""), "")


class Rendering(unittest.TestCase):
    def render(self, overrides):
        out = settings.render_shortcuts(overrides).decode()
        ok, err = lua_syntax_ok(out)
        self.assertTrue(ok, err + out)
        return out

    def test_rebind_unbind(self):
        out = self.render({"SUPER + B": "SUPER + CTRL + B", "SUPER + E": ""})
        self.assertIn('hl.unbind("SUPER + B")', out)
        self.assertIn('hl.bind("SUPER + CTRL + B", hl.dsp.exec_cmd("$HOME/.local/share/uling-dots/scripts/launch-default browser")', out)
        self.assertIn('hl.unbind("SUPER + E")', out)
        self.assertNotIn('hl.bind("SUPER + E"', out)

    def test_swap_unbinds_first(self):
        out = self.render({"SUPER + B": "SUPER + E", "SUPER + E": "SUPER + B"})
        lines = out.splitlines()
        last_unbind = max(i for i, l in enumerate(lines) if l.startswith("hl.unbind"))
        first_bind = min(i for i, l in enumerate(lines) if l.startswith("hl.bind"))
        self.assertLess(last_unbind, first_bind)

    def test_switcher_and_mouse(self):
        out = self.render({"ALT + Tab": "CTRL + Tab", "SUPER + mouse:272": "SUPER + F9"})
        self.assertIn('_sw_step("next", { "Control_L", "Control_R" })', out)
        self.assertIn('hl.bind("SUPER + F9", hl.dsp.window.drag())', out)

    def test_multiline_and_function(self):
        self.render({"SUPER + SHIFT + S": "SUPER + F10", "SUPER + SHIFT + P": "SUPER + F11",
                     "SUPER + Next": "SUPER + F12", "SUPER + 3": "SUPER + F8"})

    def test_rejections(self):
        for bad in ({"SUPER + B": "SUPER + E"}, {"SUPER + comma": "SUPER + F9"}, {"Super_L": ""},
                    {"SUPER + nope": "SUPER + F9"}, {"SUPER + B": "SUPER + ; rm"}, {"SUPER + B": "SUPER + Return"}):
            with self.assertRaises(ValueError, msg=bad):
                settings.render_shortcuts(bad)
        self.assertEqual(settings.render_shortcuts({"SUPER + B": "super + b"}), b"")


class System(unittest.TestCase):
    def test_layouts_and_device_suffixes(self):
        out = settings.render_input({
            "kbLayouts": [{"layout": "ph", "variant": ""}, {"layout": "us", "variant": "intl"}],
            "kbSwitch": "none", "devices": {"some-mouse": {"sensitivity": 0.3}}}).decode()
        self.assertTrue(lua_syntax_ok(out)[0], out)
        self.assertIn('kb_layout = "ph,us", kb_variant = ",intl"', out)
        self.assertNotIn("kb_options", out)
        for name in ("some-mouse", "some-mouse-1", "some-mouse-4"):
            self.assertIn(f'hl.device({{ name = "{name}", sensitivity = 0.3 }})', out)

    def test_monitor_rejections(self):
        both = ["HDMI-A-1", "eDP-1"]
        off = {"eDP-1": {"disabled": True, "scale": 1.25}}
        settings.check_displays(off, "HDMI-A-1", both)
        settings.check_displays(off, "HDMI-A-1", ["eDP-1"])  # undocked: the guard keeps it on
        out = settings.render_monitors(off).decode()
        self.assertIn('keep_off({ "eDP-1" })', out)
        self.assertNotIn("disabled", out)
        for monitors, primary, connected in (
                ({"HDMI-A-1": {"disabled": True}, **off}, "", both),             # no screen left
                (off, "eDP-1", both),                                            # primary is off
                ({"HDMI-A-1": {"mirror": "eDP-1"}, **off}, "", both),            # mirrors a screen that is off
                ({"eDP-1": {"mirror": "DP-9"}}, "", both)):                      # mirrors nothing
            with self.assertRaises(ValueError, msg=monitors):
                settings.check_displays(monitors, primary, connected)
        for bad in ({"mode": "huge"}, {"position": "left"}, {"transform": 9}, {"mirror": "eDP-1"}):
            with self.assertRaises(ValueError, msg=bad):
                settings.render_monitors({"eDP-1": bad})

    def test_split_idle_listeners(self):
        def timers(data):
            conf = settings.idle_config(data)[0].decode()
            blocks = [b for b in settings.IDLE_LISTENER.findall(conf) if "brightnessctl -s" in b]
            return [(settings.IDLE_TIMEOUT.search(b)[2], "! grep" in b, "condition_cmd" in b) for b in blocks]
        self.assertEqual(timers({"dim": 3}), [("180", False, False)])
        self.assertEqual(timers({"dim": 3, "dimBattery": 1}), [("180", True, True), ("60", False, True)])
        self.assertEqual(timers({"dim": 0, "dimBattery": 1}), [("60", False, True)])


class Sections(unittest.TestCase):
    def test_roundtrip_and_legacy(self):
        legacy = b'hl.config({ input = { repeat_rate = 30 } })\nhl.monitor({ output = "eDP-1", scale = 1.5 })\n'
        sections = settings.parse_sections(legacy)
        self.assertIn(b"repeat_rate", sections["input"])
        self.assertIn(b"hl.monitor", sections["monitors"])
        sections["shortcuts"] = b'hl.unbind("SUPER + B")'
        sections["appearance"] = b"hl.config({})"
        again = settings.parse_sections(settings.render_sections(sections))
        self.assertEqual(again, {k: v.strip() for k, v in sections.items()})
        self.assertEqual(settings.render_sections(settings.parse_sections(None)), b"\n")


class Generators(unittest.TestCase):
    def run_script(self, args, home):
        env = dict(os.environ, HOME=str(home))
        return subprocess.run([sys.executable, *args], capture_output=True, text=True, env=env)

    def test_look_override_leaves_repo_untouched(self):
        before = (REPO / "hypr" / "look.lua").read_bytes()
        tokens = (REPO / "shell" / "tokens.json").read_bytes()
        result = self.run_script([str(REPO / "hypr/scripts/gen-look.py"), "--accent-preset", "cyan",
                                  "--override-only", "--stdout"], REPO)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.count("rgba(00a7c7ff)"), 3)
        self.assertEqual(lua_syntax_ok(result.stdout)[0], True)
        self.assertEqual(before, (REPO / "hypr" / "look.lua").read_bytes())
        self.assertEqual(tokens, (REPO / "shell" / "tokens.json").read_bytes())

    def test_kde_scheme(self):
        with tempfile.TemporaryDirectory() as home:
            result = self.run_script([str(SCRIPTS / "gen-kde-colors.py"), "--no-apply", "--accent-preset", "rose"], home)
            self.assertEqual(result.returncode, 0, result.stderr)
            text = (Path(home) / ".local/share/color-schemes/UlingDots.colors").read_text()
            self.assertIn("ForegroundActive=217,38,98", text)
            self.assertIn("ForegroundNormal=255,255,255", text)

    @unittest.skipUnless((SCRIPTS / "gen-mpv-theme.py").exists(), "gen-mpv-theme.py is not exported")
    def test_mpv_missing_files_skipped(self):
        with tempfile.TemporaryDirectory() as home:
            result = self.run_script([str(SCRIPTS / "gen-mpv-theme.py"), "--accent-preset", "white", "--skip-missing"], home)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertNotEqual(self.run_script([str(SCRIPTS / "gen-mpv-theme.py")], home).returncode, 0)

    def test_look_override_never_touches_look_lua(self):
        before = (REPO / "hypr" / "look.lua").read_bytes()
        result = self.run_script([str(REPO / "hypr/scripts/gen-look.py"), "--accent-preset", "cyan", "--override-only"], REPO)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("rgba(00a7c7ff)", result.stdout)
        refused = self.run_script([str(REPO / "hypr/scripts/gen-look.py"), "--accent-preset", "cyan",
                                   "--override-only", "--output", str(REPO / "hypr/look.lua")], REPO)
        self.assertNotEqual(refused.returncode, 0)
        self.assertEqual(before, (REPO / "hypr" / "look.lua").read_bytes())

    @unittest.skipUnless((SCRIPTS / "gen-mpv-theme.py").exists(), "gen-mpv-theme.py is not exported")
    def test_mpv_preflight_leaves_existing_untouched(self):
        with tempfile.TemporaryDirectory() as home:
            opts = Path(home) / ".config/mpv/script-opts/modernz.conf"
            opts.parent.mkdir(parents=True, exist_ok=True)
            opts.write_text("seekbarfg_color=#2F6AFF\n")
            result = self.run_script([str(SCRIPTS / "gen-mpv-theme.py"), "--accent-preset", "cyan"], home)
            self.assertNotEqual(result.returncode, 0)
            self.assertEqual(opts.read_text(), "seekbarfg_color=#2F6AFF\n")

    def test_bars_lua_accent_helper(self):
        bars = (REPO / "hypr" / "bars.lua").read_text()
        self.assertTrue(lua_syntax_ok(bars)[0])
        with tempfile.TemporaryDirectory() as home:
            accent = Path(home) / ".config/uling-dots/hypr-accent.lua"
            accent.parent.mkdir(parents=True, exist_ok=True)
            accent.write_text('return "00a7c7"\n')
            lua_check = (
                'local fn = assert(load([[\n'
                'local function accent_hex()\n'
                '    local ok, hex = pcall(dofile, os.getenv("HOME") .. "/.config/uling-dots/hypr-accent.lua")\n'
                '    if ok and type(hex) == "string" and hex:match("^%x%x%x%x%x%x$") then return hex:lower() end\n'
                '    return "2f6aff"\n'
                'end\n'
                'return accent_hex()\n'
                ']]))\nprint(fn())\n'
            )
            res = subprocess.run(["lua", "-e", lua_check], env=dict(os.environ, HOME=home), capture_output=True, text=True)
            self.assertEqual(res.returncode, 0, res.stderr)
            self.assertEqual(res.stdout.strip(), "00a7c7")

    def test_appearance_rollback_and_pending_resolution(self):
        with tempfile.TemporaryDirectory() as home:
            home_p = Path(home)
            cfg = home_p / ".config/uling-dots"
            cfg.mkdir(parents=True, exist_ok=True)
            kdeglobals = home_p / ".config/kdeglobals"
            kdeglobals.write_text("[General]\nColorScheme=UlingDots\n")
            colors = home_p / ".local/share/color-schemes/UlingDots.colors"
            colors.parent.mkdir(parents=True, exist_ok=True)
            colors.write_text("ORIGINAL_COLORS")
            colors.chmod(0o640)

            orig_home = Path.home()
            orig_session = os.environ.get("ULING_DOTS_SESSION")
            orig_config, orig_overrides, orig_accent, orig_pending = (
                settings.CONFIG, settings.OVERRIDES, settings.ACCENT_FILE, settings.PENDING
            )
            orig_apply_sections = settings.apply_sections
            orig_regen = settings.regenerate_accent
            orig_reload = settings.reload_compositor
            orig_apply_kde = settings.apply_kde_scheme
            orig_finish = settings.finish_preview
            calls = []
            try:
                os.environ["HOME"] = home
                os.environ["ULING_DOTS_SESSION"] = "1"
                settings.CONFIG = cfg
                settings.OVERRIDES = cfg / "hypr-settings.lua"
                settings.ACCENT_FILE = cfg / "hypr-accent.lua"
                settings.PENDING = cfg / ".display-trial.json"
                settings.OVERRIDES.write_text("-- uling-dots-section: input\nhl.config({})\n")
                settings.PENDING.write_text(json.dumps({"ticket": "t1", "backup": None, "deadline": 0}))

                def fake_finish(ticket, keep):
                    calls.append(("finish_preview", ticket, keep))
                    settings.PENDING.unlink(missing_ok=True)
                    return {}

                def fake_apply_sections(updates, *, preview=False, accent_file=settings._KEEP):
                    settings.resolve_pending_preview()
                    if accent_file is not settings._KEEP:
                        settings.replace(settings.ACCENT_FILE, accent_file)
                    settings.replace(settings.OVERRIDES, b"-- new\n")
                    return {"ticket": "", "deadline": 0}

                def fake_regen(preset_id):
                    colors.write_text("MUTATED_COLORS")
                    raise RuntimeError("kde failed")

                settings.finish_preview = fake_finish
                settings.apply_sections = fake_apply_sections
                settings.regenerate_accent = fake_regen
                settings.reload_compositor = lambda: calls.append(("reload",))
                settings.apply_kde_scheme = lambda name: calls.append(("kde", name))

                with self.assertRaises(RuntimeError):
                    settings.apply_appearance({"accent": "cyan"})

                self.assertEqual(calls[0], ("finish_preview", "t1", False))
                self.assertIn(("reload",), calls)
                self.assertIn(("kde", "UlingDots"), calls)
                self.assertEqual(settings.OVERRIDES.read_text(), "-- uling-dots-section: input\nhl.config({})\n")
                self.assertFalse(settings.ACCENT_FILE.exists())
                self.assertEqual(colors.read_text(), "ORIGINAL_COLORS")
                self.assertEqual(colors.stat().st_mode & 0o777, 0o640)
            finally:
                os.environ["HOME"] = str(orig_home)
                if orig_session is None:
                    os.environ.pop("ULING_DOTS_SESSION", None)
                else:
                    os.environ["ULING_DOTS_SESSION"] = orig_session
                settings.CONFIG, settings.OVERRIDES, settings.ACCENT_FILE, settings.PENDING = (
                    orig_config, orig_overrides, orig_accent, orig_pending
                )
                settings.apply_sections = orig_apply_sections
                settings.regenerate_accent = orig_regen
                settings.reload_compositor = orig_reload
                settings.apply_kde_scheme = orig_apply_kde
                settings.finish_preview = orig_finish


if __name__ == "__main__":
    unittest.main()
