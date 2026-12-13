# magi-events: sakaki's calendar generator. A single Python file that used to
# sit beside the host module and run as `python3 <path>`; packaging it keeps the
# unit's command a store path instead of a file in this tree.
#
# The outputs from the same two sources: one .ics file per Radicale collection
# under `02 ◇ BALTHASAR/Calendar/`, and the Canvas feed mirrored into a Radicale
# collection over CalDAV so every client of khoa's calendars sees the course
# dates too. A collection named in MAGI_EVENTS_SKIP_COLLECTIONS (comma-separated
# ids, set by the host that runs it) gets no .ics: the Lam calendar is one,
# because its events are already in the vault as their originals. The mirror is
# the only write: it goes to Radicale on loopback with a login from a 0600 file
# outside the store, and it writes only what the feed changed, since Radicale's
# storage hook reruns this script after every write.
#
# The per-occurrence Markdown notes this generator used to write into
# `02 ◇ BALTHASAR/Events/` are gone -- the Lam plugin shows the calendar in the
# vault now -- so the only third-party import left is icalendar, which parses
# the items and builds each export. The mirror's HTTP is urllib from the
# standard library, because a CalDAV write is one PUT or DELETE at a known URL.
# The writer lints with flake8's 79-column default and this script is not
# formatted to it, so `doCheck = false` — the script is left as written rather
# than re-wrapped to satisfy a linter.
{
  writers,
  python3,
}:

writers.writePython3Bin "magi-events" {
  libraries = [
    python3.pkgs.icalendar
  ];
  doCheck = false;
} (builtins.readFile ./magi-events.py)
