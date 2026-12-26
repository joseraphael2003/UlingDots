#!/usr/bin/env python3
"""Fetch the iCal feeds in ~/.config/uling-dots/calendars.json and write the events of
the next weeks to ~/.cache/uling-dots/calendar.json for the shell's calendar popup.

calendars.json entries (private: keep the file mode 600 and out of the repo):
  { "name": "Personal", "url": "https://.../basic.ics" }          an iCal feed
  { "name": "Work", "google": true, "calendarId": "selected" }    Google Calendar API (read-only;
                                     "selected" = every calendar ticked in the sidebar, or one id)
Optional "key" gives a source a persistent identity across URL/account edits; keys must be unique.
Google entries need an OAuth desktop client at ~/.config/uling-dots/google-client.json and a
one-time sign-in:  calendar-events.py --auth Work  (token: google-token-<name>.json, mode 600).
Recurring events are expanded. A calendar that fails keeps its last good copy; its error is
reported in the output. Needs `icalendar` and `recurring-ical-events` (plus `google-auth-oauthlib`
and `google-api-python-client` for Google feeds) installed for python3.
"""
from __future__ import annotations

from collections import Counter
import datetime as dt
import hashlib
import importlib.util
import json
import re
import sys
import urllib.error
import urllib.request
from pathlib import Path

CONFIG_DIR = Path.home() / ".config/uling-dots"
CONFIG = CONFIG_DIR / "calendars.json"
GOOGLE_CLIENT = CONFIG_DIR / "google-client.json"
GOOGLE_SCOPES = ["https://www.googleapis.com/auth/calendar.readonly"]
CACHE = Path.home() / ".cache/uling-dots"
OUT = CACHE / "calendar.json"
PAST_DAYS, FUTURE_DAYS = 40, 80
ICAL_PACKAGES = ("icalendar", "recurring_ical_events")
GOOGLE_PACKAGES = ("google.auth.transport.requests", "google.oauth2.credentials", "googleapiclient.discovery")
PACKAGE_LABELS = {
    "icalendar": "icalendar",
    "recurring_ical_events": "recurring-ical-events",
    "google_auth_oauthlib.flow": "google-auth-oauthlib",
    "google.auth.transport.requests": "google-auth",
    "google.oauth2.credentials": "google-auth",
    "googleapiclient.discovery": "google-api-python-client",
}


class SignInExpired(Exception):
    pass


def missing_packages(modules: tuple[str, ...]) -> list[str]:
    missing = set()
    for module in modules:
        try:
            found = importlib.util.find_spec(module) is not None
        except (ImportError, ValueError):
            found = False
        if not found:
            missing.add(PACKAGE_LABELS.get(module, module))
    return sorted(missing)


def error_reason(error: Exception) -> str:
    """Fixed wording only: exception text can carry a private feed address."""
    names = {cls.__name__ for cls in type(error).__mro__}
    if "HTTPError" in names:
        return "feed not readable"
    if names & {"SignInExpired", "GoogleAuthError", "RefreshError", "DefaultCredentialsError", "InvalidGrantError"}:
        return "sign-in expired"
    if isinstance(error, (urllib.error.URLError, TimeoutError, ConnectionError, OSError)) \
            or names & {"TransportError", "ServerNotFoundError"}:
        return "offline"
    return "feed not readable"


def fetch(url: str) -> bytes:
    req = urllib.request.Request(url, headers={"User-Agent": "uling-dots-calendar"})
    with urllib.request.urlopen(req, timeout=20) as r:
        return r.read()


def iso(v: dt.date | dt.datetime) -> tuple[str, bool]:
    if isinstance(v, dt.datetime):
        if v.tzinfo is None:
            v = v.astimezone()
        return v.astimezone().isoformat(), False
    return v.isoformat(), True


def token_path(name: str) -> Path:
    return CONFIG_DIR / f"google-token-{name}.json"


def google_auth(name: str) -> int:
    """One-time browser sign-in for a Google calendar entry; stores a refresh token."""
    try:
        from google_auth_oauthlib.flow import InstalledAppFlow
    except ImportError:
        print("calendar: missing Python package: google-auth-oauthlib", file=sys.stderr)
        return 1
    if not GOOGLE_CLIENT.is_file():
        print(f"calendar: missing Google client file: {GOOGLE_CLIENT}", file=sys.stderr)
        return 1
    flow = InstalledAppFlow.from_client_secrets_file(str(GOOGLE_CLIENT), GOOGLE_SCOPES)
    creds = flow.run_local_server(port=0, open_browser=True, prompt="consent")
    p = token_path(name)
    p.write_text(creds.to_json())
    p.chmod(0o600)
    print(f"signed in; token saved to {p}")
    return 0


def google_events(name: str, c: dict, start: dt.date, end: dt.date) -> list[dict]:
    from google.auth.transport.requests import Request
    from google.oauth2.credentials import Credentials
    from googleapiclient.discovery import build
    p = token_path(name)
    if not p.exists():
        raise SignInExpired()
    try:
        creds = Credentials.from_authorized_user_file(str(p), GOOGLE_SCOPES)
    except (OSError, ValueError):
        raise SignInExpired() from None
    if not creds.valid:
        creds.refresh(Request())
        p.write_text(creds.to_json())
        p.chmod(0o600)
    svc = build("calendar", "v3", credentials=creds, cache_discovery=False)
    tmin = dt.datetime.combine(start, dt.time()).astimezone().isoformat()
    tmax = dt.datetime.combine(end, dt.time()).astimezone().isoformat()

    # "selected" (default): every calendar ticked in Google Calendar's sidebar, as the web app
    # shows them. School accounts keep events in subscribed class/organisation calendars, not
    # in the primary one. Listed in batches of 50 (one HTTP request each).
    want = c.get("calendarId", "selected")
    titles: dict[str, str] = {}  # calendar id -> its name, for the category
    if want == "selected":
        page = None
        while True:
            r = svc.calendarList().list(pageToken=page, minAccessRole="reader").execute()
            for x in r.get("items", []):
                if x.get("selected") and not x.get("hidden"):
                    titles[x["id"]] = x.get("summaryOverride") or x.get("summary") or ""
            page = r.get("nextPageToken")
            if not page:
                break
    else:
        titles[want] = ""
    ids = list(titles)

    items, failed = [], []  # items: (calendar id, event)

    def collect(rid, resp, exc):
        if exc is not None:
            failed.append(exc)
        else:
            items.extend((rid, ev) for ev in resp.get("items", []))

    for i in range(0, len(ids), 50):
        batch = svc.new_batch_http_request(callback=collect)
        for cid in ids[i:i + 50]:
            batch.add(svc.events().list(calendarId=cid, timeMin=tmin, timeMax=tmax, singleEvents=True,
                                        maxResults=2500), request_id=cid)
        batch.execute()
    if failed and not items:
        raise failed[0]

    out, seen = [], set()
    for cid, ev in items:
        if ev.get("status") == "cancelled":
            continue
        s, e = ev.get("start", {}), ev.get("end", {})
        all_day = "date" in s
        key = (ev.get("iCalUID") or ev.get("id"), s.get("date") or s.get("dateTime"))
        if key in seen:  # the same event shared into several calendars
            continue
        seen.add(key)
        title = " ".join((ev.get("summary") or "(No title)").split())
        out.append({
            "calendar": name,
            **classify(name, titles.get(cid, ""), title, c.get("category", "personal")),
            "title": title,
            "location": ev.get("location") or "",
            "start": s.get("date") if all_day else dt.datetime.fromisoformat(s["dateTime"]).astimezone().isoformat(),
            "end": e.get("date") if all_day else dt.datetime.fromisoformat(e["dateTime"]).astimezone().isoformat(),
            "allDay": all_day,
        })
    return out


COURSE = re.compile(r"\b([A-Z]{4}\d{3})\b")
DUE = re.compile(r"^\s*(assignment|quiz|exam|deadline|due)\b", re.I)


def classify(entry: str, calendar_title: str, title: str, default: str) -> dict[str, str]:
    """category: class | school | holiday | personal | due; tag: short mono label."""
    course = COURSE.search(calendar_title) or COURSE.search(title)
    if "holiday" in calendar_title.lower():
        category, tag = "holiday", "HOLIDAY"
    elif course and calendar_title and COURSE.search(calendar_title):
        category, tag = "class", course.group(1)
    else:
        category, tag = default, entry.upper()
    if DUE.match(title):
        category = "due"
        if course:
            tag = course.group(1)
    return {"category": category, "tag": tag}


def ics_events(name: str, data: bytes, start: dt.date, end: dt.date, category: str) -> list[dict]:
    import icalendar
    import recurring_ical_events
    out = []
    cal = icalendar.Calendar.from_ical(data)
    for ev in recurring_ical_events.of(cal).between(start, end):
        s = ev.get("DTSTART").dt
        e = ev.get("DTEND").dt if ev.get("DTEND") else s
        s_iso, all_day = iso(s)
        e_iso, _ = iso(e)
        title = " ".join(str(ev.get("SUMMARY") or "(No title)").split())
        out.append({
            "calendar": name,
            **classify(name, "", title, category),
            "title": title,
            "location": str(ev.get("LOCATION") or ""),
            "start": s_iso, "end": e_iso, "allDay": all_day,
        })
    return out


def calendar_source_id(calendar: dict, name: str) -> str:
    if calendar.get("key"):
        identity = ("key", calendar["key"])
    elif calendar.get("google"):
        identity = ("google", name, calendar.get("calendarId", "selected"))
    else:
        identity = ("ical", calendar.get("url", ""))
    return "feed-" + hashlib.sha256(json.dumps(identity, ensure_ascii=False).encode()).hexdigest()[:32]


def main() -> int:
    if len(sys.argv) == 3 and sys.argv[1] == "--auth":
        return google_auth(sys.argv[2])
    try:
        cals = json.loads(CONFIG.read_text())
    except FileNotFoundError:
        cals = []
    except (OSError, ValueError):
        print("calendar: calendars.json could not be read", file=sys.stderr)
        return 1
    if not isinstance(cals, list) or any(not isinstance(calendar, dict) for calendar in cals):
        print("calendar: calendars.json must be a list of calendar entries", file=sys.stderr)
        return 1
    if cals:
        modules = []
        if any(not calendar.get("google") for calendar in cals):
            modules += list(ICAL_PACKAGES)
        if any(calendar.get("google") for calendar in cals):
            modules += list(GOOGLE_PACKAGES)
        missing = missing_packages(tuple(modules))
        if missing:
            print(f"calendar: missing Python packages: {', '.join(missing)}", file=sys.stderr)
            return 1
    CACHE.mkdir(parents=True, exist_ok=True)
    today = dt.date.today()
    start, end = today - dt.timedelta(days=PAST_DAYS), today + dt.timedelta(days=FUTURE_DAYS)
    events, errors, sources = [], [], []
    names = [c.get("name") or f"Calendar {i + 1}" for i, c in enumerate(cals)]
    name_counts = Counter(names)
    seen = set()
    for c, name in zip(cals, names):
        source_id = calendar_source_id(c, name)
        if source_id in seen:
            continue
        seen.add(source_id)
        source = {"id": source_id, "name": name}
        # Migrate only unambiguous old IDs; numbered duplicates depended on order.
        if c.get("name") and name_counts[name] == 1:
            source["legacyId"] = name
        sources.append(source)
        copy = CACHE / f"{source_id}.json"
        try:
            if c.get("google"):
                got = google_events(name, c, start, end)
            else:
                got = ics_events(name, fetch(c["url"]), start, end, c.get("category", "personal"))
            copy.write_text(json.dumps(got))
        except Exception as error:  # network / HTTP / auth / parse: fall back to the last good copy
            reason = error_reason(error)
            print(f"calendar: {name}: {reason}", file=sys.stderr)
            errors.append({"name": name, "sourceId": source_id, "error": reason})
            if not copy.exists():
                continue
            got = json.loads(copy.read_text())
        events.extend({**event, "sourceId": source_id} for event in got)
    events.sort(key=lambda x: (x["start"][:10], not x["allDay"], x["start"]))
    tmp = OUT.with_suffix(".tmp")
    tmp.write_text(json.dumps({
        "updated": dt.datetime.now().astimezone().isoformat(timespec="seconds"),
        "calendars": names, "sources": sources, "errors": errors, "events": events,
    }))
    tmp.replace(OUT)
    return 0


if __name__ == "__main__":
    sys.exit(main())
