#!/usr/bin/env python3
"""One Obsidian note per calendar event occurrence, inside the next two weeks.

Reads Radicale's storage directly instead of talking CalDAV: the collections are
one directory per collection under the user's collection-root folder, one file
per item, `.Radicale.props` carrying the collection's `tag` and `D:displayname`.
This process runs as khoa with the radicale group for this unit only, and the
storage is umasked 0027, so the files are group-readable and never written here.

Behaviour worth knowing before editing:

  * The window is today 00:00 through the end of today+14, in America/New_York.
    Days outside it are never written and never deleted: yesterday's notes stay
    as history.
  * A day with no event gets no note at all -- never an empty placeholder --
    and a note produced earlier is deleted only while today is inside its
    `day`, and only if its frontmatter says `generated: "magi-events"`.
  * An unreadable or unparseable source aborts the run before anything is
    written or deleted, so a broken export cannot erase the vault's notes.

The two paths below are the unit's; the environment overrides exist so the
test fixture can drive this same code.
"""

import datetime as dt
import json
import os
import sys
from urllib.parse import unquote
from zoneinfo import ZoneInfo

import icalendar
import recurring_ical_events

SOURCE = os.environ.get(
    "MAGI_EVENTS_SOURCE", "/var/lib/radicale/collections/collection-root/khoa"
)
TARGET = os.environ.get("MAGI_EVENTS_TARGET", "/home/khoa/Magi/02 ◇ BALTHASAR/Events")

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


def scalar(value):
    """A frontmatter value, always quoted so Obsidian keeps it as text."""
    text = " ".join(str(value).split())
    return '"' + text.replace("\\", "\\\\").replace('"', '\\"') + '"'


def title_of(event):
    """The event's SUMMARY with everything Obsidian cannot carry in a name gone."""
    raw = str(event.get("SUMMARY", "")).strip()
    return "".join("" if char in ILLEGAL else char for char in raw)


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


def occurrences(calendar, label):
    """Every occurrence overlapping the window, recurring series expanded."""
    start = dt.datetime.combine(TODAY, dt.time(0, 0), TZ)
    stop = dt.datetime.combine(LAST_DAY + dt.timedelta(days=1), dt.time(0, 0), TZ)
    try:
        query = recurring_ical_events.of(calendar, keep_recurrence_attributes=True)
        return query.between(start, stop)
    except (ValueError, KeyError) as error:
        bail("cannot expand calendar " + label + ": " + str(error))


def local(value):
    """A DTSTART/DTEND value as an instant in America/New_York."""
    if not isinstance(value, dt.datetime):
        return value
    if value.tzinfo is None:  # floating time is this box's own
        return value.replace(tzinfo=TZ)
    return value.astimezone(TZ)


def notes(source):
    """The notes the window should hold, as (sort key, name, content)."""
    produced = []
    for display_name, calendar, series in calendars(source):
        for event in occurrences(calendar, display_name):
            uid = str(event.get("UID", ""))
            start = event.get("DTSTART")
            if start is None:
                bail("event " + uid + ' in "' + display_name + '" has no DTSTART')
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

            title = title_of(event)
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
                    "calendar: " + scalar(display_name),
                    "---",
                ]
                content = "\n".join(lines) + "\n"
                if body:
                    content += "\n" + body + "\n"
                key = (day, clock, title, uid)
                produced.append((key, filename(day, clock, title), content))
    return produced


def marker_of(path):
    """The (marked, day) pair of a note on disk, or (False, None)."""
    try:
        with open(path, encoding="utf-8", errors="replace") as handle:
            text = handle.read()
    except OSError:
        return False, None
    if not text.startswith("---\n"):
        return False, None
    marked, day = False, None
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
    return marked, day


def main():
    produced = notes(SOURCE)

    os.makedirs(TARGET, exist_ok=True)
    wanted = {}
    for key, name, content in sorted(produced):
        # Two occurrences on one name is normal (two 09:00 standups): number
        # them in the order the sort already fixed, never by directory order.
        base, counter = name, 2
        while name in wanted:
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
    for name in sorted(os.listdir(TARGET)):
        path = os.path.join(TARGET, name)
        if not name.endswith(".md") or name in wanted or not os.path.isfile(path):
            continue
        marked, day = marker_of(path)
        if not marked or day is None or not TODAY <= day <= LAST_DAY:
            continue  # past notes are history, and unmarked files are not ours
        os.remove(path)
        removed += 1

    print(
        "magi-events: %d notes in %s, %d written, %d deleted"
        % (len(wanted), TARGET, written, removed)
    )


if __name__ == "__main__":
    main()
