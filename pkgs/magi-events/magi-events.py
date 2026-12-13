#!/usr/bin/env python3
"""One Obsidian note per calendar event occurrence, inside the next two weeks,
each whole calendar as a plain .ics beside them, and the Canvas feed mirrored
into a Radicale collection so every CalDAV client sees the course dates too.

Two sources.

Radicale, whose storage is read directly instead of through CalDAV: the
collections are one directory per collection under the user's collection-root
folder, one file per item, `.Radicale.props` carrying the collection's `tag` and
`D:displayname`. This process runs as khoa with the radicale group for this unit
only, and the storage is umasked 0027, so the files are group-readable and never
written here.

Canvas, the user's private calendar feed: one https URL on one line of a 0600
file under ~/.config. That URL is a credential -- it is read, used, and never
printed, so every message about it says "<feed url>" instead. The last good copy
is kept under ~/.cache and a copy younger than an hour is used as it stands, so
the feed is asked once an hour rather than on every timer tick, and a failed
fetch falls back to that copy.

That feed is also written into Radicale, over CalDAV on loopback, into the
collection `magi` mirrors it in: one resource per UID, holding that event (and
the instances it overrides) and the VTIMEZONEs it names, so a phone and the Lam
plugin's server source see the same course dates the vault makes notes from. The
mirror is a write, and Radicale's storage hook reruns this script after every
write, so it has to be quiet: the hash of each resource body is kept in
~/.cache/magi-events/radicale-canvas.json beside the uid it belongs to, and an
unchanged event is not written. Only a uid that file lists is ever deleted -- the
mirror removes nothing it did not create -- and a feed that failed to load or
arrived with no events in it deletes nothing at all, because an empty semester
and a bad fetch look the same from here. The login is `magi`'s, one line of
`user:password` in a 0600 file beside the feed's URL: read, used, and never
printed, and the CalDAV endpoint is loopback, so no message here carries either.

Beside the notes, the same collections are written as plain calendar files into
`02 ◇ BALTHASAR/Calendar/` in the same vault, for the tools that read a calendar
rather than a note per occurrence. One file per Radicale collection: every
VEVENT it holds -- a series and its overrides together, RRULE, EXDATE and
RECURRENCE-ID exactly as stored -- under one VCALENDAR whose PRODID is this
generator's, with the VTIMEZONE components those events name, one per TZID. It
is named for the collection's displayname, lowercased and slugified, so
"Personal" is `personal.ics` -- and the Canvas mirror, whose displayname is
"Canvas", is `canvas.ics`. That is the only writer of `canvas.ics`: the raw feed
is no longer copied into the vault, so the vault holds one Canvas calendar,
written from one place. A collection whose supported components are VTODO alone
(a Tasks calendar) has no events to export and gets no file. A collection named
in `MAGI_EVENTS_SKIP_COLLECTIONS` is left out of both outputs, notes included:
those events are already in the vault as their own originals, so a note per
occurrence and an .ics of the collection would only duplicate them.

Behaviour worth knowing before editing:

  * The window is today 00:00 through the end of today+14, in America/New_York.
    Days outside it are never written and never deleted: yesterday's notes stay
    as history.
  * A day with no event gets no note at all -- never an empty placeholder --
    and a note produced earlier is deleted only while today is inside its
    `day`, only if its frontmatter says `generated: "magi-events"`, and only if
    its `source` is a source that loaded this run. A source that did not load
    never deletes anything: its notes are left exactly as they are, and a note
    from before `source` existed counts as Radicale's.
  * An unreadable or unparseable Radicale aborts the run before anything is
    written or deleted, so a broken export cannot erase the vault's notes. A
    Canvas that does not load -- no feed and no cached copy -- is not an error:
    Canvas notes stay and Radicale still syncs.
  * A file without the generated marker is somebody else's. It is never
    overwritten and never deleted, so a wanted name that lands on one moves on
    to the next free " (2)", " (3)".
  * Canvas writes all-day items as `DTSTART;VALUE=DATE;VALUE=DATE`, the VALUE
    parameter twice over. The pinned icalendar folds the repeat back into one
    parameter and hands back a date, so such an item is all-day without any
    special case here and without rewriting the feed's own bytes.
  * Each note carries the source it came from, what it is (`due` is a Canvas
    assignment, everything else is an `event`) and, for Canvas, the course its
    bracketed tag named.
  * The calendar folder only ever loses a file this script wrote. A calendar
    that no longer exists is recognised as stale by the PRODID in the file, not
    by its name, so somebody else's `.ics` in that folder is left exactly as it
    is -- and a source that did not load deletes nothing, the same as for notes.
    A file is rewritten only when its bytes changed, and always by a replace
    from a temporary file in the same folder, so Syncthing sees a write only
    when a calendar actually did.
  * A collection named in MAGI_EVENTS_SKIP_COLLECTIONS -- comma-separated
    collection ids, which are the directory names under the Radicale collection
    root -- is not read at all: it yields no note and no .ics file. The .ics a
    previous run wrote for it is removed by the same PRODID rule as a calendar
    that no longer exists, and any notes it wrote are removed by the note rule,
    since the collection is simply not wanted this run.
  * The Canvas collection is read like any other and exported like any other,
    but it yields no notes: the feed itself is where Canvas notes come from,
    with the `due`/`event` distinction and the course tag, so taking both would
    be two notes for one assignment. The feed is mirrored there first, before
    Radicale is read, so the export below carries this run's own writes.
  * A mirror write that did not land leaves its uid at its previous hash, or
    out of the state file if it had none, so the next run tries again; a delete
    that did not land keeps its uid listed, so it is retried rather than
    forgotten. Neither ever ends the run. The collection is also listed once a
    run: a resource Radicale no longer holds is written again even though the
    hash still matches, because a client deleting one is not this mirror's
    business to ignore.

The paths below are the unit's; the environment overrides exist so the test
fixture can drive this same code.
"""

import base64
import datetime as dt
import hashlib
import json
import os
import sys
import time
import urllib.error
import urllib.request
import xml.etree.ElementTree
from copy import deepcopy
from urllib.parse import unquote
from zoneinfo import ZoneInfo

import icalendar
import recurring_ical_events

SOURCE = os.environ.get(
    "MAGI_EVENTS_SOURCE", "/var/lib/radicale/collections/collection-root/khoa"
)
# The vault root both outputs hang off: one note per occurrence under Events,
# one file per calendar under Calendar, both in 02 ◇ BALTHASAR. Either path
# still wins on its own, so a fixture can put one anywhere.
VAULT = os.environ.get("MAGI_EVENTS_VAULT", "/home/khoa/Magi")
TARGET = os.environ.get(
    "MAGI_EVENTS_TARGET", os.path.join(VAULT, "02 ◇ BALTHASAR/Events")
)
CALENDARS = os.environ.get(
    "MAGI_EVENTS_CALENDARS", os.path.join(VAULT, "02 ◇ BALTHASAR/Calendar")
)
URL_FILE = os.environ.get(
    "MAGI_EVENTS_CANVAS_URL_FILE", "/home/khoa/.config/magi-events/canvas.url"
)
CACHE = os.environ.get(
    "MAGI_EVENTS_CANVAS_CACHE", "/home/khoa/.cache/magi-events/canvas.ics"
)
# The collection the feed is mirrored into, as Radicale names it: the owner's
# principal first, then the collection id. The host passes it in whole
# (hosts/sakaki/default.nix); the id alone is what the notes half compares
# against, below.
CANVAS_COLLECTION = os.environ.get(
    "MAGI_EVENTS_CANVAS_COLLECTION",
    "khoa/d030ee43-e05a-4c2e-bef7-9146cfc2cd39",
).strip("/")
# The collection's own name among the directories under SOURCE: what the notes
# half compares a directory against, because these events' notes are made from
# the feed itself (`calendars`). Its displayname, "Canvas", is what names the
# vault's export of it -- `canvas.ics`.
CANVAS_ID = CANVAS_COLLECTION.rsplit("/", 1)[-1]
# Where that collection is written: Radicale on loopback, and the login the
# write carries. The password is one line of `user:password` in a 0600 file
# outside the store, created by hand on the host -- a credential, read and used
# and never printed, exactly as the feed's URL is.
CALDAV = os.environ.get(
    "MAGI_EVENTS_CALDAV_URL", "http://127.0.0.1:5232"
).rstrip("/")
AUTH_FILE = os.environ.get(
    "MAGI_EVENTS_AUTH_FILE", "/home/khoa/.config/magi-events/magi.auth"
)
# uid -> the hash of the resource last written for it. Small, and the reason the
# mirror is allowed to run at all: Radicale's storage hook reruns this script
# after every write, so a second run that finds every hash already right writes
# nothing, fires no hook, and the loop ends there.
STATE = os.environ.get(
    "MAGI_EVENTS_MIRROR_STATE", "/home/khoa/.cache/magi-events/radicale-canvas.json"
)
# Collections to leave alone entirely, as a comma-separated list of collection
# ids: the directory names under SOURCE, which is what Radicale calls a
# collection. The Lam calendar is one -- the plugin writes it, and the vault
# holds those events' originals already, so a note or an .ics made from it here
# would be a second copy of something the vault already has.
SKIP = frozenset(
    name.strip()
    for name in os.environ.get("MAGI_EVENTS_SKIP_COLLECTIONS", "").split(",")
    if name.strip()
)

RADICALE = "radicale"
CANVAS = "canvas"

CACHE_FRESH = 60 * 60  # seconds; however often the timer fires, fetch hourly
FETCH_TIMEOUT = 30  # seconds

TZ = ZoneInfo("America/New_York")
TODAY = dt.datetime.now(TZ).date()
LAST_DAY = TODAY + dt.timedelta(days=14)

MARKER = 'generated: "magi-events"'
# Illegal on some filesystem, or special where Obsidian reads a name back out
# of a link: dropped rather than escaped, because nothing links to a note.
ILLEGAL = '/\\:*?"<>|#^[]'
TITLE_MAX = 80

# The calendar files this script writes carry this PRODID, and it is how one of
# them is recognised afterwards: a stale export is a file with this mark whose
# calendar is gone, and anything else in the folder is somebody else's.
PRODID = "-//magi-events//EN"
# What a PROPFIND asks for: the names the collection holds, for the presence
# check that a hash on its own cannot make.
PROPFIND = b"""<?xml version="1.0" encoding="utf-8"?>
<D:propfind xmlns:D="DAV:"><D:prop><D:resourcetype/></D:prop></D:propfind>
"""
# What MKCALENDAR asks for when the mirror finds the collection missing: a
# displayname of "Canvas" (the name the vault export is named for) and VEVENT as
# the only component it holds.
COLLECTION_BODY = b"""<?xml version="1.0" encoding="utf-8"?>
<C:mkcalendar xmlns:D="DAV:" xmlns:C="urn:ietf:params:xml:ns:caldav">
  <D:set>
    <D:prop>
      <D:displayname>Canvas</D:displayname>
      <C:supported-calendar-component-set>
        <C:comp name="VEVENT"/>
      </C:supported-calendar-component-set>
    </D:prop>
  </D:set>
</C:mkcalendar>
"""
# Radicale stores the WebDAV property that says which components a collection
# may hold under its human-prefixed tag; a collection without it is unrestricted.
COMPONENTS = (
    "C:supported-calendar-component-set",
    "{urn:ietf:params:xml:ns:caldav}supported-calendar-component-set",
)


def bail(message):
    sys.exit("magi-events: " + message)


def warn(message):
    """A source that did not load is worth a journal line, and never an abort."""
    sys.stderr.write("magi-events: " + message + "\n")


def scalar(value):
    """A frontmatter value, always quoted so Obsidian keeps it as text."""
    text = " ".join(str(value).split())
    return '"' + text.replace("\\", "\\\\").replace('"', '\\"') + '"'


def clean(text):
    """A title with everything Obsidian cannot carry in a name gone."""
    raw = str(text).strip()
    return "".join("" if char in ILLEGAL else char for char in raw)


def split_course(summary):
    """Canvas's summary as (title, course): "Quiz 6 [ISM4220 100 19691]" is one quiz."""
    text = str(summary).strip()
    if not text.endswith("]") or "[" not in text:
        return text, ""
    title, _, tag = text.rpartition("[")
    words = tag[:-1].split()
    return title.strip(), words[0] if words else ""


def filename(day, clock, title):
    name = " ".join(title.split()).strip()[:TITLE_MAX].strip() or "untitled"
    when = day.isoformat() + (" " + clock if clock else "")
    return when + " " + name + ".md"


def slug(text):
    """A calendar's name as a file name: lowercase, one dash per unkept run."""
    dashes = "".join(
        char if char.isascii() and char.isalnum() else "-"
        for char in str(text).lower()
    )
    return "-".join(word for word in dashes.split("-") if word) or "calendar"


def holds_events(props):
    """Whether a collection may hold events at all: a Tasks calendar may not.

    Radicale keeps the component set as a comma-joined list under its human
    tag. A collection that does not state one is unrestricted, and the items
    themselves decide; one that states VTODO alone has no event to export.
    """
    for key in COMPONENTS:
        value = props.get(key)
        if value is not None:
            return "VEVENT" in str(value).upper()
    return True


def calendars(source):
    """Yield (name, calendar, series uids, .ics bytes, notes) per collection.

    The calendar and the series list are what the notes are made from; the bytes
    are the whole collection as one file, every VEVENT beside the VTIMEZONEs it
    names. `notes` is false for the one collection whose notes come from another
    source -- the Canvas mirror, whose notes are made from the feed itself -- so
    that collection is exported and not noted. A collection that holds no events
    -- a Tasks calendar -- is not yielded at all, so no empty file is ever
    written for it, and neither is one named in MAGI_EVENTS_SKIP_COLLECTIONS,
    which is not even opened.
    """
    try:
        with os.scandir(source) as listing:
            entries = sorted(listing, key=lambda entry: entry.name)
    except OSError as error:
        bail("cannot read " + source + ": " + str(error))

    for entry in entries:
        props_path = os.path.join(entry.path, ".Radicale.props")
        if not entry.is_dir():
            continue
        if entry.name in SKIP:
            continue  # already in the vault as its originals: nothing to make
        try:
            with open(props_path, encoding="utf-8") as handle:
                props = json.load(handle)
        except FileNotFoundError:
            continue  # a principal or a stray directory, not a collection
        except (OSError, ValueError) as error:
            bail("cannot read " + props_path + ": " + str(error))
        if props.get("tag") != "VCALENDAR":
            continue
        if not holds_events(props):
            continue  # a VTODO-only calendar: nothing here exports as an .ics

        events = []
        # The VTIMEZONEs the collection's events name, one per TZID: the same
        # zone is normally repeated in every item file that uses it.
        zones = {}
        try:
            names = sorted(os.listdir(entry.path))
        except OSError as error:
            bail("cannot read " + entry.path + ": " + str(error))
        for name in names:
            path = os.path.join(entry.path, name)
            if name.startswith(".Radicale"):
                continue
            try:
                with open(path, "rb") as handle:
                    item = icalendar.Calendar.from_ical(handle.read())
            except (FileNotFoundError, IsADirectoryError):
                continue  # Radicale lists files only, and so do we
            except (OSError, ValueError) as error:
                bail("cannot parse " + path + ": " + str(error))
            events.extend(item.walk("VEVENT"))
            for zone in item.walk("VTIMEZONE"):
                tzid = str(zone.get("TZID", ""))
                if tzid and tzid not in zones:
                    zones[tzid] = zone

        merged = icalendar.Calendar()
        merged.add("PRODID", "-//dxflake//magi-events//EN")
        merged.add("VERSION", "2.0")
        uids = [str(event.get("UID", "")) for event in events]
        # A repeated UID means an overridden instance lives in its own item file
        # beside the series it belongs to; the recurrence attributes themselves
        # mark the series' master. Either way the UID is a series, and only a
        # series' occurrences carry a recurrence id.
        series = {uid for uid in uids if uids.count(uid) > 1}
        for event in events:
            if any(
                event.get(key) is not None
                for key in ("RRULE", "RDATE", "RECURRENCE-ID")
            ):
                series.add(str(event.get("UID", "")))
            merged.add_component(event)

        exported = icalendar.Calendar()
        exported.add("PRODID", PRODID)
        exported.add("VERSION", "2.0")
        # Sorted, and before the events, so the same collection is the same
        # bytes run after run: Syncthing is told about a write only when the
        # calendar itself changed.
        for tzid in sorted(zones):
            exported.add_component(zones[tzid])
        for event in events:
            exported.add_component(event)

        yield (
            props.get("D:displayname") or unquote(entry.name),
            merged,
            series,
            exported.to_ical(),
            entry.name != CANVAS_ID,
        )


def fetch(url):
    """The feed's bytes: one request, the standard library only."""
    request = urllib.request.Request(url, headers={"User-Agent": "magi-events"})
    with urllib.request.urlopen(request, timeout=FETCH_TIMEOUT) as response:
        return response.read()


def keep(data):
    """Keep the last good copy, so a failed fetch still has something to read."""
    temporary = CACHE + ".tmp"
    try:
        os.makedirs(os.path.dirname(CACHE), exist_ok=True)
        with open(temporary, "wb") as handle:
            handle.write(data)
        os.replace(temporary, CACHE)
    except OSError as error:
        warn("canvas: cannot cache " + CACHE + ": " + str(error))


def cached():
    """The cached copy of the feed, or None."""
    try:
        with open(CACHE, "rb") as handle:
            return handle.read()
    except OSError:
        return None


def feed(url):
    """The feed's bytes, from a fetch or the cache, or None if there are none."""
    try:
        if time.time() - os.path.getmtime(CACHE) < CACHE_FRESH:
            data = cached()
            if data is not None:
                return data  # polite: a copy this young is not asked for again
    except OSError:
        pass
    data = None
    if url:
        try:
            data = fetch(url)
        except (OSError, ValueError) as error:
            warn("canvas: fetch failed: " + str(error).replace(url, "<feed url>"))
    if data:
        keep(data)
        return data
    return cached()


def canvas_calendar():
    """Canvas's calendar, or None if the feed did not load this run."""
    try:
        with open(URL_FILE, encoding="utf-8") as handle:
            url = handle.read().strip()
    except FileNotFoundError:
        # No feed configured on this box: Canvas is skipped silently.
        return None
    except OSError as error:
        warn("canvas: cannot read " + URL_FILE + ": " + str(error))
        return None
    data = feed(url)
    if data is None:
        warn("canvas: no feed and no cached copy; leaving its notes alone")
        return None
    try:
        return icalendar.Calendar.from_ical(data)
    except (ValueError, KeyError, TypeError):
        # The parser's message quotes the feed's own line, so the feed's text
        # stays out of the journal along with its URL.
        warn("canvas: the feed did not parse; leaving its notes alone")
        return None


# -- the mirror ---------------------------------------------------------------
#
# The feed written back into Radicale, one resource per UID. Everything below
# speaks CalDAV to loopback and nothing else: no URL is ever logged (the feed's
# is a credential and the login is a password), a failure is a journal line
# rather than an exception, and the only thing that decides whether a resource
# is written is the hash of the bytes it would hold.


def authorization():
    """The mirror's login as an Authorization header, or None if unusable."""
    try:
        with open(AUTH_FILE, encoding="utf-8") as handle:
            line = handle.readline().strip()
    except FileNotFoundError:
        warn("canvas mirror: no " + AUTH_FILE + "; not writing to Radicale")
        return None
    except OSError as error:
        warn("canvas mirror: cannot read " + AUTH_FILE + ": " + str(error))
        return None
    user, _, password = line.partition(":")
    if not user or not password:
        warn("canvas mirror: " + AUTH_FILE + ' is not "user:password"')
        return None
    token = base64.b64encode((user + ":" + password).encode("utf-8"))
    return "Basic " + token.decode("ascii")


def resource_url(name):
    """Where one resource lives: the collection, then the name."""
    return CALDAV + "/" + CANVAS_COLLECTION + "/" + name


def resource_name(uid):
    """A UID as a resource name: the characters Radicale and a filesystem keep.

    A name that cannot be the UID itself (a slash, a colon, a leading dot -- and
    Radicale hides those -- or a length over a hundred) carries a short digest of
    the UID instead, so two UIDs never land on one resource.
    """
    kept = "".join(
        char if char.isascii() and (char.isalnum() or char in "._-") else "-"
        for char in uid
    ).strip("-._")[:100]
    if not kept or kept != uid:
        kept += "-" + hashlib.sha256(uid.encode("utf-8")).hexdigest()[:8]
    return kept + ".ics"


def tzids(components):
    """The TZIDs these VEVENTs name: the zones a resource has to carry."""
    found = set()
    for event in components:
        for part in [event] + list(event.subcomponents):
            for value in part.values():
                params = getattr(value, "params", None)
                tzid = params.get("TZID") if params is not None else None
                if tzid:
                    found.add(str(tzid))
    return found


def resource(components, zones):
    """One resource body: these VEVENTs and the VTIMEZONEs they name.

    Only the zones the events themselves name, sorted, so the body is a function
    of the event and its hash means what it says.
    """
    calendar = icalendar.Calendar()
    calendar.add("PRODID", PRODID)
    calendar.add("VERSION", "2.0")
    for tzid in sorted(tzids(components)):
        zone = zones.get(tzid)
        if zone is not None:
            calendar.add_component(deepcopy(zone))
    for event in components:
        calendar.add_component(deepcopy(event))
    return calendar.to_ical()


def grouped(calendar):
    """The feed's VEVENTs by UID, in the order the feed lists them.

    By UID and not by VEVENT: a recurring series and the instances it overrides
    share one UID, CalDAV keeps them in one resource, and Radicale refuses a
    collection that holds the same UID twice. An event with no UID has no name
    to be stored under and is left out.
    """
    by_uid = {}
    for event in calendar.walk("VEVENT"):
        uid = str(event.get("UID", "")).strip()
        if uid:
            by_uid.setdefault(uid, []).append(event)
    return by_uid


def caldav(method, url, auth, data=None):
    """The status of one CalDAV request. Raises OSError if there is no answer."""
    headers = {"Authorization": auth, "User-Agent": "magi-events"}
    if data is not None:
        headers["Content-Type"] = "text/calendar; charset=utf-8"
    request = urllib.request.Request(url, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(request, timeout=FETCH_TIMEOUT) as response:
            return response.status
    except urllib.error.HTTPError as error:
        return error.code  # a status, not a crash: the caller decides


def send(method, url, label, auth, data=None):
    """caldav(), with the label a journal line names instead of the URL.

    None means the server did not answer at all, which is different from any
    status it could have sent.
    """
    try:
        return caldav(method, url, auth, data)
    except (OSError, ValueError) as error:
        warn("canvas mirror: " + method + " " + label + ": " + str(error))
        return None


def listed(auth):
    """The resource names Radicale says the collection holds, or None.

    One PROPFIND, and the reason an item deleted behind the mirror's back comes
    back: a hash on its own would say "already written" about a resource that is
    no longer there. An empty set means the collection holds nothing --
    including the answer for a collection that does not exist yet -- while None
    means the server would not say, and then the hashes are trusted as they are.
    """
    url = CALDAV + "/" + CANVAS_COLLECTION
    headers = {
        "Authorization": auth,
        "User-Agent": "magi-events",
        "Content-Type": "application/xml; charset=utf-8",
        "Depth": "1",
    }
    request = urllib.request.Request(
        url, data=PROPFIND, headers=headers, method="PROPFIND"
    )
    try:
        with urllib.request.urlopen(request, timeout=FETCH_TIMEOUT) as response:
            body = response.read()
    except urllib.error.HTTPError as error:
        if error.code == 404:
            return set()  # no collection yet: nothing in it either
        warn("canvas mirror: cannot list the collection: HTTP " + str(error.code))
        return None
    except (OSError, ValueError) as error:
        warn("canvas mirror: cannot list the collection: " + str(error))
        return None
    try:
        root = xml.etree.ElementTree.fromstring(body)
    except xml.etree.ElementTree.ParseError:
        warn("canvas mirror: cannot read the collection listing")
        return None
    names = set()
    for href in root.iter("{DAV:}href"):
        name = str(href.text or "").rstrip("/").rsplit("/", 1)[-1]
        if name.endswith(".ics"):
            names.add(name)
    return names


def make_collection(auth):
    """Create the Canvas collection, displayname "Canvas", VEVENT only.

    A collection that is already there is the answer wanted here, and Radicale
    says so with 400 (its create raises on an existing path): nothing changes.
    `magi` holds `rw` on the direct children of khoa's principal
    (modules/dendrites/radicale.nix), so the creation is allowed, and the
    displayname is what names the vault's export of it -- `canvas.ics`.
    """
    status = send("MKCALENDAR", CALDAV + "/" + CANVAS_COLLECTION, "collection", auth,
                  COLLECTION_BODY)
    if status is not None and (200 <= status < 300 or status == 400):
        return
    warn("canvas mirror: cannot create the Canvas collection: HTTP " + str(status))


def mirror_state():
    """The uids this mirror wrote and what it wrote, from the state file."""
    try:
        with open(STATE, encoding="utf-8") as handle:
            saved = json.load(handle)
    except FileNotFoundError:
        return {}
    except (OSError, ValueError) as error:
        warn("canvas mirror: cannot read " + STATE + ": " + str(error) + "; starting over")
        return {}
    if not isinstance(saved, dict) or saved.get("collection") != CANVAS_COLLECTION:
        # A state file about some other collection is not about these resources,
        # and nothing it lists may be deleted on its word.
        return {}
    resources = saved.get("resources")
    return resources if isinstance(resources, dict) else {}


def keep_state(resources):
    """Write the state file atomically, so a torn one is never read back."""
    temporary = STATE + ".tmp"
    try:
        os.makedirs(os.path.dirname(STATE), exist_ok=True)
        with open(temporary, "w", encoding="utf-8") as handle:
            json.dump(
                {"collection": CANVAS_COLLECTION, "resources": resources},
                handle,
                indent=0,
                sort_keys=True,
            )
            handle.write("\n")
        os.replace(temporary, STATE)
    except OSError as error:
        warn("canvas mirror: cannot write " + STATE + ": " + str(error))


def mirror(calendar):
    """Write the feed's events into its Radicale collection, over CalDAV.

    Idempotent by construction: a resource whose hash the state file already
    holds is not written, and the collection is listed once per run so that an
    unchanged hash about a resource Radicale no longer holds is written again
    rather than trusted. A run that finds everything unchanged writes nothing,
    fires no storage hook, and the re-run that hook would cause never happens.
    Only a uid the state file lists is ever deleted -- this mirror removes
    nothing it did not create -- and a feed with no events in it deletes nothing
    at all, because an empty semester and a bad fetch look exactly alike from
    here.
    """
    if not CANVAS_COLLECTION:
        return
    events = grouped(calendar)
    if not events:
        # A feed with nothing in it is far more likely to be a bad fetch than a
        # semester without dates: delete nothing on the strength of it.
        warn("canvas mirror: the feed holds no events; leaving the collection alone")
        return
    auth = authorization()
    if auth is None:
        return
    zones = {}
    for zone in calendar.walk("VTIMEZONE"):
        tzid = str(zone.get("TZID", ""))
        if tzid and tzid not in zones:
            zones[tzid] = zone

    wanted = {}
    for uid, components in events.items():
        body = resource(components, zones)
        wanted[uid] = (resource_name(uid), body, hashlib.sha256(body).hexdigest())

    seen = mirror_state()
    # One listing, so a resource deleted behind the mirror's back is written
    # again. None when the server would not say: then the hashes stand alone.
    present = listed(auth)
    kept = {}
    written = 0
    failed = 0
    detail = ""
    made = False  # the collection is created at most once a run
    for uid in sorted(wanted):
        name, body, digest = wanted[uid]
        if seen.get(uid) == digest and (present is None or name in present):
            kept[uid] = digest  # unchanged: no PUT, so no hook, so no re-run
            continue
        status = send("PUT", resource_url(name), name, auth, body)
        if status in (404, 409) and not made:
            # The collection is not there yet: a fresh box, or storage that was
            # recreated. Make it once, and ask again for this same resource.
            made = True
            make_collection(auth)
            status = send("PUT", resource_url(name), name, auth, body)
        if status is not None and 200 <= status < 300:
            kept[uid] = digest
            written += 1
            continue
        failed += 1
        if not detail:
            detail = name + (": HTTP " + str(status) if status else ": no answer")
        if uid in seen:
            kept[uid] = seen[uid]  # what it still holds, so the next run retries

    deleted = 0
    undeleted = 0
    for uid in sorted(set(seen) - set(wanted)):
        name = resource_name(uid)
        status = send("DELETE", resource_url(name), name, auth)
        if status is None or not (200 <= status < 300 or status == 404):
            undeleted += 1
            kept[uid] = seen[uid]  # still listed, so the next run tries again
            continue
        deleted += 1

    keep_state(kept)
    if failed or undeleted:
        warn(
            "canvas mirror: %d of %d events not written (%s), %d stale not deleted"
            % (failed, len(wanted), detail or "no answer", undeleted)
        )
    print(
        "magi-events: %d Canvas events mirrored into %s, %d written, %d deleted"
        % (len(wanted), CANVAS_COLLECTION, written, deleted)
    )


def occurrences(calendar):
    """Every occurrence overlapping the window, recurring series expanded.

    Raises ValueError or KeyError if the calendar will not expand; each caller
    decides whether that ends the run or only that source.
    """
    start = dt.datetime.combine(TODAY, dt.time(0, 0), TZ)
    stop = dt.datetime.combine(LAST_DAY + dt.timedelta(days=1), dt.time(0, 0), TZ)
    query = recurring_ical_events.of(calendar, keep_recurrence_attributes=True)
    return query.between(start, stop)


def local(value):
    """A DTSTART/DTEND value as an instant in America/New_York."""
    if not isinstance(value, dt.datetime):
        return value
    if value.tzinfo is None:  # floating time is this box's own
        return value.replace(tzinfo=TZ)
    return value.astimezone(TZ)


def window_notes(calendar, label, series, source):
    """The notes one calendar should hold in the window, as (sort key, name, content).

    Raises ValueError if the calendar will not expand or an occurrence has no
    DTSTART; each caller decides whether that ends the run or only its source.
    """
    produced = []
    for event in occurrences(calendar):
        uid = str(event.get("UID", ""))
        start = event.get("DTSTART")
        if start is None:
            raise ValueError("event " + uid + ' in "' + label + '" has no DTSTART')
        start = local(start.dt)
        end = event.get("DTEND")
        end = local(end.dt) if end is not None else None
        all_day = not isinstance(start, dt.datetime)

        if all_day:
            last = end or start + dt.timedelta(days=1)
            days = [
                start + dt.timedelta(days=offset)
                for offset in range(max((last - start).days, 1))
            ]
            clock, begin, finish = "", "", ""
        else:
            days = [start.date()]
            clock = start.strftime("%H%M")
            begin = start.strftime("%H:%M")
            finish = end.strftime("%H:%M") if end else ""

        if source == CANVAS:
            title, course = split_course(event.get("SUMMARY", ""))
            # Canvas names an assignment's item event-assignment-<id>; anything
            # else on that feed is an ordinary event.
            kind = "due" if uid.startswith("event-assignment-") else "event"
        else:
            title, course, kind = str(event.get("SUMMARY", "")).strip(), "", "event"
        title = clean(title)
        body = str(event.get("DESCRIPTION", "")).strip()
        recurrence = event.get("RECURRENCE-ID")
        head = ["---", MARKER, "uid: " + scalar(uid)]
        if recurrence is not None and uid in series:
            head.append("recurrence_id: " + scalar(recurrence.dt.isoformat()))
        for day in days:
            if not TODAY <= day <= LAST_DAY:
                continue  # never write a note dated outside the window
            lines = head + [
                "day: " + scalar(day.isoformat()),
                "start: " + scalar(begin),
                "end: " + scalar(finish),
                "all_day: " + scalar("true" if all_day else "false"),
                "title: " + scalar(title),
                "location: " + scalar(event.get("LOCATION", "")),
                "calendar: " + scalar(label),
                "source: " + scalar(source),
                "kind: " + scalar(kind),
                "course: " + scalar(course),
                "---",
            ]
            content = "\n".join(lines) + "\n"
            if body:
                content += "\n" + body + "\n"
            key = (day, clock, title, uid)
            produced.append((key, filename(day, clock, title), content))
    return produced


def radicale_notes():
    """The notes the window should hold from Radicale, and each calendar's .ics.

    The second half is (display name, bytes) per collection, ready to be written
    as one file each. Anything unreadable or unparseable ends the run here,
    before a note or a calendar file is written, deleted or replaced. The Canvas
    collection contributes no note -- the feed makes those -- and is exported
    like every other, which is where `canvas.ics` now comes from.
    """
    produced = []
    exports = []
    for display_name, calendar, series, data, notes in calendars(SOURCE):
        if notes:
            try:
                produced.extend(
                    window_notes(calendar, display_name, series, RADICALE)
                )
            except (ValueError, KeyError) as error:
                bail("cannot expand calendar " + display_name + ": " + str(error))
        exports.append((display_name, data))
    return produced, exports


def canvas_notes(calendar):
    """The notes Canvas should hold from this feed, or None if it did not load."""
    if calendar is None:
        return None
    try:
        return window_notes(calendar, "Canvas", frozenset(), CANVAS)
    except (ValueError, KeyError) as error:
        warn("canvas: cannot expand the feed: " + str(error) + "; keeping its notes")
        return None


def ours(path):
    """Whether an .ics file in the folder is one this script wrote.

    The PRODID is the mark: every calendar file written here carries it, and a
    file somebody else put in the folder does not. Nothing is guessed from the
    name, so a hand-copied `holidays.ics` survives.
    """
    try:
        with open(path, "rb") as handle:
            return PRODID.encode() in handle.read()
    except OSError:
        return False


def write_ics(name, data):
    """Write one calendar file atomically, and only when its bytes changed.

    Returns 1 if it wrote, 0 if the file already held these bytes. The temporary
    file lives in the same folder so os.replace is atomic within a filesystem,
    and carries a dot name so it is never an .ics while it is half written.
    """
    path = os.path.join(CALENDARS, name)
    try:
        with open(path, "rb") as handle:
            if handle.read() == data:
                return 0
    except OSError:
        pass
    temporary = os.path.join(CALENDARS, "." + name + ".tmp")
    try:
        with open(temporary, "wb") as handle:
            handle.write(data)
        os.replace(temporary, path)
    except OSError:
        try:
            os.remove(temporary)
        except OSError:
            pass
        raise
    return 1


def export_calendars(radicale):
    """Write every calendar as a plain .ics file into 02 ◇ BALTHASAR/Calendar/.

    A file is written only when its bytes changed, so Syncthing is told about a
    calendar that actually moved. A file this script wrote for a calendar that
    no longer exists is removed. A collection named in MAGI_EVENTS_SKIP_COLLECTIONS
    is no part of `radicale` at all, so an export a previous run wrote for it is
    removed here by the same rule. Nothing is written from the Canvas feed: the
    Canvas collection is one of `radicale`, so its export -- `canvas.ics` -- is
    the one file, written from the collection and nowhere else.
    """
    try:
        os.makedirs(CALENDARS, exist_ok=True)
    except OSError as error:
        warn("calendars: cannot create " + CALENDARS + ": " + str(error))
        return

    # Two collections whose displaynames slug alike are two files: the first,
    # by directory order, keeps the name and the second moves on to "-2".
    wanted = {}
    for display_name, data in radicale:
        base, counter = slug(display_name), 2
        name = base
        while name + ".ics" in wanted:
            name = base + "-" + str(counter)
            counter += 1
        wanted[name + ".ics"] = data

    written = 0
    for name in sorted(wanted):
        try:
            written += write_ics(name, wanted[name])
        except OSError as error:
            warn("calendars: cannot write " + name + ": " + str(error))

    removed = 0
    try:
        present = sorted(os.listdir(CALENDARS))
    except OSError as error:
        warn("calendars: cannot read " + CALENDARS + ": " + str(error))
        present = []
    for name in present:
        path = os.path.join(CALENDARS, name)
        if name in wanted or not name.endswith(".ics"):
            continue
        if not os.path.isfile(path) or not ours(path):
            continue  # somebody else's file: left exactly as it is
        try:
            os.remove(path)
        except OSError as error:
            warn("calendars: cannot remove " + name + ": " + str(error))
            continue
        removed += 1

    print(
        "magi-events: %d calendars in %s, %d written, %d deleted"
        % (len(wanted), CALENDARS, written, removed)
    )


def marker_of(path):
    """The (marked, day, source) triple of a note on disk.

    A note from before `source` existed counts as Radicale's: Radicale was the
    only source that wrote one.
    """
    try:
        with open(path, encoding="utf-8", errors="replace") as handle:
            text = handle.read()
    except OSError:
        return False, None, RADICALE
    if not text.startswith("---\n"):
        return False, None, RADICALE
    marked, day, source = False, None, RADICALE
    for line in text.splitlines()[1:]:
        if line == "---":
            break
        if line == MARKER:
            marked = True
        elif line.startswith("day: "):
            try:
                day = dt.date.fromisoformat(line[5:].strip().strip('"'))
            except ValueError:
                day = None
        elif line.startswith("source: "):
            source = line[8:].strip().strip('"') or RADICALE
    return marked, day, source


def main():
    # The feed first, and mirrored before Radicale is read back: the export below
    # is made from the storage, so a Canvas collection written after it would be
    # a run behind every time. The mirror never ends the run; it logs and goes on.
    calendar = canvas_calendar()
    if calendar is not None:
        mirror(calendar)

    produced, exports = radicale_notes()
    loaded = {RADICALE}
    from_canvas = canvas_notes(calendar)
    if from_canvas is not None:
        loaded.add(CANVAS)
        produced.extend(from_canvas)

    os.makedirs(TARGET, exist_ok=True)
    # Every note already on disk, read once. A file without the generated
    # marker is somebody else's: it is never overwritten and never deleted.
    on_disk = {}
    for name in sorted(os.listdir(TARGET)):
        path = os.path.join(TARGET, name)
        if name.endswith(".md") and os.path.isfile(path):
            on_disk[name] = marker_of(path)
    protected = {name for name, (marked, _, _) in on_disk.items() if not marked}

    wanted = {}
    for key, name, content in sorted(produced):
        # Two occurrences on one name is normal (two 09:00 standups): number
        # them in the order the sort already fixed, never by directory order.
        # An unmarked file sitting on the name moves it on to the next number.
        base, counter = name, 2
        while name in wanted or name in protected:
            name = base[: -len(".md")] + " (" + str(counter) + ").md"
            counter += 1
        wanted[name] = content

    written = 0
    for name, content in sorted(wanted.items()):
        path = os.path.join(TARGET, name)
        try:
            with open(path, encoding="utf-8") as handle:
                if handle.read() == content:
                    continue
        except OSError:
            pass
        with open(path, "w", encoding="utf-8") as handle:
            handle.write(content)
        written += 1

    removed = 0
    for name, (marked, day, source) in on_disk.items():
        if name in wanted or not marked or day is None:
            continue
        if not TODAY <= day <= LAST_DAY:
            continue  # past notes are history
        if source not in loaded:
            continue  # that source did not load: its notes are left as they are
        os.remove(os.path.join(TARGET, name))
        removed += 1

    print(
        "magi-events: %d notes in %s, %d written, %d deleted"
        % (len(wanted), TARGET, written, removed)
    )

    # After the notes, so an unreadable Radicale still ends the run before a
    # calendar file is written or replaced, exactly as it does for notes.
    export_calendars(exports)


if __name__ == "__main__":
    main()
