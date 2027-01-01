#!/usr/bin/env python3
"""Pure-Python checks for the Settings backend (no Hyprland, no reloads, no real HOME).

Run: python3 scripts/test_desktop_settings.py
"""

import hashlib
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
theme = load("theme_module", "theme.py")


def lua_syntax_ok(source):
    result = subprocess.run(["luac", "-p", "-"], input=source.encode(), capture_output=True)
    return result.returncode == 0, result.stderr.decode()


def sha256(data):
    return hashlib.sha256(data).hexdigest()


class Shortcuts(unittest.TestCase):
    def test_parse_and_lock(self):
        binds = shortcuts.load_binds()
        locked = sorted(b["keys"] for b in binds if b["locked"])
        self.assertEqual(locked, sorted(["Super_L", "Super_R", "SUPER + SHIFT + Escape",
                                         "SUPER + SHIFT + Return", "SUPER + comma"]))
        for bind in binds:
            self.assertIn(bind["group"], ("", "workspaces"))
            if bind["is_switcher"]:
                self.assertIn(bind["switcher_dir"], ("next", "prev"))
            else:
                self.assertTrue(bind["dispatcher_lua"].startswith(("hl.dsp.", "function")), bind)
                self.assertNotRegex(bind["dispatcher_lua"].replace('"', ""), r"(?<![.\w])(app|qs|snip)\(")
        group = [b["keys"] for b in binds if b["group"] == "workspaces"]
        self.assertEqual(len(group), 22)
        for keys in ("SUPER + 1", "SUPER + 0", "SUPER + SHIFT + 1", "SUPER + mouse_down", "SUPER + mouse_up"):
            self.assertIn(keys, group)

    def test_canonical(self):
        c = shortcuts.canonical_key
        self.assertEqual(c("shift + SUPER + Enter"), c("SUPER+SHIFT+Return"))
        self.assertEqual(c("SUPER + PgUp"), c("super + prior"))
        self.assertNotEqual(c("Super_L"), c("Super_R"))
        self.assertEqual(c(""), "")


class Rendering(unittest.TestCase):
    def render(self, overrides, workspaces=None):
        sections = settings.shortcut_sections({"overrides": overrides,
                                               "workspaces": workspaces or {"enabled": True, "rules": []}})
        for name in ("shortcuts", "workspaces"):
            out = sections[name].decode()
            ok, err = lua_syntax_ok(out)
            self.assertTrue(ok, err + out)
        return sections["shortcuts"].decode()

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
                self.render(bad)
        self.assertEqual(settings.render_shortcuts({"SUPER + B": "super + b"}), b"")

    def test_workspaces_off_frees_group_and_rebinds(self):
        payload = {"overrides": {"SUPER + 1": "SUPER + F1", "SUPER + B": "SUPER + 3"},
                   "workspaces": {"enabled": False,
                                  "rules": [{"app": "org.foo", "workspace": 3, "follow": True}]}}
        sections = settings.shortcut_sections(payload)
        out, workspaces_out = sections["shortcuts"].decode(), sections["workspaces"].decode()
        self.assertTrue(lua_syntax_ok(out)[0], out)
        self.assertTrue(lua_syntax_ok(workspaces_out)[0], workspaces_out)
        group = [b["keys"] for b in shortcuts.load_binds() if b["group"] == "workspaces"]
        for keys in group:
            self.assertIn(f'hl.unbind("{keys}")', out)
        self.assertNotIn('hl.bind("SUPER + F1"', out)
        self.assertIn('hl.bind("SUPER + 3", hl.dsp.exec_cmd("$HOME/.local/share/uling-dots/scripts/launch-default browser")', out)
        self.assertLess(out.index('hl.unbind("SUPER + 3")'), out.index('hl.bind("SUPER + 3"'))
        last_unbind = max(i for i, line in enumerate(out.splitlines()) if line.startswith("hl.unbind"))
        first_bind = min(i for i, line in enumerate(out.splitlines()) if line.startswith("hl.bind"))
        self.assertLess(last_unbind, first_bind)
        self.assertIn('hl.gesture({ fingers = 3, direction = "horizontal", action = "unset" })', workspaces_out)
        self.assertIn('require("workspaces").configure({ enabled = false })', workspaces_out)
        self.assertNotIn("hl.window_rule", workspaces_out)

    def test_workspaces_on_conflict_names_both_actions(self):
        payload = {"overrides": {"SUPER + 1": "SUPER + F1", "SUPER + B": "SUPER + 3"},
                   "workspaces": {"enabled": True, "rules": []}}
        with self.assertRaises(ValueError) as caught:
            settings.shortcut_sections(payload)
        message = str(caught.exception)
        self.assertIn("Browser", message)
        self.assertIn("Workspace 3", message)
        self.assertEqual(settings.shortcut_sections({"overrides": {},
                                                     "workspaces": {"enabled": True, "rules": []}}),
                         {"shortcuts": b"", "workspaces": b""})
        # With workspaces on, the group rebind is active and can conflict with another action.
        payload = {"overrides": {"SUPER + 1": "SUPER + B"}, "workspaces": {"enabled": True, "rules": []}}
        with self.assertRaises(ValueError) as caught:
            settings.shortcut_sections(payload)
        self.assertIn("Workspace 1", str(caught.exception))
        self.assertIn("Browser", str(caught.exception))

    def test_workspace_rules_escaping_and_validation(self):
        class_name = 'org.foo[1]"x'
        self.assertEqual(settings.regex_escape_class(class_name), 'org\\.foo\\[1\\]\\"x')
        out = settings.render_workspaces({"enabled": True, "rules": [
            {"app": class_name, "workspace": 3, "follow": False},
            {"app": "mpv", "workspace": 10, "follow": True},
        ]}).decode()
        self.assertTrue(lua_syntax_ok(out)[0], out)
        expected_class = settings.lua_string('^org\\.foo\\[1\\]\\"x$')
        self.assertIn(f"class = {expected_class}", out)
        self.assertIn('name = "app-workspace-1"', out)
        self.assertIn('name = "app-workspace-2"', out)
        self.assertIn('workspace = "3 silent"', out)
        self.assertIn('workspace = "10"', out)
        self.assertIn('class = "^mpv$"', out)
        self.assertEqual(settings.render_workspaces({"enabled": True, "rules": []}), b"")
        bad_rules = [
            [{"app": "a", "workspace": 0, "follow": True}],
            [{"app": "a", "workspace": 11, "follow": True}],
            [{"app": "a", "follow": True}],
            [{"app": "", "workspace": 1, "follow": True}],
            [{"app": "a" * 129, "workspace": 1, "follow": True}],
            [{"app": "a\nb", "workspace": 1, "follow": True}],
            [{"app": "a\x7fb", "workspace": 1, "follow": True}],
            [{"app": "a", "workspace": 1, "follow": 1}],
            [{"app": "a", "workspace": 1, "follow": True, "extra": 1}],
            [{"app": "a", "workspace": 1, "follow": True}, {"app": "a", "workspace": 2, "follow": True}],
            [{"app": f"a{i}", "workspace": 1, "follow": True} for i in range(65)],
        ]
        for rules in bad_rules:
            with self.assertRaises(ValueError, msg=rules):
                settings.render_workspaces({"enabled": True, "rules": rules})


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

    def test_window_metrics(self):
        old = settings.checked
        try:
            replies = {
                "general:gaps_out": '{"option":"general:gaps_out","css":"42 12 12 12","set":true}',
                "plugin:hyprbars:bar_height": '{"option":"plugin:hyprbars:bar_height","int":34,"set":true}',
                "plugin:hyprbars:enabled": '{"option":"plugin:hyprbars:enabled","bool":true,"set":true}',
            }
            settings.checked = lambda args: replies[args[-1]]
            self.assertEqual(settings.window_metrics(),
                             {"gapsOut": {"top": 42, "right": 12, "bottom": 12, "left": 12}, "barHeight": 34})
            replies["plugin:hyprbars:enabled"] = '{"option":"plugin:hyprbars:enabled","bool":false,"set":true}'
            self.assertEqual(settings.window_metrics()["barHeight"], 0)
            replies["general:gaps_out"] = '{"option":"general:gaps_out","css":"8","set":true}'
            self.assertEqual(settings.window_metrics()["gapsOut"],
                             {"top": 8, "right": 8, "bottom": 8, "left": 8})
            def missing(args):
                if "plugin:hyprbars" in args[-1]:
                    raise RuntimeError("no such option")
                return '{"option":"general:gaps_out","css":"42 6 14 20","set":true}'
            settings.checked = missing
            self.assertEqual(settings.window_metrics(),
                             {"gapsOut": {"top": 42, "right": 6, "bottom": 14, "left": 20}, "barHeight": 0})
        finally:
            settings.checked = old


class Pointers(unittest.TestCase):
    def test_this_pc_real_devices_and_grouping(self):
        devices = [
            {"name": "linqx-2.4g-wireless-device-1", "baseName": "linqx-2.4g-wireless-device",
             "label": "LINQX 2.4 GHz Wireless Device", "mouse": True, "bus": "usb", "interface": "01"},
            {"name": "razer-razer-ornata-v3-2", "baseName": "razer-razer-ornata-v3",
             "label": "Razer Ornata V3", "mouse": True, "bus": "usb", "interface": "02",
             "usbInterface0Keyboard": True, "usbBootMouse": False},
            {"name": "razer-razer-ornata-v3-4", "baseName": "razer-razer-ornata-v3",
             "label": "Razer Ornata V3", "mouse": True, "bus": "usb", "interface": "03",
             "usbInterface0Keyboard": True, "usbBootMouse": False},
            {"name": "elan0415:00-04f3:3162-mouse", "baseName": "elan0415:00-04f3:3162-mouse",
             "label": "ELAN Mouse", "mouse": True, "bus": "i2c", "group": "elan"},
            {"name": "elan0415:00-04f3:3162-touchpad", "baseName": "elan0415:00-04f3:3162-touchpad",
             "label": "ELAN Touchpad", "touchpad": True, "bus": "i2c", "group": "elan"},
            {"name": "etps/2-elantech-touchpad", "baseName": "etps/2-elantech-touchpad",
             "label": "ETPS/2 Elantech Touchpad", "touchpad": True, "bus": "i8042"},
        ]
        self.assertEqual(settings.classify_pointers(devices), [
            {"name": "elan0415:00-04f3:3162-mouse", "label": "ELAN Mouse", "kind": "other"},
            {"name": "elan0415:00-04f3:3162-touchpad", "label": "ELAN Touchpad", "kind": "touchpad"},
            {"name": "etps/2-elantech-touchpad", "label": "ETPS/2 Elantech Touchpad", "kind": "other"},
            {"name": "linqx-2.4g-wireless-device", "label": "LINQX 2.4 GHz Wireless Device", "kind": "mouse"},
            {"name": "razer-razer-ornata-v3", "label": "Razer Ornata V3", "kind": "other"},
        ])

    def test_generic_usb_bluetooth_ps2_and_pointing_stick(self):
        def classify(name, **properties):
            return settings.classify_pointers([{"name": name, "baseName": name, **properties}])[0]["kind"]
        self.assertEqual(classify("plain-usb-mouse", mouse=True, bus="usb"), "mouse")
        self.assertEqual(classify("bluetooth-mouse", mouse=True, bus="bluetooth"), "mouse")
        self.assertEqual(classify("etps/2-touchpad", touchpad=True, bus="i8042"), "touchpad")
        self.assertEqual(classify("trackpoint", mouse=True, pointingstick=True, bus="i2c"), "mouse")
        self.assertEqual(settings.classify_pointers([{"name": "mx-master-3", "baseName": "mx-master-3",
                                                     "mouse": True, "bus": "bluetooth"}])[0]["label"],
                         "Mx Master 3")

    def test_adjusted_device_is_not_other(self):
        device = {"name": "razer-razer-ornata-v3-2", "baseName": "razer-razer-ornata-v3",
                  "mouse": True, "bus": "usb", "interface": "02",
                  "usbInterface0Keyboard": True, "usbBootMouse": False}
        result = settings.classify_pointers([device], {"razer-razer-ornata-v3": {"sensitivity": 0.2}})
        self.assertEqual(result[0]["kind"], "mouse")

    def test_udev_usb_interface_deduplication_uses_sysfs_protocol(self):
        with tempfile.TemporaryDirectory() as temporary:
            usb_device = Path(temporary) / "1-2"
            current = usb_device / "1-2:1.2"
            current.mkdir(parents=True)
            (current / "bInterfaceNumber").write_text("02")
            (current / "bInterfaceSubClass").write_text("01")
            (current / "bInterfaceProtocol").write_text("02")
            (current / "input" / "input0").mkdir(parents=True)
            interface0 = usb_device / "1-2:1.0"
            interface0.mkdir()
            (interface0 / "bInterfaceNumber").write_text("00")
            (interface0 / "bInterfaceSubClass").write_text("01")
            (interface0 / "bInterfaceProtocol").write_text("01")
            interface1 = usb_device / "1-2:1.1"
            interface1.mkdir()
            (interface1 / "bInterfaceNumber").write_text("01")
            (interface1 / "bInterfaceSubClass").write_text("01")
            (interface1 / "bInterfaceProtocol").write_text("01")
            self.assertEqual(settings.usb_interface_flags(current / "input" / "input0"), {
                "interface": "02", "usbInterface0Keyboard": True, "usbBootMouse": True,
            })
            self.assertEqual(settings.classify_pointers([{
                "name": "receiver-mouse", "baseName": "receiver-mouse",
                "mouse": True, "bus": "usb", **settings.usb_interface_flags(current / "input" / "input0"),
            }])[0]["kind"], "mouse")

    def test_raw_pointer_labels_keep_case_slashes_and_model_numbers(self):
        self.assertEqual(settings.clean_pointer_label("MX Master 3"), "MX Master 3")
        self.assertEqual(settings.clean_pointer_label("ETPS/2 Elantech Touchpad"), "ETPS/2 Elantech Touchpad")
        self.assertEqual(settings.clean_pointer_label("Razer Razer Ornata V3"), "Razer Ornata V3")
        self.assertEqual(settings.clean_pointer_label("LINQX 2.4G Wireless Device"), "LINQX 2.4 GHz Wireless Device")
        self.assertEqual(settings.clean_pointer_label("ELAN0415:00 04F3:3162 Touchpad"), "ELAN Touchpad")

    def test_pointer_action_skips_lock_and_pending_trial(self):
        old_active, old_pointer_results, old_lock = (
            settings.session_active, settings.pointer_results, settings.settings_lock)
        try:
            settings.session_active = lambda: True
            settings.pointer_results = lambda: {"pointers": []}
            settings.settings_lock = lambda: self.fail("pointers must not take the settings lock")
            self.assertEqual(settings.main("pointers", ""), {"pointers": []})
        finally:
            settings.session_active, settings.pointer_results, settings.settings_lock = (
                old_active, old_pointer_results, old_lock)


class Sections(unittest.TestCase):
    def test_roundtrip_and_legacy(self):
        legacy = b'hl.config({ input = { repeat_rate = 30 } })\nhl.monitor({ output = "eDP-1", scale = 1.5 })\n'
        sections = settings.parse_sections(legacy)
        self.assertIn(b"repeat_rate", sections["input"])
        self.assertIn(b"hl.monitor", sections["monitors"])
        sections["shortcuts"] = b'hl.unbind("SUPER + B")'
        sections["workspaces"] = b"hl.window_rule({})"
        sections["appearance"] = b"hl.config({})"
        again = settings.parse_sections(settings.render_sections(sections))
        self.assertEqual(again, {k: v.strip() for k, v in sections.items()})
        self.assertEqual(settings.render_sections(settings.parse_sections(None)), b"\n")


class Theme(unittest.TestCase):
    def setUp(self):
        self._home = tempfile.TemporaryDirectory()
        self._old_config = theme.CONFIG
        self._old_settings_config = settings.CONFIG
        theme.CONFIG = settings.CONFIG = Path(self._home.name) / ".config/uling-dots"

    def tearDown(self):
        theme.CONFIG = self._old_config
        settings.CONFIG = self._old_settings_config
        self._home.cleanup()

    def test_merge_order_and_fallbacks(self):
        base = theme.resolve({})
        light = theme.resolve({"appearance": {"scheme": "light", "surface": "glass", "typography": "synth",
                                              "accents": {"light": "teal"}},
                               "accessibility": {"contrast": True}})
        self.assertEqual(light["scheme"], "light")
        self.assertEqual(light["color"]["well"], "#E8E9EE")
        self.assertEqual(light["color"]["surface"], "rgba(245,246,248,0.80)")
        self.assertEqual(light["font"]["ui"]["family"], "Saira")
        self.assertEqual(light["color"]["accent"], "#0A7A70")
        self.assertEqual(light["blur"]["size"], 6)
        self.assertEqual(light["blur"]["brightness"], 1.0)
        self.assertEqual(light["hairline"]["rest"], "rgba(20,21,24,0.22)")
        self.assertEqual(light["color"]["textSecondary"], "#33353C")

        custom = {"version": 1, "name": "Own", "base": "paper",
                  "colors": {"surface": "#112233", "text": "#EEEEEE", "accent": "#123456"}}
        own = theme.resolve({"appearance": {"scheme": "light", "surface": "frosted", "typography": "atelier"}},
                            theme=custom)
        self.assertEqual(own["scheme"], "paper")
        self.assertEqual(own["color"]["surface"], "rgba(17,34,51,0.86)")
        self.assertEqual(own["color"]["text"], "#EEEEEE")
        self.assertEqual(own["color"]["accent"], "#123456")
        self.assertEqual(own["font"]["ui"]["family"], "Instrument Sans")

        fallback = theme.resolve({"appearance": {"scheme": "nope", "surface": "nope", "typography": ["nope"],
                                                 "accents": {"dark": "nope"}}})
        self.assertEqual(fallback["scheme"], "dark")
        self.assertEqual(fallback["color"]["accent"], base["color"]["accent"])
        self.assertEqual(fallback["font"]["ui"]["family"], base["font"]["ui"]["family"])
        self.assertEqual(fallback["color"]["surface"], base["color"]["surface"])

    def test_typography_sets_and_custom_families(self):
        expected = {
            "uling": ("Space Grotesk", "Space Grotesk", "Space Mono", "Uling Dots"),
            "synth": ("Saira", "Chakra Petch", "Sometype Mono", "Saira"),
            "atelier": ("Instrument Sans", "Instrument Serif", "Monaspace Xenon Var", "Instrument Sans"),
            "sculpted": ("Spline Sans", "Bricolage Grotesque", "Overpass Mono", "Bricolage Grotesque"),
        }
        for name, families in expected.items():
            tokens = theme.resolve({"appearance": {"typography": name}})
            actual = tuple(tokens["font"][role]["family"] for role in ("ui", "hero", "mono"))
            self.assertEqual(actual, families[:3], name)
            self.assertEqual(tokens["font"]["numeral"]["family"], families[3], name)

        custom = theme.resolve(
            {"appearance": {"typography": "synth",
                            "fonts": {"ui": "O'Brien", "hero": "bad\\nname", "mono": "Missing Font"}}},
            installed_families={"O'Brien"})
        self.assertEqual(custom["font"]["ui"]["family"], "O'Brien")
        self.assertEqual(custom["font"]["hero"]["family"], "Chakra Petch")
        self.assertEqual(custom["font"]["numeral"]["family"], "Saira")
        self.assertEqual(custom["font"]["mono"]["family"], "Sometype Mono")
        # Each role stands alone: own headings do not change the numbers, and the other way round.
        for role, other, kept in (("hero", "numeral", "Uling Dots"), ("numeral", "hero", "Space Grotesk")):
            font = theme.resolve({"appearance": {"fonts": {role: "O'Brien"}}}, installed_families={"O'Brien"})["font"]
            self.assertEqual((font[role]["family"], font[other]["family"]), ("O'Brien", kept))

    def test_legacy_typography_ids_use_default(self):
        for old in ("swiss", "industrial", "editorial"):
            look = settings.Look({"appearance": {"typography": old}})
            self.assertEqual(look.tokens["font"]["ui"]["family"], "Space Grotesk")
            self.assertEqual(look.tokens["font"]["mono"]["family"], "Space Mono")

    def test_bad_hex_and_legacy_accent(self):
        legacy = theme.resolve({"appearance": {"accent": "rose"}})
        self.assertEqual(legacy["color"]["accent"], "#D92662")
        self.assertEqual(legacy["accentPreset"]["id"], "rose")
        look = settings.Look({"appearance": {"accent": "rose"}})
        self.assertEqual(look.tokens["color"]["accent"], "#D92662")
        self.assertFalse(look.default)
        for bad in ({"appearance": {"accents": {"dark": "#12345"}}}, {"appearance": {"accent": "#12345"}},
                    {"appearance": {"accent": "nope"}}, {"appearance": {"style": "nope"}},
                    {"appearance": {"dim": "yes"}}):
            with self.assertRaises(ValueError, msg=bad):
                settings.Look(bad)

    def test_untouched_look_writes_nothing(self):
        look = settings.Look({})
        self.assertTrue(look.default)
        section, files = settings.look_files(look)
        self.assertEqual(section, b"")
        self.assertTrue(all(value is None for value in files.values()))
        changed = settings.Look({"appearance": {"scheme": "paper", "accents": {"paper": "ink"}},
                                 "windows": {"buttonStyle": "glyphs", "gaps": "tight"}})
        self.assertFalse(changed.default)
        section, files = settings.look_files(changed)
        self.assertTrue(lua_syntax_ok(section.decode())[0])
        self.assertTrue(lua_syntax_ok(files[settings.THEME_FILE].decode())[0])
        self.assertTrue(files[settings.THEME_FILE].startswith(b"return {"))
        self.assertIn(b"$accent", files[settings.LOCK_THEME])

    def test_gray_scheme_and_glass_lens(self):
        gray = settings.Look({"appearance": {"scheme": "gray"}})
        self.assertEqual(gray.tokens["color"]["well"], "#1E1E1E")
        self.assertEqual(gray.tokens["color"]["surface"], "rgba(46,46,46,0.92)")
        self.assertEqual(gray.tokens["color"]["surfaceShell"], "rgba(46,46,46,0.88)")
        self.assertEqual(gray.tokens["color"]["tile"], "#3B3B3B")
        self.assertEqual(gray.tokens["color"]["hover"], "#484848")
        self.assertEqual(gray.tokens["color"]["text"], "#F2F2F2")
        self.assertEqual(gray.tokens["color"]["textSecondary"], "#C8C8C8")
        self.assertEqual(gray.tokens["color"]["textMuted"], "#B6B6B6")
        self.assertEqual(gray.tokens["color"]["accent"], "#4DA3FF")
        self.assertEqual(gray.tokens["component"]["settings"]["sectionFill"], "#262626")
        self.assertEqual(gray.tokens["component"]["settings"]["sectionPanelFill"], "#353535")
        self.assertEqual(gray.tokens["color"]["warning"], theme.load_tokens()["schemes"]["slate"]["tokens"]["color"]["warning"])
        self.assertEqual(gray.tokens["component"]["sysMonitor"]["procFillColor"], "rgba(77,163,255,0.16)")
        self.assertEqual([theme.load_tokens()["schemes"][key]["name"] for key in ("dark", "slate", "gray", "light", "paper")],
                         ["Dark", "Slate", "Gray", "Light", "Paper"])

        for surface, pair in (("solid", (1, 1)), ("frosted", (0.8, 0.78)),
                              ("glass", (0.72, 0.7)), ("wallpaper", (0.94, 0.9))):
            alpha = theme.load_tokens()["surfaces"][surface]["alpha"]["gray"]
            self.assertEqual((alpha["surface"], alpha["shell"]), pair)

        glass = settings.Look({"appearance": {"scheme": "gray", "surface": "glass"}})
        expected_lens = theme.load_tokens()["surfaces"]["glass"]["lens"]
        self.assertEqual(glass.tokens["glass"], {"mode": "dark", "lens": expected_lens,
                                                 "fill": theme.load_tokens()["surfaces"]["glass"]["fill"]["gray"]})
        generated = settings.generated(settings.GEN_LOOK, "--bars", "--stdout",
                                        tokens=glass.generator_input()).decode()
        self.assertTrue(lua_syntax_ok(generated)[0])
        self.assertIn('glass = {', generated)
        self.assertIn("text_color = 0xc8c8c8ff", generated)
        self.assertIn("adaptive_color = 0x2e2e2eff", generated)
        plain = settings.Look({"appearance": {"scheme": "gray", "surface": "frosted"}})
        self.assertNotIn("glass", plain.tokens)
        self.assertNotIn("glass = {", settings.generated(settings.GEN_LOOK, "--bars", "--stdout",
                                                         tokens=plain.generator_input()).decode())
        self.assertIn(b"glass = {", settings.look_files(glass)[1][settings.THEME_FILE])
        self.assertIsNone(settings.look_files(settings.Look({}))[1][settings.THEME_FILE])

    def test_surface_blur_and_wallpaper_tint(self):
        expected = {
            "default": (7, 3, 0.85), "solid": (7, 3, 0.85), "frosted": (10, 3, 0.55),
            "glass": (6, 3, 0.5), "wallpaper": (10, 3, 0.85),
        }
        for surface, (size, passes, brightness) in expected.items():
            look = settings.Look({"appearance": {"scheme": "dark", "surface": surface}})
            blur = look.tokens["blur"]
            self.assertEqual((blur["size"], blur["passes"], blur["brightness"]), (size, passes, brightness), surface)
            out = settings.generated(settings.GEN_LOOK, "--override-only", "--stdout",
                                     tokens=look.generator_input()).decode()
            self.assertIn(f"size       = {size}", out)
            self.assertIn(f"passes     = {passes}", out)
            self.assertIn(f"brightness = {brightness}", out)
        plain = settings.Look({"appearance": {"scheme": "dark", "surface": "wallpaper"}})
        tinted = settings.Look({"appearance": {"scheme": "dark", "surface": "wallpaper"}, "tint": "#FF0000"})
        self.assertEqual(plain.tint, None)
        self.assertEqual(tinted.tint, "#FF0000")
        self.assertNotEqual(plain.tokens["color"]["surface"], tinted.tokens["color"]["surface"])
        self.assertEqual(settings.Look({"appearance": {"surface": "wallpaper"}, "tint": ""}).tint, None)
        for bad in ("red", "#12345", "#GGGGGG", 12):
            with self.assertRaises(ValueError, msg=bad):
                settings.Look({"appearance": {"surface": "wallpaper"}, "tint": bad})


MPV_INPUT = {
    ".config/mpv/script-opts/modernz.conf": "font=OldFont\nseekbarfg_color=#2F6AFF\n",
    ".config/mpv/mpv.conf": 'osd-font="Old"\nosd-color="#FFFFFF"\nosd-back-color="#E60D0D0F"\n',
    ".config/mpv/scripts/potmenu/theme.lua": '''return {
  panel = "#0d0d0f",
  panel_opacity = 0.9,
  rim = "#ffffff",
  rim_opacity = 0.09,
  rim_top_opacity = 0,
  hover = "24242a",
  hover_opacity = 1,
  sep = "ffffff",
  sep_opacity = 0.06,
  text = "f5f5f7",
  muted = "a1a1aa",
  accent = "2f6aff",
  font = "Space Grotesk",
  mono = "Space Mono",
  icon_font = "Material Symbols Rounded"
}
''',
}
MPV_DEFAULT_HASHES = {
    ".config/mpv/script-opts/modernz.conf": "95c979ca9a7e0a22a0919e022b73c8d40b70415a53e6ee17a87f5875d2ee4569",
    ".config/mpv/mpv.conf": "bc4ea69de59f6fc2618510a04b999d0f2e18ef36a7f5265d74033c4d4795c9bb",
    ".config/mpv/scripts/potmenu/theme.lua": "54c95b165b2a8088ca89d833b5f59207b7bfe07169e28561ac5153d24e41ab79",
}
KDE_DEFAULT_HASH = "e2b5548e22f012079563178a3464d110c1d64f6d738c00a7a5ce9e6fb18e27ee"


class Generators(unittest.TestCase):
    def run_script(self, args, home, input_text=None, env=None):
        full_env = dict(os.environ, HOME=str(home), **(env or {}))
        return subprocess.run([sys.executable, *args], input=input_text, capture_output=True, text=True, env=full_env)

    def write_mpv_fixture(self, home):
        for relative, content in MPV_INPUT.items():
            path = Path(home) / relative
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(content)

    def test_apostrophe_font_is_safe_in_generated_configs(self):
        resolved = theme.resolve({"appearance": {"typography": "atelier",
                                                  "fonts": {"ui": "O'Brien", "hero": "O'Brien", "numeral": "O'Brien",
                                                            "mono": "O'Brien"}}},
                                 installed_families={"O'Brien"})
        payload = json.dumps(resolved)
        with tempfile.TemporaryDirectory() as home:
            lua = self.run_script([str(REPO / "hypr/scripts/gen-look.py"), "--tokens", "-", "--override-only",
                                   "--stdout"], home, payload)
            self.assertEqual(lua.returncode, 0, lua.stderr)
            self.assertTrue(lua_syntax_ok(lua.stdout)[0], lua.stdout)
            self.assertIn("font_family         = \"O'Brien\"", lua.stdout)

            lock = self.run_script([str(REPO / "hypr/scripts/gen-look.py"), "--tokens", "-", "--lock", "--stdout"],
                                   home, payload)
            self.assertEqual(lock.returncode, 0, lock.stderr)
            self.assertIn("$fontUi = O'Brien", lock.stdout)
            self.assertIn("$numeralFont = O'Brien", lock.stdout)

            if (REPO / "scripts/gen-mpv-theme.py").exists():  # not in the public repo
                self.write_mpv_fixture(home)
                mpv = self.run_script([str(REPO / "scripts/gen-mpv-theme.py"), "--tokens", "-"],
                                      home, payload)
                self.assertEqual(mpv.returncode, 0, mpv.stderr)
                modernz = (Path(home) / ".config/mpv/script-opts/modernz.conf").read_text()
                self.assertIn("font=O'Brien\n", modernz)

    def test_look_default_and_override_light(self):
        look_lua = (REPO / "hypr" / "look.lua").read_bytes()
        tokens_file = (REPO / "shell" / "tokens.json").read_bytes()
        with tempfile.TemporaryDirectory() as home:
            result = self.run_script([str(REPO / "hypr/scripts/gen-look.py"), "--stdout"], home)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(result.stdout.encode(), look_lua)
            default_tokens = json.dumps(theme.resolve({}))
            result = self.run_script([str(REPO / "hypr/scripts/gen-look.py"), "--tokens", "-", "--stdout"],
                                     home, default_tokens)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(result.stdout.encode(), look_lua)

            data = {"appearance": {"scheme": "light", "accents": {"light": "teal"}, "style": "level",
                                   "dim": True, "typography": "atelier"},
                    "windows": {"titleBars": True, "barHeight": 38, "titleAlign": "left", "buttonSide": "left",
                                "buttonStyle": "glyphs", "rounding": 20, "border": 2, "accentBorder": True,
                                "gaps": "spacious"}}
            payload = json.dumps(settings.Look(data).generator_input())
            result = self.run_script([str(REPO / "hypr/scripts/gen-look.py"), "--tokens", "-",
                                      "--override-only", "--stdout"], home, payload)
            self.assertEqual(result.returncode, 0, result.stderr)
            out = result.stdout
            self.assertTrue(lua_syntax_ok(out)[0], out)
            self.assertIn("border_size = 2", out)
            self.assertIn("gaps_in     = 8", out)
            self.assertIn("gaps_out    = { top = 42, right = 20, bottom = 20, left = 20 }", out)
            self.assertIn('active_border   = "rgba(0a7a70ff)"', out)
            self.assertIn('border_locked_active   = "rgba(0a7a70ff)"', out)
            self.assertIn("rounding   = 20", out)
            self.assertIn("rounding            = 10", out)
            self.assertIn('font_family         = "Instrument Sans"', out)
            self.assertIn('color          = "rgba(14151824)"', out)
            self.assertIn('color_inactive = "rgba(14151816)"', out)
            self.assertIn("brightness = 1.0", out)
            self.assertIn("dim_special = 0.24", out)
            self.assertIn("dim_around  = 0.24", out)
            self.assertIn("dim_around = true", out)
            self.assertIn("popup-(ai-usage|calendar|clock|clipboard|dock-preview|media|menu|sysmonitor|tray|weather)", out)
            self.assertNotIn("widgets", out)
            self.assertNotIn("toasts", out)
            self.assertNotIn("osd", out)

            refused = self.run_script([str(REPO / "hypr/scripts/gen-look.py"), "--tokens", "-",
                                       "--override-only", "--output", str(REPO / "hypr/look.lua")], home, payload)
            self.assertNotEqual(refused.returncode, 0)
            self.assertEqual(look_lua, (REPO / "hypr" / "look.lua").read_bytes())
            self.assertEqual(tokens_file, (REPO / "shell" / "tokens.json").read_bytes())

    def test_bars_theme_and_lua_fallback(self):
        def capture(home, theme_text=None):
            lib = Path(home) / ".local/lib/uling-dots"
            lib.mkdir(parents=True, exist_ok=True)
            (lib / "hyprbars-test.so").write_bytes(b"")
            config = Path(home) / ".config/uling-dots"
            config.mkdir(parents=True, exist_ok=True)
            theme_path = config / "hypr-theme.lua"
            if theme_text is None:
                theme_path.unlink(missing_ok=True)
            else:
                theme_path.write_text(theme_text)
            harness = Path(home) / "harness.lua"
            harness.write_text(f'''local captured = {{ config = {{}}, buttons = {{}}, rules = {{}}, loaded = 0 }}
hl = {{
    version = function() return "test" end,
    plugin = {{ load = function() captured.loaded = captured.loaded + 1 end }},
    config = function(t) captured.config[#captured.config + 1] = t end,
    window_rule = function(r) captured.rules[#captured.rules + 1] = r end,
}}
hl.plugin.hyprbars = {{ add_button = function(b) captured.buttons[#captured.buttons + 1] = b end }}
package.path = {json.dumps(str(REPO / "hypr") + "/?.lua")} .. ";" .. package.path
dofile({json.dumps(str(REPO / "hypr/bars.lua"))})
local out = {{}}
local function emit(key, value) out[#out + 1] = key .. "\\t" .. tostring(value) end
emit("loaded", captured.loaded)
emit("config", #captured.config)
local hb = captured.config[1] and captured.config[1].plugin.hyprbars or {{}}
for _, key in ipairs({{"bar_height", "bar_color", "col.text", "bar_text_font", "bar_text_size",
        "bar_text_align", "bar_padding", "bar_button_padding", "inactive_button_color",
        "bar_buttons_alignment", "button_style"}}) do
    emit(key, hb[key])
end
emit("buttons", #captured.buttons)
for i, b in ipairs(captured.buttons) do
    emit("b" .. i .. ".bg", b.bg_color)
    emit("b" .. i .. ".fg", b.fg_color)
    emit("b" .. i .. ".size", b.size)
    emit("b" .. i .. ".icon", b.icon)
    emit("b" .. i .. ".action", b.action)
end
emit("rules", #captured.rules)
for i, r in ipairs(captured.rules) do
    emit("r" .. i .. ".name", r.name)
    emit("r" .. i .. ".class", r.match and r.match.class)
    emit("r" .. i .. ".nobar", r["hyprbars:no_bar"])
end
print(table.concat(out, "\\n"))
''')
            result = subprocess.run(["lua", str(harness)], capture_output=True, text=True,
                                    env=dict(os.environ, HOME=str(home)))
            self.assertEqual(result.returncode, 0, result.stderr)
            return dict(line.split("\t", 1) for line in result.stdout.splitlines())

        with tempfile.TemporaryDirectory() as home:
            default_bars = {
                "loaded": "1", "config": "1", "bar_height": "30", "bar_color": "rgb(0d0d0f)",
                "col.text": "rgb(a1a1aa)", "bar_text_font": "Space Grotesk", "bar_text_size": "10",
                "bar_text_align": "center", "bar_padding": "12", "bar_button_padding": "10",
                "inactive_button_color": "rgb(6e6e76)", "bar_buttons_alignment": "right", "button_style": "true",
                "buttons": "3", "b1.bg": "rgb(ff3b30)", "b2.bg": "rgb(2f6aff)", "b3.bg": "rgb(ffb000)",
                "b1.fg": "rgb(f5f5f7)", "b1.size": "12", "b1.icon": "", "rules": "1",
                "r1.name": "no-hyprbars-csd-apps",
            }
            rows = capture(home)
            for key, value in default_bars.items():
                self.assertEqual(rows.get(key), value, key)
            rows = capture(home, 'return { enabled = "no" }\n')
            for key, value in default_bars.items():
                self.assertEqual(rows.get(key), value, key)

            def generated(data):
                payload = json.dumps(settings.Look(data).generator_input())
                result = self.run_script([str(REPO / "hypr/scripts/gen-look.py"), "--tokens", "-",
                                          "--bars", "--stdout"], home, payload)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertTrue(lua_syntax_ok(result.stdout)[0], result.stdout)
                return result.stdout

            glyphs = generated({"appearance": {"scheme": "dark", "accents": {"dark": "#F0A500"}, "typography": "synth"},
                                "windows": {"barHeight": 34, "titleAlign": "left", "buttonSide": "left",
                                            "buttonStyle": "glyphs"}})
            rows = capture(home, glyphs)
            self.assertEqual(rows["bar_height"], "34")
            self.assertEqual(rows["bar_text_align"], "left")
            self.assertEqual(rows["bar_text_font"], "Saira")
            self.assertEqual(rows["bar_buttons_alignment"], "left")
            self.assertEqual(rows["buttons"], "3")
            self.assertEqual((rows["b1.icon"], rows["b2.icon"], rows["b3.icon"]), ("×", "+", "−"))
            self.assertEqual((rows["b1.size"], rows["b2.size"], rows["b3.size"]), ("18", "18", "18"))
            # The amber custom accent collides with the warning hue, so maximize uses the text colour.
            self.assertEqual(rows["b2.bg"], "rgb(f5f5f7)")
            self.assertEqual(rows["b1.bg"], "rgb(ff3b30)")
            self.assertEqual(rows["b3.bg"], "rgb(ffb000)")

            mono = generated({"appearance": {"scheme": "dark"}, "windows": {"buttonStyle": "mono"}})
            rows = capture(home, mono)
            self.assertEqual(rows["buttons"], "3")
            for i in (1, 2, 3):
                self.assertEqual(rows[f"b{i}.bg"], "rgb(6e6e76)")
                self.assertEqual(rows[f"b{i}.icon"], "")

            hidden = generated({"appearance": {"scheme": "dark"}, "windows": {"buttonSide": "hidden"}})
            rows = capture(home, hidden)
            self.assertEqual(rows["buttons"], "0")
            self.assertEqual(rows["rules"], "1")

            off = generated({"appearance": {"scheme": "dark"}, "windows": {"titleBars": False}})
            rows = capture(home, off)
            self.assertEqual(rows["buttons"], "0")
            self.assertEqual(rows["rules"], "2")
            self.assertTrue(any(rows.get(f"r{i}.name") == "no-hyprbars-all-windows"
                                and rows.get(f"r{i}.class") == ".*" and rows.get(f"r{i}.nobar") == "true"
                                for i in (1, 2)))

    def test_kde_scheme_default_and_light(self):
        tokens_file = (REPO / "shell" / "tokens.json").read_bytes()
        with tempfile.TemporaryDirectory() as home:
            result = self.run_script([str(SCRIPTS / "gen-kde-colors.py"), "--stdout"], home)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(sha256(result.stdout.encode()), KDE_DEFAULT_HASH)
            self.assertFalse((Path(home) / ".local").exists())
            self.assertEqual(tokens_file, (REPO / "shell" / "tokens.json").read_bytes())
            written = self.run_script([str(SCRIPTS / "gen-kde-colors.py"), "--no-apply"], home)
            self.assertEqual(written.returncode, 0, written.stderr)
            out = Path(home) / ".local/share/color-schemes/UlingDots.colors"
            self.assertEqual(out.read_text(), result.stdout)

            light = theme.resolve({"appearance": {"scheme": "light", "accents": {"light": "blue"}}})
            result = self.run_script([str(SCRIPTS / "gen-kde-colors.py"), "--tokens", "-", "--stdout"],
                                     home, json.dumps(light))
            self.assertEqual(result.returncode, 0, result.stderr)
            text = result.stdout

            def group(name):
                block = text.split(f"[{name}]\n", 1)[1].split("\n\n", 1)[0]
                return dict(line.split("=", 1) for line in block.splitlines())

            def rgb_ints(value):
                return [int(part) for part in value.split(",")]

            window, view = group("Colors:Window"), group("Colors:View")
            self.assertGreater(sum(rgb_ints(view["BackgroundNormal"])), sum(rgb_ints(window["BackgroundNormal"])))
            selection = group("Colors:Selection")
            self.assertEqual(selection["ForegroundNormal"], selection["ForegroundActive"])
            on_accent = ",".join(str(v) for v in rgb_ints(selection["ForegroundNormal"]))
            for key in ("ForegroundActive", "ForegroundLink", "ForegroundNegative", "ForegroundNeutral", "ForegroundPositive"):
                self.assertEqual(selection[key], on_accent)
            color = light["color"]
            for name, token in (("ForegroundNegative", "errorText"), ("ForegroundNeutral", "warningText"),
                                ("ForegroundPositive", "successText"), ("ForegroundLink", "accentText")):
                expected = ",".join(str(theme.byte(v)) for v in theme.rgb(color[token]))
                self.assertEqual(window[name], expected, name)
            self.assertNotIn("Color=56,56,56", text)
            self.assertNotIn("BackgroundNormal=27,27,31", text)
            self.assertNotIn("ForegroundNormal=255,255,255\nForegroundInactive=161,161,170", text)

            bad = dict(light)
            bad["color"] = dict(light["color"], accent="#12345")
            refused = self.run_script([str(SCRIPTS / "gen-kde-colors.py"), "--tokens", "-", "--stdout"],
                                      home, json.dumps(bad))
            self.assertNotEqual(refused.returncode, 0)
            self.assertEqual(refused.stdout, "")

    @unittest.skipUnless((REPO / "scripts/gen-mpv-theme.py").exists(), "not in the public repo")
    def test_mpv_defaults_and_accent_only(self):
        with tempfile.TemporaryDirectory() as home:
            self.write_mpv_fixture(home)
            result = self.run_script([str(SCRIPTS / "gen-mpv-theme.py")], home)
            self.assertEqual(result.returncode, 0, result.stderr)
            for relative, digest in MPV_DEFAULT_HASHES.items():
                data = (Path(home) / relative).read_bytes()
                self.assertEqual(sha256(data), digest, relative)
            self.write_mpv_fixture(home)
            light = theme.resolve({"appearance": {"scheme": "light", "accents": {"light": "blue"},
                                                  "typography": "synth"}})
            result = self.run_script([str(SCRIPTS / "gen-mpv-theme.py"), "--tokens", "-"],
                                     home, json.dumps(light))
            self.assertEqual(result.returncode, 0, result.stderr)
            modernz = (Path(home) / ".config/mpv/script-opts/modernz.conf").read_text()
            self.assertIn("font=Saira", modernz)
            self.assertIn("seekbarfg_color=#1D56E8", modernz)
            self.assertIn("osc_color=#0D0D0F", modernz)
            self.assertIn("window_title_color=#F5F5F7", modernz)
            menu = (Path(home) / ".config/mpv/scripts/potmenu/theme.lua").read_text()
            self.assertIn('panel = "0d0d0f"', menu)
            self.assertIn('accent = "1d56e8"', menu)
            self.assertIn('font = "Saira"', menu)
            self.assertIn('mono = "Sometype Mono"', menu)

    @unittest.skipUnless((REPO / "scripts/gen-mpv-theme.py").exists(), "not in the public repo")
    def test_mpv_missing_files_skipped(self):
        light = json.dumps(theme.resolve({"appearance": {"scheme": "light"}}))
        with tempfile.TemporaryDirectory() as home:
            result = self.run_script([str(SCRIPTS / "gen-mpv-theme.py"), "--tokens", "-", "--skip-missing"],
                                     home, light)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertFalse((Path(home) / ".config/mpv").exists())
            self.assertNotEqual(self.run_script([str(SCRIPTS / "gen-mpv-theme.py"), "--tokens", "-"],
                                                home, light).returncode, 0)

    def test_mpv_preflight_leaves_existing_untouched(self):
        light = json.dumps(theme.resolve({"appearance": {"scheme": "light"}}))
        with tempfile.TemporaryDirectory() as home:
            opts = Path(home) / ".config/mpv/script-opts/modernz.conf"
            opts.parent.mkdir(parents=True, exist_ok=True)
            opts.write_text("font=OldFont\nseekbarfg_color=#2F6AFF\n")
            result = self.run_script([str(SCRIPTS / "gen-mpv-theme.py"), "--tokens", "-"], home, light)
            self.assertNotEqual(result.returncode, 0)
            self.assertEqual(opts.read_text(), "font=OldFont\nseekbarfg_color=#2F6AFF\n")
            self.assertFalse((Path(home) / ".config/mpv/mpv.conf").exists())

    def make_stubs(self, home, plasma_fail=False, gsettings_fail_once=False):
        bin_dir = Path(home) / "bin"
        bin_dir.mkdir(exist_ok=True)

        def stub(name, text):
            path = bin_dir / name
            path.write_text(text)
            path.chmod(0o755)

        stub("Hyprland", "#!/bin/sh\nprintf 'config ok\\n'\n")
        stub("hyprctl", "#!/bin/sh\nif [ \"$1\" = \"reload\" ]; then printf 'ok\\n' >> \"$HOME/hyprctl.log\"; printf 'ok\\n'; exit 0; fi\nexit 1\n")
        stub("plasma-apply-colorscheme", """#!/bin/sh
printf '%s\\n' "$1" >> "$HOME/plasma.log"
if [ "$1" = "UlingDots" ] && [ -n "$FAIL_PLASMA" ]; then
    exit 1
fi
mkdir -p "$HOME/.config"
printf '[General]\\nColorScheme=%s\\n' "$1" > "$HOME/.config/kdeglobals"
exit 0
""")
        stub("gsettings", """#!/bin/sh
case "$1" in
    list-schemas) printf 'org.gnome.desktop.interface\\n'; exit 0 ;;
    get)
        if [ -f "$HOME/gsettings-color-scheme" ]; then cat "$HOME/gsettings-color-scheme"; else printf "'prefer-dark'"; fi
        exit 0 ;;
    set)
        value=$(printf '%s' "$4" | tr -d "'")
        if [ "$3" = "color-scheme" ]; then
            printf '%s' "$value" > "$HOME/gsettings-color-scheme"
            if [ -n "$FAIL_GSETTINGS_ONCE" ] && [ "$value" = "prefer-light" ] && [ ! -f "$HOME/gsettings-failed-once" ]; then
                touch "$HOME/gsettings-failed-once"
                exit 1
            fi
        fi
        exit 0 ;;
esac
exit 1
""")
        env = {"PATH": str(bin_dir) + os.pathsep + os.environ.get("PATH", ""), "ULING_DOTS_SESSION": "1"}
        if plasma_fail:
            env["FAIL_PLASMA"] = "1"
        if gsettings_fail_once:
            env["FAIL_GSETTINGS_ONCE"] = "1"
        return env

    def prepare_look_home(self, home):
        home_p = Path(home)
        cfg = home_p / ".config/uling-dots"
        cfg.mkdir(parents=True, exist_ok=True)
        overrides = cfg / "hypr-settings.lua"
        overrides.write_text("-- uling-dots-section: input\nhl.config({ input = { repeat_rate = 30 } })\n")
        (cfg / "hypr-theme.lua").write_text("return { old = true }\n")
        (cfg / "hyprlock-theme.conf").write_text("$accent = rgba(1, 2, 3, 1.0)\n")
        (cfg / "hypr-accent.lua").write_text('return "00a7c7"\n')
        self.write_mpv_fixture(home)
        colors = home_p / ".local/share/color-schemes/UlingDots.colors"
        colors.parent.mkdir(parents=True, exist_ok=True)
        colors.write_text("ORIGINAL_COLORS")
        colors.chmod(0o640)
        (home_p / ".config/kdeglobals").write_text("[General]\nColorScheme=BreezeDark\n")
        return {
            overrides: overrides.read_bytes(),
            cfg / "hypr-theme.lua": (cfg / "hypr-theme.lua").read_bytes(),
            cfg / "hyprlock-theme.conf": (cfg / "hyprlock-theme.conf").read_bytes(),
            cfg / "hypr-accent.lua": (cfg / "hypr-accent.lua").read_bytes(),
            colors: b"ORIGINAL_COLORS",
            **{home_p / relative: content.encode() for relative, content in MPV_INPUT.items()},
        }

    def assert_look_restored(self, home, before):
        for path, content in before.items():
            self.assertEqual(path.read_bytes(), content, str(path))
        self.assertEqual((Path(home) / ".local/share/color-schemes/UlingDots.colors").stat().st_mode & 0o777, 0o640)
        self.assertEqual((Path(home) / ".config/kdeglobals").read_text(), "[General]\nColorScheme=BreezeDark\n")
        self.assertFalse((Path(home) / ".config/uling-dots/.look-state.json").exists())
        state = Path(home) / "gsettings-color-scheme"
        self.assertEqual(state.read_text() if state.exists() else "prefer-dark", "prefer-dark")

    def test_appearance_rollback_plasma_failure(self):
        with tempfile.TemporaryDirectory() as home:
            before = self.prepare_look_home(home)
            env = self.make_stubs(home, plasma_fail=True)
            payload = json.dumps({"appearance": {"scheme": "light", "accents": {"light": "blue"}},
                                  "windows": {}, "contrast": False})
            result = self.run_script([str(SCRIPTS / "desktop-settings.py"), "appearance", payload], home, env=env)
            self.assertNotEqual(result.returncode, 0)
            self.assertTrue(json.loads(result.stdout)["error"])
            self.assert_look_restored(home, before)
            log = (Path(home) / "plasma.log").read_text().splitlines()
            self.assertIn("UlingDots", log)
            self.assertIn("BreezeDark", log)

    def test_appearance_rollback_color_scheme_after_write(self):
        with tempfile.TemporaryDirectory() as home:
            before = self.prepare_look_home(home)
            env = self.make_stubs(home, gsettings_fail_once=True)
            payload = json.dumps({"appearance": {"scheme": "light", "accents": {"light": "blue"}},
                                  "windows": {}, "contrast": False})
            result = self.run_script([str(SCRIPTS / "desktop-settings.py"), "appearance", payload], home, env=env)
            self.assertNotEqual(result.returncode, 0)
            self.assertTrue(json.loads(result.stdout)["error"])
            self.assertTrue((Path(home) / "gsettings-failed-once").exists())
            self.assert_look_restored(home, before)

    def test_untouched_look_writes_nothing(self):
        with tempfile.TemporaryDirectory() as home:
            home_p = Path(home)
            cfg = home_p / ".config/uling-dots"
            cfg.mkdir(parents=True)
            (home_p / ".config/kdeglobals").write_text("[General]\nColorScheme=BreezeDark\n")
            env = self.make_stubs(home)
            result = self.run_script([str(SCRIPTS / "desktop-settings.py"), "appearance",
                                      json.dumps({"appearance": {}, "windows": {}, "contrast": False})], home, env=env)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            for name in ("hypr-theme.lua", "hyprlock-theme.conf", "hypr-accent.lua", "hypr-settings.lua",
                         ".look-state.json"):
                self.assertFalse((cfg / name).exists(), name)
            self.assertFalse((home_p / ".local/share/color-schemes/UlingDots.colors").exists())
            self.assertFalse((home_p / ".config/mpv").exists())
            self.assertFalse((home_p / "plasma.log").exists())
            self.assertFalse((home_p / "gsettings-color-scheme").exists())
            self.assertEqual((home_p / ".config/kdeglobals").read_text(), "[General]\nColorScheme=BreezeDark\n")

    def test_repeated_appearance_does_not_reload(self):
        with tempfile.TemporaryDirectory() as home:
            home_p = Path(home)
            cfg = home_p / ".config/uling-dots"
            cfg.mkdir(parents=True)
            (home_p / ".config/kdeglobals").write_text("[General]\nColorScheme=BreezeDark\n")
            env = self.make_stubs(home)
            payload = json.dumps({"appearance": {"scheme": "light", "accents": {"light": "blue"}, "surface": "frosted"},
                                  "windows": {"barHeight": 34, "gaps": "tight", "rounding": 10}, "contrast": False})
            first = self.run_script([str(SCRIPTS / "desktop-settings.py"), "appearance", payload], home, env=env)
            self.assertEqual(first.returncode, 0, first.stdout + first.stderr)
            self.assertEqual(len((home_p / "hyprctl.log").read_text().splitlines()), 1)
            second = self.run_script([str(SCRIPTS / "desktop-settings.py"), "appearance", payload], home, env=env)
            self.assertEqual(second.returncode, 0, second.stdout + second.stderr)
            self.assertEqual(len((home_p / "hyprctl.log").read_text().splitlines()), 1)


class ThemeFiles(unittest.TestCase):
    def run_theme(self, home, *args, input_text=None):
        env = dict(os.environ, HOME=str(home))
        return subprocess.run([sys.executable, str(SCRIPTS / "theme.py"), *args],
                              input=input_text, capture_output=True, text=True, env=env)

    def test_ids_clashes_overwrite_list_and_files(self):
        with tempfile.TemporaryDirectory() as home:
            base = {"version": 1, "name": "Café / 日本語", "base": "dark",
                    "colors": {"accent": "#2F6AFF", "text": "#F5F5F7"}}
            first = self.run_theme(home, "save", input_text=json.dumps(base))
            second = self.run_theme(home, "save", input_text=json.dumps(base))
            third = self.run_theme(home, "save", input_text=json.dumps(dict(base, name="日本語")))
            fourth = self.run_theme(home, "save", input_text=json.dumps(dict(base, name="日本語")))
            for result, expected in ((first, "cafe"), (second, "cafe-2"), (third, "theme"), (fourth, "theme-2")):
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                self.assertEqual(json.loads(result.stdout)["id"], expected)
            folder = Path(home) / ".config/uling-dots/themes"
            self.assertEqual(folder.stat().st_mode & 0o777, 0o700)
            for path in folder.iterdir():
                self.assertEqual(path.stat().st_mode & 0o777, 0o600, path.name)

            overwritten = self.run_theme(home, "save", "--id", "cafe",
                                         input_text=json.dumps(dict(base, name="Overwritten")))
            self.assertEqual(overwritten.returncode, 0, overwritten.stdout)
            self.assertEqual(json.loads(overwritten.stdout)["id"], "cafe")
            (folder / "broken.json").write_text("not json")
            (folder / "bad.json").write_text(json.dumps(dict(base, colors={"accent": "#12345"})))
            listed = self.run_theme(home, "list")
            self.assertEqual(listed.returncode, 0, listed.stderr)
            listing = json.loads(listed.stdout)
            self.assertEqual(listing["broken"], ["bad", "broken"])
            names = [entry["name"] for entry in listing["themes"]]
            self.assertEqual(names, sorted(names, key=str.casefold))
            self.assertIn({"id": "cafe", "name": "Overwritten", "base": "dark", "colors": base["colors"]},
                          listing["themes"])

            renamed = self.run_theme(home, "rename", "cafe", "Renamed")
            self.assertEqual(renamed.returncode, 0, renamed.stdout)
            self.assertEqual(json.loads(renamed.stdout)["id"], "cafe")
            self.assertEqual(json.loads(renamed.stdout)["name"], "Renamed")
            deleted = self.run_theme(home, "delete", "cafe-2")
            self.assertEqual(deleted.returncode, 0, deleted.stdout)
            self.assertFalse((folder / "cafe-2.json").exists())
            missing = self.run_theme(home, "delete", "cafe-2")
            self.assertNotEqual(missing.returncode, 0)
            self.assertIn("error", json.loads(missing.stdout))

            exported = self.run_theme(home, "export", "cafe", "-")
            self.assertEqual(exported.returncode, 0, exported.stderr)
            exported_theme = json.loads(exported.stdout)
            self.assertEqual(exported_theme["name"], "Renamed")
            destination = Path(home) / "share.json"
            self.assertEqual(self.run_theme(home, "export", "cafe", str(destination)).returncode, 0)
            refused = self.run_theme(home, "export", "cafe", str(destination))
            self.assertNotEqual(refused.returncode, 0)
            self.assertIn("error", json.loads(refused.stdout))
            forced = self.run_theme(home, "export", "cafe", str(destination), "--force")
            self.assertEqual(forced.returncode, 0, forced.stdout)
            self.assertEqual(json.loads(destination.read_text())["name"], "Renamed")

            victim = Path(home) / "victim.txt"
            victim.write_text("untouched")
            os.symlink(victim, folder / "evil.json")
            linked = self.run_theme(home, "save", "--id", "evil",
                                    input_text=json.dumps(dict(base, name="Linked")))
            self.assertEqual(linked.returncode, 0, linked.stdout)
            self.assertEqual(victim.read_text(), "untouched")
            self.assertFalse((folder / "evil.json").is_symlink())
            traversal = self.run_theme(home, "delete", "../victim")
            self.assertNotEqual(traversal.returncode, 0)
            self.assertIn("error", json.loads(traversal.stdout))
            self.assertTrue(victim.exists())

    def test_import_refusals_and_name_clash(self):
        with tempfile.TemporaryDirectory() as home:
            valid = {"version": 1, "name": "Mine", "base": "paper",
                     "colors": {"accent": "#1D56E8", "surface": "#F8F4EA"}}
            first = self.run_theme(home, "import", "-", input_text=json.dumps(valid))
            second = self.run_theme(home, "import", "-", input_text=json.dumps(valid))
            self.assertEqual(first.returncode, 0, first.stdout)
            self.assertEqual(json.loads(first.stdout)["id"], "mine")
            self.assertEqual(second.returncode, 0, second.stdout)
            self.assertEqual(json.loads(second.stdout)["id"], "mine-2")
            self.assertEqual(json.loads(second.stdout)["name"], "Mine 2")

            folder = Path(home) / ".config/uling-dots/themes"
            cases = {
                "unknown": json.dumps(dict(valid, extra=1)).encode(),
                "version": json.dumps(dict(valid, version=2)).encode(),
                "colour": json.dumps(dict(valid, colors={"accent": "#12345"})).encode(),
                "large": json.dumps(valid).encode() + b" " * 70000,
                "json": b"not json",
            }
            before = sorted(path.name for path in folder.iterdir())
            for name, content in cases.items():
                path = Path(home) / f"{name}.json"
                path.write_bytes(content)
                result = self.run_theme(home, "import", str(path))
                self.assertNotEqual(result.returncode, 0, name)
                self.assertIn("error", json.loads(result.stdout), name)
                self.assertEqual(sorted(path.name for path in folder.iterdir()), before, name)

            names = [entry["name"] for entry in json.loads(self.run_theme(home, "list").stdout)["themes"]]
            self.assertEqual(names, ["Mine", "Mine 2"])


if __name__ == "__main__":
    unittest.main()
