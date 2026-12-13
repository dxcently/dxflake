# magi-events: sakaki's calendar generator. A single Python file that used to
# sit beside the host module and run as `python3 <path>`; packaging it keeps the
# unit's command a store path instead of a file in this tree.
#
# Two outputs from the same two read-only sources: one Obsidian note per event
# occurrence inside the next two weeks under `02 ◇ BALTHASAR/Events/`, and one
# .ics file per calendar under `02 ◇ BALTHASAR/Calendar/`. A collection named in
# MAGI_EVENTS_SKIP_COLLECTIONS (comma-separated ids, set by the host that runs
# it) gets neither: the Lam calendar is one, because its events are already in
# the vault as their originals.
#
# Only two third-party imports: icalendar parses the items and
# recurring-ical-events expands the recurrences, so the interpreter carries
# exactly those. The writer lints with flake8's 79-column default and this
# script is not formatted to it, so `doCheck = false` — the script is left as
# written rather than re-wrapped to satisfy a linter.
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
