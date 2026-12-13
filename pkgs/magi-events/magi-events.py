#!/usr/bin/env python3
"""One Obsidian note per calendar event occurrence, inside the next two weeks,
and each whole calendar as a plain .ics beside them.

Two sources, both read-only.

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

Beside the notes, the same two sources are written as plain calendar files into
`02 ◇ BALTHASAR/Calendar/` in the same vault, for the tools that read a calendar
rather than a note per occurrence. One file per Radicale collection: every
VEVENT it holds -- a series and its overrides together, RRULE, EXDATE and
RECURRENCE-ID exactly as stored -- under one VCALENDAR whose PRODID is this
generator's, with the VTIMEZONE components those events name, one per TZID. It
is named for the collection's displayname, lowercased and slugified, so
"Personal" is `personal.ics`; the Canvas feed is `canvas.ics`, written as it
arrived. A collection whose supported components are VTODO alone (a Tasks
calendar) has no events to export and gets no file. A collection named in
`MAGI_EVENTS_SKIP_COLLECTIONS` is left out of both outputs, notes included:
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

The paths below are the unit's; the environment overrides exist so the test
fixture can drive this same code.
"""

import datetime as dt
import json
import os
import sys
import time
import urllib.request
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
CANVAS_ICS = "canvas.ics"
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
    """Yield (name, calendar, series uids, .ics bytes) for every calendar collection.

    The calendar and the series list are what the notes are made from; the bytes
    are the whole collection as one file, every VEVENT beside the VTIMEZONEs it
    names. A collection that holds no events -- a Tasks calendar -- is not
    yielded at all, so no empty file is ever written for it, and neither is one
    named in MAGI_EVENTS_SKIP_COLLECTIONS, which is not even opened.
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
    """Canvas's calendar and the bytes it came from, or (None, None)."""
    try:
        with open(URL_FILE, encoding="utf-8") as handle:
            url = handle.read().strip()
    except FileNotFoundError:
        # No feed configured on this box: Canvas is skipped silently.
        return None, None
    except OSError as error:
        warn("canvas: cannot read " + URL_FILE + ": " + str(error))
        return None, None
    data = feed(url)
    if data is None:
        warn("canvas: no feed and no cached copy; leaving its notes alone")
        return None, None
    try:
        return icalendar.Calendar.from_ical(data), data
    except (ValueError, KeyError, TypeError):
        # The parser's message quotes the feed's own line, so the feed's text
        # stays out of the journal along with its URL.
        warn("canvas: the feed did not parse; leaving its notes alone")
        return None, None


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
    before a note or a calendar file is written, deleted or replaced.
    """
    produced = []
    exports = []
    for display_name, calendar, series, data in calendars(SOURCE):
        try:
            produced.extend(window_notes(calendar, display_name, series, RADICALE))
        except (ValueError, KeyError) as error:
            bail("cannot expand calendar " + display_name + ": " + str(error))
        exports.append((display_name, data))
    return produced, exports


def canvas_notes():
    """The notes Canvas should hold, and the feed's own bytes; (None, None) if it
    did not load this run."""
    calendar, data = canvas_calendar()
    if calendar is None:
        return None, None
    try:
        return window_notes(calendar, "Canvas", frozenset(), CANVAS), data
    except (ValueError, KeyError) as error:
        warn("canvas: cannot expand the feed: " + str(error) + "; keeping its notes")
        return None, None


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


def export_calendars(radicale, canvas):
    """Write every calendar as a plain .ics file into 02 ◇ BALTHASAR/Calendar/.

    A file is written only when its bytes changed, so Syncthing is told about a
    calendar that actually moved. A file this script wrote for a calendar that
    no longer exists is removed -- Canvas included only when the feed loaded,
    exactly as its notes are. A collection named in MAGI_EVENTS_SKIP_COLLECTIONS
    is no part of `radicale` at all, so an export a previous run wrote for it is
    removed here by the same rule.
    """
    try:
        os.makedirs(CALENDARS, exist_ok=True)
    except OSError as error:
        warn("calendars: cannot create " + CALENDARS + ": " + str(error))
        return

    # The feed's name is fixed, so it is claimed first: a Radicale calendar that
    # slugs to the same name moves on to "canvas-2.ics".
    wanted = {}
    if canvas is not None:
        wanted[CANVAS_ICS] = canvas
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
    produced, exports = radicale_notes()
    loaded = {RADICALE}
    from_canvas, canvas = canvas_notes()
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
    # calendar file is written or replaced, exactly as it does for notes. A
    # Canvas that did not load contributes no bytes, so its file is left alone.
    export_calendars(exports, canvas)


if __name__ == "__main__":
    main()
