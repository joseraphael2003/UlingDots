#!/usr/bin/env python3
"""Tests for shell/qs/services/islandLayout.js: python3 scripts/test_island_layout.py"""
import itertools
import json
import unittest
from pathlib import Path

try:
    from PySide6.QtCore import QCoreApplication
    from PySide6.QtQml import QJSEngine
except ImportError:
    raise SystemExit("skipped: PySide6 is not installed")

app = QCoreApplication([])
engine = QJSEngine()
source = (Path(__file__).resolve().parent.parent / "shell/qs/services/islandLayout.js").read_text()
loaded = engine.evaluate(source.replace(".pragma library", "", 1), "islandLayout.js")
assert not loaded.isError(), loaded.toString()

METRICS = {"gap": 8, "statGap": 3, "divider": 1, "pad": 12, "tightPad": 10, "side": 12, "islandGap": 8, "slack": 16}
WIDTHS = {"launcher": [18], "workspaces": [72, 32], "activeApp": [220, 120, 72], "cpu": [88, 55], "gpu": [88, 55], "ram": [55],
          "network": [112], "aiUsage": [135, 87], "clock": [48], "date": [80, 52], "weather": [50], "wifi": [22],
          "bluetooth": [22], "volume": [22], "battery": [52], "tray": [22], "notifications": [36]}


def js(code):
    value = engine.evaluate(f"JSON.stringify({code})")
    assert not value.isError(), value.toString()
    return json.loads(value.toString())


def call(name, *args):
    return js(f"{name}({', '.join(json.dumps(a) for a in args)})")


def migrate(doc):
    return js(f"(() => {{ const d = {json.dumps(doc)}; const changed = migrate(d); return [changed, d]; }})()")


def fit(islands, screen, widths=WIDTHS, previous=None, reserve=0):
    return call("fit", islands, widths, screen, METRICS, previous, reserve)


def zone(islands, name):
    return [i["items"] for i in islands if i["zone"] == name]


DEFAULT = js("defaults()")


class Migration(unittest.TestCase):
    def test_real_settings_become_the_default(self):
        doc = {"version": 1, "widgets": {"leftIsland": {"enabled": True}, "statsIsland": {"enabled": True, "screen": "primary"},
               "leftSideOrder": "left-stats-ai", "rightIsland": {"enabled": True}, "dock": {"enabled": True}, "mediaPill": {"enabled": False}},
               "workspaces": {"enabled": True, "indicator": False}}
        changed, out = migrate(doc)
        self.assertTrue(changed)
        self.assertEqual(out, {"version": 1, "workspaces": {"enabled": True},
                               "widgets": {"dock": {"enabled": True}, "mediaPill": {"enabled": False}, "islands": DEFAULT}})
        self.assertEqual(migrate(out), [False, out])

    def test_every_order(self):
        items = {"left": ["launcher", "activeApp"], "stats": ["cpu", "gpu", "ram", "network"], "ai": ["aiUsage"]}
        for order in itertools.permutations(items):
            _, out = migrate({"widgets": {"leftSideOrder": "-".join(order)}})
            self.assertEqual(zone(out["widgets"]["islands"], "left"), [items[i] for i in order])

    def test_disabled_islands_screens_and_indicator(self):
        _, out = migrate({"widgets": {"statsIsland": {"enabled": False}, "centreIsland": {"screen": "HDMI-A-1"}, "leftIsland": {"screen": "both"}},
                          "workspaces": {"indicator": True}})
        islands = out["widgets"]["islands"]
        self.assertEqual(zone(islands, "left"), [["launcher", "workspaces", "activeApp"], ["aiUsage"]])
        self.assertEqual([i["screen"] for i in islands], ["both", "primary", "HDMI-A-1", "primary"])
        self.assertNotIn("workspaces", out)

    def test_new_list_wins_over_old_keys(self):
        own = [{"zone": "right", "screen": "both", "items": ["clock"]}]
        _, out = migrate({"widgets": {"islands": own, "leftIsland": {"enabled": True}}})
        self.assertEqual(out["widgets"], {"islands": own})

    def test_strange_documents(self):
        for doc in ({}, {"widgets": 5}, {"widgets": []}, {"workspaces": {"enabled": False}}, None, 3):
            self.assertEqual(migrate(doc), [False, doc])
        _, out = migrate({"widgets": {"leftIsland": 7, "leftSideOrder": 3}})
        self.assertEqual(out["widgets"]["islands"], DEFAULT)


class Validation(unittest.TestCase):
    def test_lists(self):
        one = lambda **k: [{"zone": "left", "screen": "primary", "items": ["clock"], **k}]
        singles = lambda name, items: [{"zone": name, "screen": "primary", "items": [i]} for i in items]
        for good in (DEFAULT, [], one(), one(screen="DP-1")):
            self.assertTrue(call("valid", good), good)
        for bad in (None, {}, [None], one(zone="top"), one(items=[]), one(items=["clock", "clock"]), one(items=["nope"]), one(screen="a b"),
                    one(screen="laptop"), one(extra=1), one() + one(), singles("left", ["cpu", "gpu", "ram", "clock", "date"]),
                    singles("centre", ["cpu", "gpu", "ram"]),
                    singles("left", ["cpu", "gpu", "ram", "tray"]) + singles("centre", ["clock"]) + singles("right", ["date", "wifi", "volume", "battery"])):
            self.assertFalse(call("valid", bad), bad)


class Fitting(unittest.TestCase):
    def test_dividers(self):
        r = fit(DEFAULT, 2560)["items"]
        self.assertEqual([k for k, v in r.items() if not v["divider"]],
                         ["launcher", "cpu", "aiUsage", "clock", "wifi", "bluetooth", "volume", "battery", "notifications"])

    def test_everything_fits_on_a_large_screen(self):
        r = fit(DEFAULT, 2560)
        self.assertEqual(r["overflow"], [])
        self.assertTrue(all(i["level"] == 0 for i in r["items"].values()))

    def test_common_widths(self):
        for screen in (1280, 1366, 1920, 2560):
            r = fit(DEFAULT, screen)
            shown, hidden = list(r["items"]), r["overflow"]
            self.assertEqual(sorted(shown + hidden), sorted(i for s in DEFAULT for i in s["items"]))
            self.assertIn("launcher", shown)
            widths = {z: [w["width"] for w, i in zip(r["islands"], DEFAULT) if i["zone"] == z and w["width"]] for z in ("left", "centre", "right")}
            total = lambda z: sum(widths[z]) + 8 * max(0, len(widths[z]) - 1)
            room = (screen - total("centre")) / 2 - 8 - 12
            self.assertLessEqual(total("left"), room)
            self.assertLessEqual(total("right"), room)

    def test_no_flicker_around_a_limit(self):
        limit = next(s for s in range(2560, 600, -1) if fit(DEFAULT, s)["items"]["activeApp"]["level"] > 0)
        small = fit(DEFAULT, limit)
        again = fit(DEFAULT, limit + 1, previous=small["state"])
        self.assertEqual(again["items"], small["items"])
        self.assertEqual(fit(DEFAULT, limit + 1, previous=again["state"])["items"], small["items"])
        self.assertEqual(fit(DEFAULT, limit + 40, previous=small["state"])["items"]["activeApp"]["level"], 0)

    def test_the_launcher_always_stays(self):
        items = js("ITEMS")
        for name in ("left", "centre", "right"):
            r = fit([{"zone": name, "screen": "primary", "items": items}], 400)
            self.assertIn("launcher", r["items"])
        crowded = [{"zone": "left", "screen": "primary", "items": ["launcher"]}, {"zone": "centre", "screen": "both", "items": items[1:]}]
        r = fit(crowded, 1280)
        self.assertLessEqual(r["islands"][1]["width"] / 2 + 8 + r["islands"][0]["width"] + 12, 640)

    def test_items_without_data(self):
        r = fit(DEFAULT, 1920, {**WIDTHS, "gpu": None, "battery": None, "aiUsage": None})
        self.assertEqual(r["overflow"], [])
        self.assertNotIn("gpu", r["items"])
        self.assertEqual(r["islands"][2]["width"], 0)
        self.assertTrue(r["items"]["tray"]["divider"])

    def test_without_a_centre_the_sides_share_the_width(self):
        sides = [i for i in DEFAULT if i["zone"] != "centre"]
        r = fit(sides, 1366)
        self.assertLessEqual(sum(i["width"] for i in r["islands"]) + 24, 1366 - 24)
        self.assertEqual(fit(sides, 1366)["items"]["activeApp"]["level"], 0)
        self.assertGreater(fit(DEFAULT, 1366)["items"]["activeApp"]["level"], 0)

    def test_segments(self):
        self.assertEqual(call("segments", ["clock", "wifi", "volume", "battery", "tray", "bluetooth"]),
                         [["clock"], ["wifi", "volume", "battery"], ["tray"], ["bluetooth"]])
        self.assertEqual(call("segments", ["wifi", "battery"]), [["wifi"], ["battery"]])


class Moves(unittest.TestCase):
    def go(self, change, start=DEFAULT):
        r = call("move", start, change)
        if not r["error"]:
            self.assertTrue(call("valid", r["islands"]), r)
        return r

    def test_items(self):
        go = lambda **c: self.go(c)["islands"]
        self.assertEqual(zone(go(item="ram", zone="left", at=1, index=0), "left")[1], ["ram", "cpu", "gpu", "network"])
        self.assertEqual(zone(go(item="cpu", zone="left", at=1, index=4), "left")[1], ["gpu", "ram", "network", "cpu"])
        self.assertEqual(go(item="cpu", zone="left", at=1, index=1), DEFAULT)
        self.assertEqual(zone(go(item="clock", zone="right", at=0, index=2), "right"), [["wifi", "bluetooth", "clock", "volume", "battery", "tray", "notifications"]])
        fresh = go(item="clock", zone="right", at=1, fresh=True)
        self.assertEqual(zone(fresh, "right")[1], ["clock"])
        self.assertEqual(fresh[-1]["screen"], "both")
        self.assertFalse(call("shown", go(item="weather"), "weather"))

    def test_an_emptied_island_goes(self):
        out = self.go({"item": "aiUsage", "zone": "left", "at": 0, "index": 2})["islands"]
        self.assertEqual(zone(out, "left"), [["launcher", "activeApp", "aiUsage"], ["cpu", "gpu", "ram", "network"]])

    def test_islands(self):
        out = self.go({"island": {"zone": "left", "at": 0}, "to": "left", "index": 3})["islands"]
        self.assertEqual([i[0] for i in zone(out, "left")], ["cpu", "aiUsage", "launcher"])
        out = self.go({"island": {"zone": "centre", "at": 0}, "to": "right", "index": 0})["islands"]
        self.assertEqual([i[0] for i in zone(out, "right")], ["clock", "wifi"])
        self.assertEqual(self.go({"island": {"zone": "right", "at": 0}, "screen": "DP-2"})["islands"][-1]["screen"], "DP-2")
        self.assertEqual(zone(self.go({"island": {"zone": "right", "at": 0}, "hide": True})["islands"], "right"), [])

    def test_limits_and_stale_targets(self):
        full = self.go({"item": "clock", "zone": "centre", "at": 1, "fresh": True})["islands"]
        for change, error in (({"item": "date", "zone": "centre", "at": 0, "fresh": True}, "zone"),
                              ({"item": "date", "zone": "left", "at": 9, "index": 0}, "gone"),
                              ({"item": "nope"}, "gone"), ({"island": {"zone": "left", "at": 7}, "hide": True}, "gone")):
            self.assertEqual(self.go(change, full), {"islands": full, "error": error})

    def test_show_again(self):
        show = lambda start, item: call("show", start, item)["islands"]
        self.assertEqual(zone(show(DEFAULT, "workspaces"), "left")[0], ["launcher", "workspaces", "activeApp"])
        self.assertEqual(show(DEFAULT, "clock"), DEFAULT)
        for item in js("ITEMS"):
            for start in (DEFAULT, []):
                without = call("move", start, {"item": item})["islands"]
                self.assertTrue(call("shown", show(without, item), item))
        full = [{"zone": "left", "screen": "primary", "items": [i]} for i in ("clock", "date", "wifi", "tray")]
        self.assertEqual(zone(show(full, "aiUsage"), "left")[3], ["tray", "aiUsage"])


unittest.main()
