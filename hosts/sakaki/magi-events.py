#!/usr/bin/env python3
"""One Obsidian note per calendar event occurrence, inside the next two weeks.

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
TARGET = os.environ.get("MAGI_EVENTS_TARGET", "/home/khoa/Magi/02 ◇ BALTHASAR/Events")
URL_FILE = os.environ.get(
    "MAGI_EVENTS_CANVAS_URL_FILE", "/home/khoa/.config/magi-events/canvas.url"
)
CACHE = os.environ.get(
    "MAGI_EVENTS_CANVAS_CACHE", "/home/khoa/.cache/magi-events/canvas.ics"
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


def calendars(source):
    """Yield (display name, calendar, series uids) for every calendar collection."""
    try:
        with os.scandir(source) as listing:
            entries = sorted(listing, key=lambda entry: entry.name)
    except OSError as error:
        bail("cannot read " + source + ": " + str(error))

    for entry in entries:
        props_path = os.path.join(entry.path, ".Radicale.props")
        if not entry.is_dir():
            continue
        try:
            with open(props_path, encoding="utf-8") as handle:
                props = json.load(handle)
        except FileNotFoundError:
            continue  # a principal or a stray directory, not a collection
        except (OSError, ValueError) as error:
            bail("cannot read " + props_path + ": " + str(error))
        if props.get("tag") != "VCALENDAR":
            continue

        events = []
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

        yield props.get("D:displayname") or unquote(entry.name), merged, series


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
    """Canvas's calendar, or None when it did not load this run."""
    try:
        with open(URL_FILE, encoding="utf-8") as handle:
            url = handle.read().strip()
    except FileNotFoundError:
        return None  # no feed configured on this box: Canvas is skipped silently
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
    """The notes the window should hold from Radicale.

    Anything unreadable or unparseable ends the run here, before a note is
    written or deleted.
    """
    produced = []
    for display_name, calendar, series in calendars(SOURCE):
        try:
            produced.extend(window_notes(calendar, display_name, series, RADICALE))
        except (ValueError, KeyError) as error:
            bail("cannot expand calendar " + display_name + ": " + str(error))
    return produced


def canvas_notes():
    """The notes the window should hold from Canvas, or None if it did not load."""
    calendar = canvas_calendar()
    if calendar is None:
        return None
    try:
        return window_notes(calendar, "Canvas", frozenset(), CANVAS)
    except (ValueError, KeyError) as error:
        warn("canvas: cannot expand the feed: " + str(error) + "; keeping its notes")
        return None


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
    produced = radicale_notes()
    loaded = {RADICALE}
    from_canvas = canvas_notes()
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


if __name__ == "__main__":
    main()
