# magi-events: sakaki's calendar generator. A single Python file that used to
# sit beside the host module and run as `python3 <path>`; packaging it keeps the
# unit's command a store path instead of a file in this tree.
#
# The outputs from the same two sources: one Obsidian note per event occurrence
# inside the next two weeks under `02 ◇ BALTHASAR/Events/`, one .ics file per
# calendar under `02 ◇ BALTHASAR/Calendar/`, and the Canvas feed mirrored into a
# Radicale collection over CalDAV so every client of khoa's calendars sees the
# course dates too. A collection named in MAGI_EVENTS_SKIP_COLLECTIONS
# (comma-separated ids, set by the host that runs it) gets neither a note nor an
# .ics: the Lam calendar is one, because its events are already in the vault as
# their originals. The mirror is the only write: it goes to Radicale on loopback
# with a login from a 0600 file outside the store, and it writes only what the
# feed changed, since Radicale's storage hook reruns this script after every
# write.
#
# Only two third-party imports: icalendar parses the items and
# recurring-ical-events expands the recurrences, so the interpreter carries
# exactly those. The mirror's HTTP is urllib from the standard library, because
# a CalDAV write is one PUT or DELETE at a known URL. The writer lints with
# flake8's 79-column default and this script is not formatted to it, so
# `doCheck = false` — the script is left as written rather than re-wrapped to
# satisfy a linter.
{
  writers,
  python3,
}:

writers.writePython3Bin "magi-events" {
  libraries = [
    python3.pkgs.icalendar
    python3.pkgs.recurring-ical-events
  ];
  doCheck = false;
} (builtins.readFile ./magi-events.py)
