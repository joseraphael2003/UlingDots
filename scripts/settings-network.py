#!/usr/bin/env python3
"""NetworkManager profile helper. Request JSON is read from stdin; replies go to stdout."""

import fcntl
import ipaddress
import json
import os
import re
import selectors
import signal
import socket
import subprocess
import sys
import time
import uuid as uuid_module
from contextlib import contextmanager
from pathlib import Path

CONFIG = Path.home() / ".config/uling-dots"
LOCK = CONFIG / ".network-trial.lock"
START_LOCK = CONFIG / ".network-trial-start.lock"
MARKER = CONFIG / ".network-trial.json"
SUPPORTED = {"802-11-wireless": "wifi", "802-3-ethernet": "ethernet"}
TRIAL_UNIT_PREFIX = "uling-dots-network-trial-"
ACTIVATION_SECONDS = 20
KEEP_SECONDS = 30
READY_TIMEOUT = 45
RESTORE_RETRY_SECONDS = 2
RESTORE_ACTIVATION_SECONDS = 60
KEEP_REQUEST_TIMEOUT = 20
UNIT_STOP_SECONDS = 120



class SafeError(ValueError):
    """An intentional error whose message is safe to return to the caller."""


class _RestoreComplete(Exception):
    """A working replacement or the original profile made further restore unnecessary."""


def _nm():
    import gi
    gi.require_version("NM", "1.0")
    from gi.repository import Gio, GLib, NM
    client = NM.Client.new(None)
    if client is None:
        raise RuntimeError("NetworkManager is unavailable.")
    return NM, Gio, GLib, client


def _is_secret_key(key):
    normalized = str(key).lower().replace("-", "_")
    return (normalized in {"password", "passwd", "psk", "secret", "secrets", "password_raw",
                           "private_key", "private_key_password", "phase2_private_key",
                           "phase2_private_key_password"}
            or normalized.endswith(("_password", "_psk", "_secret", "_secrets"))
            or re.fullmatch(r"wep_key\d+", normalized) is not None)


def _reply(value):
    def safe(item):
        if isinstance(item, dict):
            return {k: ("<redacted>" if _is_secret_key(k) else safe(v)) for k, v in item.items()}
        if isinstance(item, (list, tuple)):
            return [safe(v) for v in item]
        return item
    print(json.dumps(safe(value), separators=(",", ":")), flush=True)


def _error(message):
    _reply({"error": message})
    return 1


def _connection(client, profile_uuid):
    return next((item for item in client.get_connections() if item.get_uuid() == profile_uuid), None)


def _profile_kind(connection):
    setting = connection.get_setting_connection()
    return setting.get_connection_type() if setting else None


def _active(client, profile_uuid):
    return next((item for item in client.get_active_connections() if item.get_uuid() == profile_uuid), None)


def _activated(client, profile_uuid):
    from gi.repository import NM
    active = _active(client, profile_uuid)
    return active if active is not None and active.get_state() == NM.ActiveConnectionState.ACTIVATED else None


def _read_secret_values(value):
    if isinstance(value, dict):
        return any((_is_secret_key(key) and bool(secret)) or _read_secret_values(secret)
                   for key, secret in value.items())
    if isinstance(value, (list, tuple)):
        return any(_read_secret_values(item) for item in value)
    return False


def _variant_items(variant):
    items = {}
    for index in range(variant.n_children()):
        entry = variant.get_child_value(index)
        key = entry.get_child_value(0).unpack()
        value = entry.get_child_value(1)
        if value.get_type_string() == "v":
            value = value.get_variant()
        items[key] = value
    return items


def _get_secrets(remote, setting_name, limit=10):
    from gi.repository import Gio, GLib
    loop = GLib.MainLoop()
    cancellable = Gio.Cancellable()
    outcome = {}

    def done(obj, result, _data=None):
        try:
            outcome["variant"] = obj.get_secrets_finish(result)
        except Exception:
            outcome["error"] = True
        loop.quit()

    def expired():
        outcome["error"] = True
        outcome["expired"] = True
        cancellable.cancel()
        loop.quit()
        return GLib.SOURCE_REMOVE

    timeout_id = GLib.timeout_add_seconds(limit, expired)
    try:
        remote.get_secrets_async(setting_name, cancellable, done, None)
    except Exception:
        GLib.source_remove(timeout_id)
        raise
    loop.run()
    if not outcome.get("expired"):
        GLib.source_remove(timeout_id)
    if outcome.get("error") or outcome.get("variant") is None:
        raise RuntimeError("The secret request did not complete.")
    return outcome["variant"]


def _secret_setting_names(connection):
    names = []
    wireless_security = connection.get_setting_wireless_security()
    if wireless_security and (wireless_security.get_key_mgmt() or "") not in {"wpa-eap", "ieee8021x"}:
        names.append("802-11-wireless-security")
    if connection.get_setting_802_1x():
        names.append("802-1x")
    return names


def _has_readable_secret(remote):
    for name in _secret_setting_names(remote):
        try:
            variant = _get_secrets(remote, name, limit=3)
            if _read_secret_values(variant.unpack()):
                return True
        except Exception:
            pass
    return False


def _profile(client, connection):
    general = connection.get_setting_connection()
    kind = general.get_connection_type() if general else None
    if kind not in SUPPORTED:
        return None
    sec = connection.get_setting_wireless_security()
    wifi = connection.get_setting_wireless()
    security = "none"
    if kind == "802-11-wireless" and sec:
        key_mgmt = sec.get_key_mgmt() or ""
        security = ("enterprise" if key_mgmt in {"wpa-eap", "ieee8021x"}
                    else "sae" if key_mgmt == "sae"
                    else "wpa-psk" if key_mgmt == "wpa-psk"
                    else "wep" if key_mgmt == "none" else "enterprise")
    auth = connection.get_setting_802_1x()
    if auth and kind == "802-3-ethernet":
        security = "enterprise"

    def ipv(setting):
        if setting is None:
            return {"method": "auto", "addresses": [], "gateway": "", "dns": [], "routes": []}
        addresses = [{"address": setting.get_address(i).get_address(), "prefix": setting.get_address(i).get_prefix()}
                     for i in range(setting.get_num_addresses())]
        routes = []
        for i in range(setting.get_num_routes()):
            route = setting.get_route(i)
            routes.append({"destination": route.get_dest(), "prefix": route.get_prefix(),
                           "nextHop": route.get_next_hop() or "", "metric": route.get_metric()})
        return {"method": setting.get_method() or "auto", "addresses": addresses,
                "gateway": setting.get_property("gateway") or "",
                "dns": [setting.get_dns(i) for i in range(setting.get_num_dns())], "routes": routes}

    return {"uuid": connection.get_uuid(), "name": general.get_id(), "type": SUPPORTED[kind],
            "active": _activated(client, connection.get_uuid()) is not None,
            "autoconnect": bool(general.get_autoconnect()),
            "priority": int(general.get_autoconnect_priority()),
            "ipv4": ipv(connection.get_setting_ip4_config()), "ipv6": ipv(connection.get_setting_ip6_config()),
            "security": security, "hasSecret": False,
            "hidden": bool(wifi and wifi.get_hidden())}


def validate_ip(values, version):
    if not isinstance(values, dict):
        raise SafeError(f"Invalid IPv{version} settings.")
    allowed = {"auto", "manual"} | ({"disabled"} if version == 6 else set())
    method = values.get("method")
    if method is not None and method not in allowed:
        raise SafeError(f"Invalid IPv{version} method.")
    result = {}
    if method is not None:
        result["method"] = method
    if "addresses" in values:
        raw = values["addresses"]
        if not isinstance(raw, list):
            raise SafeError(f"Invalid IPv{version} addresses.")
        parsed = []
        for item in raw:
            if not isinstance(item, dict):
                raise SafeError(f"Invalid IPv{version} address.")
            try:
                address = ipaddress.ip_address(item.get("address", ""))
            except ValueError:
                raise SafeError(f"Invalid IPv{version} address.") from None
            prefix = item.get("prefix")
            if address.version != version or type(prefix) is not int or not 0 <= prefix <= address.max_prefixlen:
                raise SafeError(f"Invalid IPv{version} prefix or address.")
            parsed.append((str(address), prefix))
        result["addresses"] = parsed
    if method == "manual" and not result.get("addresses"):
        raise SafeError(f"Manual IPv{version} requires an address.")
    if "gateway" in values:
        gateway = values["gateway"]
        if not isinstance(gateway, str):
            raise SafeError(f"Invalid IPv{version} gateway.")
        if gateway:
            try:
                if ipaddress.ip_address(gateway).version != version:
                    raise ValueError()
            except ValueError:
                raise SafeError(f"Invalid IPv{version} gateway.") from None
        result["gateway"] = gateway
    if "dns" in values:
        dns = values["dns"]
        if not isinstance(dns, list):
            raise SafeError(f"Invalid IPv{version} DNS.")
        parsed_dns = []
        for item in dns:
            try:
                address = ipaddress.ip_address(item)
                if address.version != version:
                    raise ValueError()
            except ValueError:
                raise SafeError(f"Invalid IPv{version} DNS address.") from None
            parsed_dns.append(str(address))
        result["dns"] = parsed_dns
    if "routes" in values:
        routes = values["routes"]
        if not isinstance(routes, list):
            raise SafeError(f"Invalid IPv{version} routes.")
        parsed_routes = []
        for route in routes:
            if not isinstance(route, dict):
                raise SafeError(f"Invalid IPv{version} route.")
            try:
                destination = ipaddress.ip_address(route.get("destination", ""))
                prefix = route.get("prefix")
                if destination.version != version or type(prefix) is not int or not 0 <= prefix <= destination.max_prefixlen:
                    raise ValueError()
                gateway = route.get("nextHop", "")
                if not isinstance(gateway, str):
                    raise ValueError()
                next_hop = ipaddress.ip_address(gateway) if gateway else None
                if next_hop is not None and next_hop.version != version:
                    raise ValueError()
                metric = route.get("metric", -1)
                if type(metric) is not int or metric < -1:
                    raise ValueError()
            except ValueError:
                raise SafeError(f"Invalid IPv{version} route.") from None
            parsed_routes.append({"destination": str(destination), "prefix": prefix,
                                  "nextHop": str(next_hop) if next_hop is not None else "", "metric": metric})
        result["routes"] = parsed_routes
    return result


def validate_draft(settings):
    if not isinstance(settings, dict):
        raise SafeError("Invalid profile settings.")
    result = {}
    general = settings.get("general", {})
    if not isinstance(general, dict):
        raise SafeError("Invalid general settings.")
    for key, value in general.items():
        if key == "autoconnect" and type(value) is not bool:
            raise SafeError("Invalid autoconnect setting.")
        if key == "priority" and (type(value) is not int or not -999 <= value <= 999):
            raise SafeError("Invalid autoconnect priority.")
        if key not in {"autoconnect", "priority"}:
            raise SafeError("Unknown general profile setting.")
    result["general"] = dict(general)
    for name, version in (("ipv4", 4), ("ipv6", 6)):
        if name in settings:
            result[name] = validate_ip(settings[name], version)
    if "security" in settings:
        security = settings["security"]
        if not isinstance(security, dict) or security.get("type") not in {"none", "wpa-psk", "sae"}:
            raise SafeError("Unsupported Wi-Fi security setting.")
        password = security.get("password")
        if password is not None and (not isinstance(password, str) or not 8 <= len(password) <= 63):
            raise SafeError("Invalid Wi-Fi password.")
        if security["type"] == "none" and password:
            raise SafeError("Open Wi-Fi networks do not use a password.")
        result["security"] = {"type": security["type"]}
        if password:
            result["security"]["password"] = password
    return result


def _address_shape(setting):
    return [(setting.get_address(i).get_address(), setting.get_address(i).get_prefix())
            for i in range(setting.get_num_addresses())]


def _route_shape(setting):
    return [(setting.get_route(i).get_dest(), setting.get_route(i).get_prefix(),
             setting.get_route(i).get_next_hop() or "", setting.get_route(i).get_metric())
            for i in range(setting.get_num_routes())]


def _merge_ip(setting, values, version):
    from gi.repository import NM
    if "method" in values:
        setting.set_property("method", values["method"])
    if "addresses" in values:
        current = _address_shape(setting)
        if current != values["addresses"]:
            setting.clear_addresses()
            for address, prefix in values["addresses"]:
                setting.add_address(NM.IPAddress.new(socket.AF_INET if version == 4 else socket.AF_INET6, address, prefix))
    if "gateway" in values:
        setting.set_property("gateway", values["gateway"] or None)
    if "dns" in values:
        current = [setting.get_dns(i) for i in range(setting.get_num_dns())]
        if current != values["dns"]:
            setting.clear_dns()
            for dns in values["dns"]:
                setting.add_dns(dns)
    if "routes" in values:
        requested = [(r["destination"], r["prefix"], r.get("nextHop", ""), r.get("metric", -1))
                     for r in values["routes"]]
        if _route_shape(setting) != requested:
            setting.clear_routes()
            for route in values["routes"]:
                setting.add_route(NM.IPRoute.new(socket.AF_INET if version == 4 else socket.AF_INET6,
                                                 route["destination"], route["prefix"],
                                                 route.get("nextHop") or None, route.get("metric", -1)))


def merge_draft(connection, draft):
    """Apply validated JSON to a detached connection, preserving all unspecified settings."""
    from gi.repository import NM
    if "security" in draft:
        kind = _profile_kind(connection)
        setting = connection.get_setting_wireless_security()
        if kind != "802-11-wireless":
            raise SafeError("Ethernet security is managed outside Settings.")
        if setting and (setting.get_key_mgmt() or "") in {"wpa-eap", "ieee8021x"}:
            raise SafeError("Enterprise Wi-Fi security is managed outside Settings.")
    general = connection.get_setting_connection()
    for key, value in draft["general"].items():
        general.set_property("autoconnect" if key == "autoconnect" else "autoconnect-priority", value)
    for key, version, klass in (("ipv4", 4, NM.SettingIP4Config), ("ipv6", 6, NM.SettingIP6Config)):
        if key not in draft:
            continue
        setting = connection.get_setting_ip4_config() if version == 4 else connection.get_setting_ip6_config()
        if setting is None:
            setting = klass.new()
            setting.set_property("method", "auto")
            connection.add_setting(setting)
        _merge_ip(setting, draft[key], version)
    if "security" in draft:
        setting = connection.get_setting_wireless_security()
        kind = draft["security"]["type"]
        if kind == "none":
            if setting is not None:
                connection.remove_setting(NM.SettingWirelessSecurity)
        else:
            if setting is None:
                setting = NM.SettingWirelessSecurity.new()
                connection.add_setting(setting)
            setting.set_property("key-mgmt", "sae" if kind == "sae" else "wpa-psk")
            if draft["security"].get("password"):
                setting.set_property("psk", draft["security"]["password"])
                setting.set_property("psk-flags", NM.SettingSecretFlags.NONE)
    if not connection.verify():
        raise SafeError("Invalid profile settings.")
    return connection


def _clone(connection):
    from gi.repository import NM
    return NM.SimpleConnection.new_clone(connection)


def _merge_secrets(connection, setting_name, variant):
    from gi.repository import GLib
    top = _variant_items(variant)
    nested = top.get(setting_name)
    items = _variant_items(nested) if nested is not None and nested.get_type_string() == "a{sv}" else top
    if not items:
        return
    secrets = GLib.Variant("a{sv}", items)
    if not connection.update_secrets(setting_name, secrets):
        raise RuntimeError("The secret settings were rejected.")


def _fetch_secrets(remote, original):
    """Read every required original secret into memory before any trial update."""
    from gi.repository import NM
    for name in _secret_setting_names(remote):
        try:
            variant = _get_secrets(remote, name)
            _merge_secrets(original, name, variant)
        except Exception:
            raise SafeError("The original network secret could not be read; trial refused.") from None
    sec = original.get_setting_wireless_security()
    if sec:
        key_mgmt = sec.get_key_mgmt() or ""
        if key_mgmt in {"wpa-psk", "sae"} and not sec.get_psk():
            raise SafeError("The saved Wi-Fi secret cannot be read; trial refused.")
        if key_mgmt == "none" and not sec.get_wep_key(0):
            raise SafeError("The saved Wi-Fi secret cannot be read; trial refused.")
    auth = original.get_setting_802_1x()
    if auth:
        properties = {prop.name for prop in auth.list_properties()}
        for name in properties:
            if not name.endswith("-password") and name != "password-raw":
                continue
            flags_name = name + "-flags"
            if flags_name in properties and auth.get_property(flags_name) != NM.SettingSecretFlags.NONE \
                    and not auth.get_property(name):
                raise SafeError("The saved 802.1X secret cannot be read; trial refused.")
        methods = {auth.get_eap_method(i) for i in range(auth.get_num_eap_methods())}
        if methods & {"peap", "ttls", "pwd", "fast", "leap", "md5"} \
                and not auth.get_password() and not auth.get_property("password-raw"):
            raise SafeError("The saved 802.1X secret cannot be read; trial refused.")


def _update2(remote, connection, flags, limit=15):
    from gi.repository import Gio, GLib, NM
    variant = connection.to_dbus(NM.ConnectionSerializationFlags.ALL)
    loop = GLib.MainLoop()
    cancellable = Gio.Cancellable()
    outcome = {}

    def done(obj, result, _data=None):
        try:
            outcome["value"] = obj.update2_finish(result)
        except Exception:
            outcome["error"] = True
        loop.quit()

    def expired():
        outcome["error"] = True
        outcome["expired"] = True
        cancellable.cancel()
        loop.quit()
        return GLib.SOURCE_REMOVE

    timeout_id = GLib.timeout_add_seconds(limit, expired)
    try:
        remote.update2(variant, flags, None, cancellable, done, None)
    except Exception:
        GLib.source_remove(timeout_id)
        raise
    loop.run()
    if not outcome.get("expired"):
        GLib.source_remove(timeout_id)
    if outcome.get("error"):
        raise RuntimeError("NetworkManager rejected the profile update.")


def _begin_activation(client, connection, device, cancellable=None):
    state = {"active": None, "error": False}

    def started(obj, result, _data=None):
        try:
            state["active"] = obj.activate_connection_finish(result)
        except Exception:
            state["error"] = True

    try:
        client.activate_connection_async(connection, device, None, cancellable, started, None)
    except Exception:
        state["error"] = True
    return state


def _activate_async(client, connection, device, limit=25, abort_check=None, active=None, path_out=None):
    from gi.repository import Gio, GLib, NM
    loop = GLib.MainLoop()
    cancellable = Gio.Cancellable()
    state = ({"active": active, "error": False} if active is not None
             else _begin_activation(client, connection, device, cancellable))
    outcome = {"expired": False, "complete": False}

    def remember_path():
        if path_out is None or state["active"] is None:
            return
        try:
            path_out["value"] = state["active"].get_path()
        except Exception:
            path_out["value"] = None

    def expired():
        outcome["expired"] = True
        state["error"] = True
        cancellable.cancel()
        loop.quit()
        return GLib.SOURCE_REMOVE

    def poll():
        active_connection = state["active"]
        remember_path()
        try:
            if abort_check is not None and abort_check():
                outcome["complete"] = True
                loop.quit()
            elif state["error"]:
                loop.quit()
            elif active_connection is not None:
                current = active_connection.get_state()
                if current == NM.ActiveConnectionState.ACTIVATED:
                    loop.quit()
                elif current != NM.ActiveConnectionState.ACTIVATING:
                    state["error"] = True
                    loop.quit()
        except Exception:
            state["error"] = True
            loop.quit()
        return GLib.SOURCE_CONTINUE

    timeout_id = GLib.timeout_add_seconds(limit, expired)
    poll_id = GLib.timeout_add(100, poll)
    loop.run()
    GLib.source_remove(poll_id)
    if not outcome["expired"]:
        GLib.source_remove(timeout_id)
    remember_path()
    if outcome["complete"]:
        raise _RestoreComplete()
    active = state["active"]
    if state["error"] or active is None or active.get_state() != NM.ActiveConnectionState.ACTIVATED:
        raise RuntimeError("NetworkManager did not activate the profile.")
    return active


def _device_for(active):
    if active:
        devices = active.get_devices()
        return devices[0] if devices else None
    return None


def _interface_name(device):
    if device is None:
        return ""
    return device if isinstance(device, str) else device.get_iface()


def _on_interface(active, interface):
    return bool(interface) and any(_interface_name(item) == interface for item in active.get_devices())


def _restore_device(client, device):
    interface = _interface_name(device)
    if not interface:
        return None
    return next((item for item in client.get_devices() if _interface_name(item) == interface), None)


def _active_on_interface(client, profile_uuid, interface):
    return next((active for active in client.get_active_connections()
                 if active.get_uuid() == profile_uuid and _on_interface(active, interface)), None)


def _replacement_on_interface(client, profile_uuid, interface, state=None):
    from gi.repository import NM
    if state is None:
        state = NM.ActiveConnectionState.ACTIVATED
    return next((active for active in client.get_active_connections()
                 if active.get_uuid() != profile_uuid
                 and active.get_state() == state
                 and _on_interface(active, interface)), None)


def _proc_start(pid):
    try:
        fields = Path(f"/proc/{pid}/stat").read_text()
        parts = fields[fields.rfind(")") + 2:].split()
        return "" if parts[0] == "Z" else parts[19]
    except (OSError, IndexError):
        return ""


def _process_alive(pid, start):
    return bool(start and start != "0" and _proc_start(pid) == start)


def _check_one_lock(path):
    fd = os.open(path, os.O_CREAT | os.O_RDWR, 0o600)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        fcntl.flock(fd, fcntl.LOCK_UN)
        return False
    except BlockingIOError:
        return True
    finally:
        os.close(fd)


def _check_lock():
    CONFIG.mkdir(mode=0o700, parents=True, exist_ok=True)
    return _check_one_lock(LOCK) or _check_one_lock(START_LOCK)


def _locked_file(path):
    CONFIG.mkdir(mode=0o700, parents=True, exist_ok=True)
    fd = os.open(path, os.O_CREAT | os.O_RDWR, 0o600)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        os.close(fd)
        raise SafeError("A network trial is already running.") from None
    return fd


@contextmanager
def _operation_lock():
    fd = _locked_file(START_LOCK)
    try:
        if _check_one_lock(LOCK):
            raise SafeError("A network trial is running; wait for Keep or Revert.")
        yield fd
    finally:
        os.close(fd)


def _boot_id():
    try:
        return Path("/proc/sys/kernel/random/boot_id").read_text().strip()
    except OSError:
        return ""


def _marker(ticket, state, **extra):
    temp = CONFIG / f".network-trial-{ticket}.tmp"
    fd = os.open(temp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    os.chmod(temp, 0o600)
    data = dict(extra)
    data.update(ticket=ticket, state=state, bootId=_boot_id())
    with os.fdopen(fd, "w") as stream:
        stream.write(json.dumps(data))
    os.replace(temp, MARKER)


def _read_marker():
    try:
        value = json.loads(MARKER.read_text())
        if not isinstance(value, dict):
            return None
        if value.get("bootId") != _boot_id():
            MARKER.unlink(missing_ok=True)
            return None
        return value
    except (OSError, ValueError):
        return None


def _clear_marker(ticket):
    marker = _read_marker()
    if marker and marker.get("ticket") == ticket:
        MARKER.unlink(missing_ok=True)


def _socket_path(ticket):
    if not isinstance(ticket, str) or not re.fullmatch(r"[a-f0-9]{32}", ticket):
        raise SafeError("Invalid network trial ticket.")
    return CONFIG / f".network-trial-{ticket}.sock"


def _trial_request(ticket, action):
    marker = _read_marker()
    if not marker or marker.get("ticket") != ticket:
        return {"state": "none"} if action == "status" else {"state": "expired"}
    if not isinstance(ticket, str) or not re.fullmatch(r"[a-f0-9]{32}", ticket):
        return ({"state": "restore-failed", "message": "A previous trial ended unexpectedly. Reconnect or reboot to restore the saved profile."}
                if action == "status" else {"state": "expired"})
    path = _socket_path(ticket)
    try:
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as client:
            client.settimeout(KEEP_REQUEST_TIMEOUT if action == "keep" else 1.5)
            client.connect(str(path))
            client.sendall((json.dumps({"ticket": ticket, "action": action}) + "\n").encode())
            raw = client.recv(4096)
        response = json.loads(raw.decode())
        if not isinstance(response, dict):
            raise ValueError()
        return response
    except (OSError, ValueError):
        if _check_lock():
            if action == "status":
                return {"state": marker.get("state", "activating"), "ticket": ticket, "secondsLeft": 0}
            return {"error": "The network trial is not responding."}
        message = marker.get("message") or "A previous trial ended unexpectedly. Reconnect or reboot to restore the saved profile."
        return ({"state": "restore-failed", "message": message} if action == "status"
                else {"state": "expired", "error": message})


class TrialMachine:
    """Clock-independent trial transitions; the watcher supplies current NM and process state."""

    def __init__(self, started):
        self.state = "activating"
        self.deadline = started + ACTIVATION_SECONDS
        self.activated_at = None

    def tick(self, now, active_state, shell_alive=True, helper_alive=True):
        if self.state in {"kept", "restoring"}:
            return self.state
        if not shell_alive or not helper_alive or active_state == "deactivated":
            self.state = "restoring"
        elif self.state == "activating":
            if active_state == "activated":
                self.state = "trial"
                self.activated_at = now
                self.deadline = now + KEEP_SECONDS
            elif now >= self.deadline:
                self.state = "restoring"
        elif self.state == "trial":
            if active_state != "activated" or now >= self.deadline:
                self.state = "restoring"
        return self.state

    def keep(self):
        if self.state != "trial":
            return False
        self.state = "kept"
        return True

    def revert(self):
        if self.state not in {"activating", "trial"}:
            return False
        self.state = "restoring"
        return True

    def terminate(self):
        if self.state != "kept":
            self.state = "restoring"


def _sleep(seconds):
    from gi.repository import GLib
    loop = GLib.MainLoop()
    GLib.timeout_add_seconds(seconds, lambda: (loop.quit(), GLib.SOURCE_REMOVE)[-1])
    loop.run()


def _restore(client, remote, original, device, marker_ticket, publish,
             profile_uuid=None, update_flags=None):
    """Restore settings once, then activate without fighting a working replacement."""
    from gi.repository import NM
    if profile_uuid is None:
        try:
            profile_uuid = remote.get_uuid()
        except Exception:
            profile_uuid = original.get_uuid()
    if update_flags is None:
        update_flags = NM.SettingsUpdate2Flags.IN_MEMORY
    interface = _interface_name(device)
    try:
        publish("restoring")
    except Exception:
        pass

    def cleared():
        try:
            _clear_marker(marker_ticket)
        except OSError:
            pass
        return True

    settings_applied = False
    own_path = None
    failure_published = False
    while True:
        try:
            # A new client avoids stale remote/device objects after an NM restart.
            client = NM.Client.new(None)
            if client is None or not client.get_nm_running():
                raise RuntimeError("NetworkManager is unavailable.")
            remote = _connection(client, profile_uuid)
            if remote is None:
                try:
                    publish("restore-failed",
                            message="The original network profile no longer exists; automatic restore cannot complete.")
                except Exception:
                    pass
                return False
            if not settings_applied:
                _update2(remote, original, update_flags, limit=15)
                settings_applied = True

            def replacement():
                return _replacement_on_interface(client, profile_uuid, interface) is not None

            if replacement():
                return cleared()
            current = _active_on_interface(client, profile_uuid, interface)
            own_current = (current if own_path is not None and current is not None
                           and current.get_path() == own_path else None)
            if own_current is not None and own_current.get_state() == NM.ActiveConnectionState.ACTIVATED:
                return cleared()
            if _replacement_on_interface(client, profile_uuid, interface,
                                         NM.ActiveConnectionState.ACTIVATING) is not None:
                _sleep(RESTORE_RETRY_SECONDS)
                continue
            target = _restore_device(client, interface)
            if target is None:
                raise RuntimeError("The original network device is unavailable.")
            existing = (own_current if own_current is not None
                        and own_current.get_state() == NM.ActiveConnectionState.ACTIVATING else None)
            if existing is None:
                own_path = None
            path_holder = {"value": own_path}
            try:
                _activate_async(client, remote, target, limit=RESTORE_ACTIVATION_SECONDS,
                                abort_check=replacement, active=existing, path_out=path_holder)
            finally:
                own_path = path_holder["value"]
            return cleared()
        except _RestoreComplete:
            return cleared()
        except Exception:
            if not failure_published:
                try:
                    publish("restore-failed",
                            message="Automatic restore is still pending. Reconnect the original profile or reboot to use the saved disk profile.")
                except Exception:
                    pass
                failure_published = True
            try:
                _sleep(RESTORE_RETRY_SECONDS)
            except Exception:
                time.sleep(RESTORE_RETRY_SECONDS)


def _watcher(ticket, shell_pid, shell_start, helper_pid, helper_start):
    """Own the lock, original secrets, trial clock, client protocol and automatic restore."""
    import gi
    gi.require_version("NM", "1.0")
    from gi.repository import Gio, GLib, NM

    fd = None
    server = None
    tick_id = None
    ack_selector = None
    loop = GLib.MainLoop()
    remote = original = device = client = None
    profile_uuid = None
    device_interface = None
    restore_flags = None
    machine = None
    activation = None
    update_attempted = False
    ready_sent = False
    restore_scheduled = False
    committing = False
    acknowledged = False
    termination_requested = {"value": False}
    stdin_buffer = b""

    def request_restore(_signum, _frame):
        termination_requested["value"] = True

    signal.signal(signal.SIGTERM, request_restore)
    signal.signal(signal.SIGHUP, request_restore)
    signal.signal(signal.SIGINT, request_restore)

    def publish(state, **extra):
        _marker(ticket, state, **extra)

    def process_state():
        shell_alive = _process_alive(shell_pid, shell_start)
        helper_alive = acknowledged or _process_alive(helper_pid, helper_start)
        return shell_alive, helper_alive

    def schedule_restore(update_flags=None):
        nonlocal restore_scheduled, restore_flags
        if update_flags is not None:
            restore_flags = update_flags
        if restore_scheduled:
            return
        restore_scheduled = True
        if restore_flags is None:
            restore_flags = NM.SettingsUpdate2Flags.IN_MEMORY

        def restore():
            _restore(client, remote, original, device_interface, ticket, publish,
                     profile_uuid=profile_uuid, update_flags=restore_flags)
            loop.quit()
            return GLib.SOURCE_REMOVE

        GLib.idle_add(restore)

    def activation_state():
        if activation is None:
            return "activating"
        if activation["error"]:
            return "deactivated"
        active = activation["active"]
        if active is None:
            return "activating"
        current = active.get_state()
        if current == NM.ActiveConnectionState.ACTIVATED:
            return "activated"
        if current == NM.ActiveConnectionState.ACTIVATING:
            return "activating"
        return "deactivated"

    def read_acknowledgement():
        nonlocal acknowledged, stdin_buffer
        if acknowledged:
            return True
        try:
            # Drain a pending acknowledgement before checking whether the helper exited.
            while ack_selector.select(0):
                chunk = os.read(0, 4096)
                if not chunk:
                    return False
                stdin_buffer += chunk
                if len(stdin_buffer) > 65536:
                    return False
                if b"\n" not in stdin_buffer:
                    continue
                line, _, stdin_buffer = stdin_buffer.partition(b"\n")
                message = json.loads(line)
                acknowledged = isinstance(message, dict) and message.get("ack") is True
                return acknowledged
        except Exception:
            return False
        return _process_alive(helper_pid, helper_start)

    def poll():
        if committing:
            return True
        helper_alive = read_acknowledgement()
        shell_alive, _ = process_state()
        if termination_requested["value"]:
            machine.terminate()
        previous = machine.state
        machine.tick(time.monotonic(), activation_state(), shell_alive, helper_alive)
        if machine.state != previous:
            publish(machine.state,
                    secondsLeft=max(0, int(machine.deadline - time.monotonic())))
        if machine.state == "restoring":
            schedule_restore()
            return False
        return True

    def tick():
        nonlocal tick_id
        try:
            if poll():
                return GLib.SOURCE_CONTINUE
        except Exception:
            machine.terminate()
            schedule_restore()
        tick_id = None
        return GLib.SOURCE_REMOVE

    def incoming(service, connection, source):
        nonlocal committing
        connection.get_socket().set_timeout(1)
        try:
            if committing:
                response = {"error": "The network trial is busy."}
            else:
                data = connection.get_input_stream().read_bytes(4096, None).get_data().decode()
                request_obj = json.loads(data)
                if request_obj.get("ticket") != ticket:
                    response = {"error": "Invalid network trial ticket."}
                else:
                    poll()
                    action = request_obj.get("action")
                    if action == "status":
                        response = {"state": machine.state, "ticket": ticket,
                                    "secondsLeft": max(0, int(machine.deadline - time.monotonic()))}
                    elif action == "keep" and machine.state == "trial":
                        committing = True
                        try:
                            _update2(remote, changed, NM.SettingsUpdate2Flags.TO_DISK)
                        except Exception:
                            machine.terminate()
                            schedule_restore(NM.SettingsUpdate2Flags.TO_DISK)
                            response = {"state": "restoring",
                                        "error": "NetworkManager could not save the trial profile; the original is being restored to disk."}
                        else:
                            machine.keep()
                            try:
                                publish("kept")
                            except Exception:
                                try:
                                    _clear_marker(ticket)
                                except OSError:
                                    pass
                            response = {"state": "kept"}
                            GLib.idle_add(loop.quit)
                        finally:
                            committing = False
                    elif action == "revert" and machine.revert():
                        response = {"state": "restoring"}
                        schedule_restore()
                    elif action == "keep" and machine.state == "activating":
                        response = {"error": "Wait until the trial connection is activated before Keep."}
                    elif action in {"keep", "revert"}:
                        response = {"state": "expired", "error": "The network trial is no longer available."}
                    else:
                        response = {"error": "Unknown network trial action."}
            connection.get_output_stream().write_all((json.dumps(response) + "\n").encode(), None)
        except Exception:
            # Malformed, silent and disconnected clients never change trial state.
            pass
        return True

    try:
        fd = _locked_file(LOCK)
        selector = selectors.DefaultSelector()
        selector.register(0, selectors.EVENT_READ)
        deadline = time.monotonic() + 10
        while b"\n" not in stdin_buffer:
            remaining = deadline - time.monotonic()
            if remaining <= 0 or not selector.select(remaining):
                selector.close()
                raise RuntimeError("The trial request was not received.")
            chunk = os.read(0, 4096)
            if not chunk:
                selector.close()
                raise RuntimeError("The trial request was incomplete.")
            stdin_buffer += chunk
            if len(stdin_buffer) > 65536:
                selector.close()
                raise RuntimeError("The trial request was too large.")
        selector.close()
        line, _, stdin_buffer = stdin_buffer.partition(b"\n")
        request = json.loads(line)
        if not isinstance(request, dict):
            raise SafeError("Invalid trial request.")
        profile_uuid = request.get("uuid")
        if not isinstance(profile_uuid, str):
            raise SafeError("Invalid profile UUID.")
        draft = validate_draft(request.get("settings"))
        client = NM.Client.new(None)
        if client is None:
            raise RuntimeError("NetworkManager is unavailable.")
        remote = _connection(client, profile_uuid)
        if remote is None or _profile_kind(remote) not in SUPPORTED:
            raise SafeError("The network profile was not found.")
        prior_active = _active(client, profile_uuid)
        if prior_active is None or prior_active.get_state() != NM.ActiveConnectionState.ACTIVATED:
            raise SafeError("Wait until the profile is fully activated before starting a trial.")
        device = _device_for(prior_active)
        if device is None:
            raise SafeError("The active network device could not be determined; trial refused.")
        device_interface = _interface_name(device)
        original = _clone(remote)
        _fetch_secrets(remote, original)
        changed = merge_draft(_clone(original), draft)
        shell_alive, helper_alive = process_state()
        if termination_requested["value"] or not shell_alive or not helper_alive:
            raise RuntimeError("The trial caller disappeared during setup.")
        machine = TrialMachine(time.monotonic())
        publish("activating", secondsLeft=ACTIVATION_SECONDS)
        update_attempted = True
        _update2(remote, changed, NM.SettingsUpdate2Flags.IN_MEMORY)
        shell_alive, helper_alive = process_state()
        if termination_requested["value"] or not shell_alive or not helper_alive:
            raise RuntimeError("The trial caller disappeared during update.")
        if termination_requested["value"] or not process_state()[0] or not process_state()[1]:
            raise RuntimeError("The trial caller disappeared during activation.")
        activation = _begin_activation(client, remote, device)

        socket_path = _socket_path(ticket)
        socket_path.unlink(missing_ok=True)
        server = Gio.SocketService.new()
        server.add_address(Gio.UnixSocketAddress.new(str(socket_path)), Gio.SocketType.STREAM,
                           Gio.SocketProtocol.DEFAULT, None)
        os.chmod(socket_path, 0o600)
        server.connect("incoming", incoming)
        ack_selector = selectors.DefaultSelector()
        ack_selector.register(0, selectors.EVENT_READ)
        server.start()
        _reply({"ready": True, "ticket": ticket, "state": "activating"})
        ready_sent = True
        tick_id = GLib.timeout_add(100, tick)
        loop.run()
    except Exception as error:
        if update_attempted and original is not None and remote is not None and client is not None:
            if machine is None:
                machine = TrialMachine(time.monotonic())
            machine.terminate()
            _restore(client, remote, original, device_interface, ticket, publish,
                     profile_uuid=profile_uuid,
                     update_flags=restore_flags or NM.SettingsUpdate2Flags.IN_MEMORY)
        else:
            try:
                _clear_marker(ticket)
            except OSError:
                pass
        if not ready_sent:
            message = str(error) if isinstance(error, SafeError) else "Network trial setup failed safely."
            try:
                _reply({"ready": False, "error": message})
            except OSError:
                pass
    finally:
        if tick_id is not None:
            try:
                GLib.source_remove(tick_id)
            except Exception:
                pass
        if ack_selector is not None:
            ack_selector.close()
        if server is not None:
            server.stop()
        try:
            _socket_path(ticket).unlink(missing_ok=True)
        except (OSError, SafeError):
            pass
        if fd is not None:
            os.close(fd)


def _safe_update(remote, draft):
    from gi.repository import NM
    clone = _clone(remote)
    for name in _secret_setting_names(remote):
        try:
            variant = _get_secrets(remote, name, limit=3)
            _merge_secrets(clone, name, variant)
        except Exception:
            # Inactive updates may omit secrets; NM preserves its stored copy.
            pass
    candidate = merge_draft(clone, draft)
    _update2(remote, candidate, NM.SettingsUpdate2Flags.TO_DISK)


def _start_watcher(action_payload, start_fd=None):
    """Start a transient user unit and hand off only after the watcher is ready."""
    CONFIG.mkdir(mode=0o700, parents=True, exist_ok=True)
    owns_start_fd = start_fd is None
    if owns_start_fd:
        start_fd = _locked_file(START_LOCK)
    process = None
    selector = None
    try:
        if _check_one_lock(LOCK):
            raise SafeError("A network trial is already running.")
        ticket = uuid_module.uuid4().hex
        shell_pid = os.getppid()
        shell_start = _proc_start(shell_pid)
        helper_pid = os.getpid()
        helper_start = _proc_start(helper_pid)
        if not shell_start or not helper_start:
            raise SafeError("The trial caller could not be monitored; trial refused.")
        helper = Path.home() / ".local/share/uling-dots" / "scripts" / "settings-network.py"
        command = ["systemd-run", "--user", "--quiet", "--collect", "--pipe",
                   f"--property=TimeoutStopSec={UNIT_STOP_SECONDS}",
                   "--unit", TRIAL_UNIT_PREFIX + ticket, sys.executable, str(helper),
                   "_watcher", ticket, str(shell_pid), shell_start, str(helper_pid), helper_start]
        process = subprocess.Popen(command, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                   stderr=subprocess.DEVNULL, text=True, bufsize=1, start_new_session=True)
        process.stdin.write(json.dumps(action_payload) + "\n")
        process.stdin.flush()
        selector = selectors.DefaultSelector()
        selector.register(process.stdout, selectors.EVENT_READ)
        deadline = time.monotonic() + READY_TIMEOUT
        output = b""
        while b"\n" not in output:
            remaining = deadline - time.monotonic()
            if remaining <= 0 or not selector.select(remaining):
                raise SafeError("The network trial watcher did not become ready; automatic restore was requested.")
            chunk = os.read(process.stdout.fileno(), 4096)
            if not chunk:
                raise SafeError("The network trial watcher failed to start safely.")
            output += chunk
            if len(output) > 65536:
                raise SafeError("The network trial watcher returned an invalid response.")
        line, _, _ = output.partition(b"\n")
        try:
            ready = json.loads(line)
        except ValueError:
            raise SafeError("The network trial watcher failed to start safely.") from None
        if not isinstance(ready, dict):
            raise SafeError("The network trial watcher returned an invalid response.")
        if ready.get("ready") is not True or ready.get("ticket") != ticket:
            message = ready.get("error")
            raise SafeError(message if isinstance(message, str) and message else "Network trial setup failed safely.")
        process.stdin.write('{"ack":true}\n')
        process.stdin.flush()
        process.stdin.close()
        return {"ticket": ticket, "state": ready["state"],
                "activationSeconds": ACTIVATION_SECONDS, "keepSeconds": KEEP_SECONDS}
    finally:
        if selector is not None:
            selector.close()
        if process is not None:
            try:
                if process.stdin and not process.stdin.closed:
                    process.stdin.close()
            except OSError:
                pass
            try:
                if process.stdout and not process.stdout.closed:
                    process.stdout.close()
            except OSError:
                pass
        if owns_start_fd:
            os.close(start_fd)


def _add_connection(client, connection):
    from gi.repository import Gio, GLib, NM
    loop = GLib.MainLoop()
    cancellable = Gio.Cancellable()
    outcome = {}

    def done(obj, result, _data=None):
        try:
            outcome["result"] = obj.add_connection2_finish(result)
        except Exception:
            outcome["failed"] = True
        loop.quit()

    def expired():
        outcome["failed"] = True
        outcome["expired"] = True
        cancellable.cancel()
        loop.quit()
        return GLib.SOURCE_REMOVE

    timeout_id = GLib.timeout_add_seconds(15, expired)
    try:
        client.add_connection2(connection.to_dbus(NM.ConnectionSerializationFlags.ALL),
                               NM.SettingsAddConnection2Flags.TO_DISK, None, False, cancellable, done, None)
    except Exception:
        GLib.source_remove(timeout_id)
        raise
    loop.run()
    if not outcome.get("expired"):
        GLib.source_remove(timeout_id)
    if outcome.get("failed"):
        raise RuntimeError("NetworkManager could not add the profile.")


def _main(action, payload):
    if action == "trial":
        marker = _read_marker()
        if not marker:
            return {"state": "none"}
        if marker.get("state") == "kept":
            _clear_marker(marker.get("ticket", ""))
            return {"state": "kept"}
        ticket = marker.get("ticket", "")
        result = _trial_request(ticket, "status")
        return {"state": "none"} if result.get("state") == "none" else result
    if action in {"keep", "revert"}:
        ticket = payload.get("ticket")
        if not isinstance(ticket, str) or not re.fullmatch(r"[a-f0-9]{32}", ticket):
            raise SafeError("Invalid network trial ticket.")
        return _trial_request(ticket, action)
    if action not in {"list", "activate", "forget", "save", "add-wifi"}:
        raise SafeError("Unknown network operation.")

    NM, _, GLib, client = _nm()
    if action == "list":
        profiles = []
        for connection in client.get_connections():
            profile = _profile(client, connection)
            if profile is not None:
                profile["hasSecret"] = _has_readable_secret(connection)
                profiles.append(profile)
        return {"profiles": profiles}
    if action == "add-wifi" and _check_lock():
        raise SafeError("A network trial is running; wait for Keep or Revert.")
    if action in {"activate", "forget", "save"}:
        with _operation_lock() as operation_fd:
            if action == "activate":
                connection = _connection(client, payload.get("uuid"))
                if connection is None or _profile(client, connection) is None:
                    raise SafeError("The network profile was not found.")
                _activate_async(client, connection, None)
                return {"active": True}
            if action == "forget":
                connection = _connection(client, payload.get("uuid"))
                if connection is None or _profile(client, connection) is None:
                    raise SafeError("The network profile was not found.")
                if _active(client, connection.get_uuid()):
                    raise SafeError("Disconnect before forgetting the active profile.")
                connection.delete(None)
                return {"forgotten": True}
            profile_uuid = payload.get("uuid")
            draft = validate_draft(payload.get("settings"))
            connection = _connection(client, profile_uuid)
            if connection is None or _profile(client, connection) is None:
                raise SafeError("The network profile was not found.")
            prior_active = _active(client, profile_uuid)
            if prior_active is not None:
                if prior_active.get_state() != NM.ActiveConnectionState.ACTIVATED:
                    raise SafeError("Wait until the profile is fully activated before starting a trial.")
                return _start_watcher({"uuid": profile_uuid, "settings": payload["settings"]},
                                      start_fd=operation_fd)
            _safe_update(connection, draft)
            return {"saved": True}
    if action == "add-wifi":
        ssid, security, password = payload.get("ssid"), payload.get("security", "none"), payload.get("password")
        if not isinstance(ssid, str) or not ssid or len(ssid.encode()) > 32:
            raise SafeError("Invalid Wi-Fi network name.")
        if security not in {"none", "wpa-psk", "sae"}:
            raise SafeError("Only open and WPA-PSK/SAE networks are supported.")
        if security != "none" and (not isinstance(password, str) or not 8 <= len(password) <= 63):
            raise SafeError("Enter a valid Wi-Fi password.")
        connection = NM.SimpleConnection.new()
        general = NM.SettingConnection.new()
        general.set_property("id", ssid)
        general.set_property("uuid", str(uuid_module.uuid4()))
        general.set_property("type", "802-11-wireless")
        general.set_property("autoconnect", True)
        connection.add_setting(general)
        wifi = NM.SettingWireless.new()
        wifi.set_property("ssid", GLib.Bytes.new(ssid.encode()))
        wifi.set_property("mode", "infrastructure")
        wifi.set_property("hidden", True)
        connection.add_setting(wifi)
        if security != "none":
            sec = NM.SettingWirelessSecurity.new()
            sec.set_property("key-mgmt", "sae" if security == "sae" else "wpa-psk")
            sec.set_property("psk", password)
            connection.add_setting(sec)
        ipv4 = NM.SettingIP4Config.new()
        ipv4.set_property("method", "auto")
        connection.add_setting(ipv4)
        ipv6 = NM.SettingIP6Config.new()
        ipv6.set_property("method", "auto")
        connection.add_setting(ipv6)
        if not connection.verify():
            raise SafeError("Invalid Wi-Fi profile.")
        _add_connection(client, connection)
        return {"uuid": general.get_uuid()}
    raise SafeError("Unknown network operation.")


if __name__ == "__main__":
    try:
        op = sys.argv[1] if len(sys.argv) > 1 else ""
        if op == "_watcher":
            ticket, shell_pid, shell_start, helper_pid, helper_start = sys.argv[2:7]
            # Only process identities and the ticket are in argv; drafts and secrets arrive on stdin.
            _watcher(ticket, int(shell_pid), shell_start, int(helper_pid), helper_start)
            raise SystemExit(0)
        body = json.load(sys.stdin)
        if not isinstance(body, dict):
            raise SafeError("A JSON object is required.")
        result = _main(op, body)
        _reply(result)
        if isinstance(result, dict) and result.get("error"):
            raise SystemExit(1)
    except SafeError as error:
        raise SystemExit(_error(str(error)))
    except (TypeError, OSError, RuntimeError, TimeoutError, ValueError):
        raise SystemExit(_error("Network settings request failed safely."))
    except Exception:
        raise SystemExit(_error("NetworkManager could not complete the request."))
