#!/usr/bin/env python3
"""Focused validation and detached-profile merge tests for settings-network."""
import importlib.util
import io
import json
import unittest
from contextlib import redirect_stdout
from pathlib import Path

import gi
gi.require_version("NM", "1.0")
from gi.repository import GLib, NM

SPEC = importlib.util.spec_from_file_location("settings_network", Path(__file__).with_name("settings-network.py"))
NETWORK = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(NETWORK)


def detached_wifi():
    connection = NM.SimpleConnection.new()
    general = NM.SettingConnection.new()
    general.set_property("id", "detached-test")
    general.set_property("uuid", "90b2de43-9c48-48bf-b47c-9fd4b7195021")
    general.set_property("type", "802-11-wireless")
    connection.add_setting(general)
    wireless = NM.SettingWireless.new()
    wireless.set_property("ssid", GLib.Bytes.new(b"detached"))
    connection.add_setting(wireless)
    security = NM.SettingWirelessSecurity.new()
    security.set_property("key-mgmt", "wpa-psk")
    security.set_property("psk", "detached-secret")
    security.set_property("psk-flags", NM.SettingSecretFlags.AGENT_OWNED)
    connection.add_setting(security)
    ipv4 = NM.SettingIP4Config.new()
    ipv4.set_property("method", "auto")
    connection.add_setting(ipv4)
    ipv6 = NM.SettingIP6Config.new()
    ipv6.set_property("method", "auto")
    connection.add_setting(ipv6)
    connection.verify()
    return connection


class NetworkDraftTests(unittest.TestCase):
    def test_bad_ip_prefix_and_dns_are_rejected(self):
        cases = [
            {"ipv4": {"method": "manual", "addresses": [{"address": "999.1.1.1", "prefix": 24}]}},
            {"ipv4": {"method": "manual", "addresses": [{"address": "192.0.2.4", "prefix": 33}]}},
            {"ipv4": {"method": "auto", "dns": ["not-an-ip"]}},
        ]
        for settings in cases:
            with self.subTest(settings=settings), self.assertRaises(ValueError):
                NETWORK.validate_draft(settings)

    def test_manual_ipv4_requires_address_and_applies_valid_address(self):
        with self.assertRaisesRegex(ValueError, "requires an address"):
            NETWORK.validate_draft({"ipv4": {"method": "manual", "addresses": []}})
        connection = detached_wifi()
        draft = NETWORK.validate_draft({"ipv4": {"method": "manual", "addresses": [{"address": "192.0.2.4", "prefix": 24}]}})
        NETWORK.merge_draft(connection, draft)
        setting = connection.get_setting_ip4_config()
        self.assertEqual(setting.get_method(), "manual")
        self.assertEqual(setting.get_num_addresses(), 1)
        self.assertEqual(setting.get_address(0).get_address(), "192.0.2.4")
        self.assertEqual(setting.get_address(0).get_prefix(), 24)

    def test_omitted_password_keeps_detached_profile_secret_and_flags(self):
        connection = detached_wifi()
        security = connection.get_setting_wireless_security()
        original_flags = security.get_psk_flags()
        draft = NETWORK.validate_draft({"general": {"priority": 7}})
        NETWORK.merge_draft(connection, draft)
        security = connection.get_setting_wireless_security()
        self.assertEqual(security.get_psk(), "detached-secret")
        self.assertEqual(security.get_psk_flags(), original_flags)

    def test_json_output_never_contains_secret(self):
        output = io.StringIO()
        with redirect_stdout(output):
            NETWORK._reply({"ticket": "safe", "password": "must-not-appear", "nested": {"psk": "also-secret"}})
        self.assertNotIn("must-not-appear", output.getvalue())
        self.assertNotIn("also-secret", output.getvalue())
        self.assertEqual(json.loads(output.getvalue()), {"ticket": "safe", "password": "<redacted>", "nested": {"psk": "<redacted>"}})


if __name__ == "__main__":
    unittest.main()
