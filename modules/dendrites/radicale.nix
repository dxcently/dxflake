# The htpasswd file is made by hand on the host, outside the nix store, so no
# credential or hash is committed. Nothing authenticates until it exists:
#
#   sudo install -d -m 0750 -o radicale -g radicale /etc/radicale
#   sudo htpasswd -cB /etc/radicale/htpasswd <user>
#   sudo chown radicale:radicale /etc/radicale/htpasswd
#   sudo chmod 0600 /etc/radicale/htpasswd
#
# Three logins share the rules below: khoa, the human whose principal holds the
# calendars; magi, the agents' login; and lam, the Lam Obsidian plugin's own
# login, which edits the server's calendars directly. Each is one htpasswd line
# added the same way, out of band; `lam` in particular needs nothing else.
#
# Rights are file-based instead of `type = "owner_only"` because of the two
# non-owner logins. `magi` may read and write the calendars that are direct
# children of khoa's principal (`khoa/<calendar>`), and it gets nothing else of
# khoa's principal -- not the principal collection itself, not a calendar nested
# deeper. It has its own principal like anyone else and no more.
#
# The grant is `rw`, the same word owner_only uses for a user's own calendars,
# and MKCALENDAR checks `w` against the path being created, not the parent: magi
# and lam can therefore also create a calendar directly under khoa's principal.
# That is a consequence of `rw` rather than a second grant, and it is stated here
# so it is not discovered later. Deleting a calendar is not the same question --
# Radicale asks for `D` on a collection delete when `permit_delete_collection` is
# off, which is the default and what this module leaves alone, and no rule below
# grants `D`. So the calendars that exist cannot be removed by either login even
# though both may write events inside one; deletes of *items* are blocked at
# Melete's policy, not here, so no rule below tells an item delete from a write.
#
# `lam` mirrors magi's write access, because the plugin now edits server
# calendars directly rather than only publishing to its own: it writes
# `lamCalendar` -- the calendar the Lam plugin publishes its own events to
# (below) -- and reads and writes every calendar that is a direct child of
# khoa's principal. What it is given on khoa's principal collection itself is `R`
# and nothing more, so a PROPFIND Depth 1 on /khoa/ lists the calendars lam may
# write; `W` there would be a grant on the container, which no client of lam's
# asks for. Beyond that it reaches nothing of khoa's -- no calendar nested
# deeper. Its own principal is an ordinary login's (`lam`, `lam/<calendar>`),
# which is the last three rules' grant to every authenticated user and what a
# CalDAV client needs before it can discover anything at all; no rule here is
# about lam's own principal.
#
# `lamCalendar` is read-only for everyone but `lam`, khoa included. The vault
# holds those events' originals, so a phone edit made as khoa is a second edit
# of an event that already exists -- that divergence is what this rule
# prevents. magi reads it too rather than writing it, and `magi-events` (see
# hosts/sakaki/default.nix) skips it when it exports calendars into the vault,
# because exporting the originals back into the vault would duplicate them.
#
# `canvasCalendar` is the other way round: it is a mirror of Canvas's own
# calendar feed, written by that same generator (`magi`'s login, over CalDAV on
# loopback) and by nothing else. `magi` holds `rw` there so the mirror can write
# and delete the resources it tracks; khoa and lam hold `r`, because the feed is
# the source and an edit made in a CalDAV client would be overwritten by the
# next run that saw the feed unchanged -- the mirror does not read back what a
# client wrote. It is read-only for exactly the reason `lamCalendar` is: there
# is one writer, and everyone else is looking at what it wrote. Those three
# rules come before the general ones below for the same first-match reason as
# the Lam ones, since `04-lam-write-other-calendars`, `magi` and `calendars`
# would otherwise all give lam or khoa a write here.
#
# `services.radicale.rights` renders this into the store, and the unnumbered
# rules are Radicale 3.9.2's `owner_only` spelled out, so every other login
# keeps today's behaviour: `.+` is the from_file idiom for "an authenticated
# user" (anonymous has an empty name and matches nothing, which is what
# owner_only refuses), `R` is read on a plain collection, `RW` on the principal
# itself, and `rw` on the calendars and address books one level inside it.
#
# Rules are tried first-match-wins in the order the file lists them, and
# nixpkgs' ini generator emits sections in attribute-name order, which is
# lexicographic. So the `01-` to `08-` prefixes carry the order rather than
# describing it: those rules overlap the general ones below -- khoa's Lam
# calendar matches both `02-lam-calendar-read-khoa` and `calendars`, the Canvas
# mirror matches both `05-canvas-read-khoa` and `calendars` -- and the specific
# one has to win. The unnumbered four are still disjoint by construction, as
# they always were.
{ ... }:
let
  # The calendar the Lam Obsidian plugin publishes its own events to. A Radicale
  # collection path is the owner's principal plus the collection's own name, so
  # the last segment here is the id that magi-events skips, in the host that runs
  # it (hosts/sakaki/default.nix). The plugin's events are originals in the vault
  # too, which is why exporting them back would duplicate them.
  lamCalendar = "khoa/417e4ef0-9adf-41b0-8e8c-dc281ebf2ef6";
  # The calendar magi-events mirrors Canvas's feed into, named the same way. The
  # host that runs it is told this whole path as its target
  # (`canvasCalendar` in hosts/sakaki/default.nix), and its displayname,
  # "Canvas", is what names the vault's export of it.
  canvasCalendar = "khoa/d030ee43-e05a-4c2e-bef7-9146cfc2cd39";
in
{
  config = {
    services.radicale = {
      enable = true;
      settings = {
        auth = {
          type = "htpasswd";
          htpasswd_filename = "/etc/radicale/htpasswd";
          htpasswd_encryption = "bcrypt";
        };
        # Radicale runs this one line after every write to storage, in its own
        # sandbox, and the only path it can write is its state directory; the
        # rewrite is what sakaki's magi-events.path watches. A hook that exits
        # non-zero is logged and the client's change still stands.
        storage.hook = "echo magi-events > /var/lib/radicale/collections/magi-trigger";
      };
      rights = {
        # lam's own calendar: only the plugin's login changes it.
        "01-lam-calendar-write" = {
          user = "lam";
          collection = lamCalendar;
          permissions = "rw";
        };
        # ... and everybody who could otherwise write it only reads it.
        "02-lam-calendar-read-khoa" = {
          user = "khoa";
          collection = lamCalendar;
          permissions = "r";
        };
        "03-lam-calendar-read-magi" = {
          user = "magi";
          collection = lamCalendar;
          permissions = "r";
        };
        # The Canvas mirror: magi's is the only pen, since the feed is the only
        # source and the mirror deletes what the feed no longer holds.
        "04-canvas-write-magi" = {
          user = "magi";
          collection = canvasCalendar;
          permissions = "rw";
        };
        # ... and a person reads it, without a write that the next mirror run
        # would not know about and could not keep.
        "05-canvas-read-khoa" = {
          user = "khoa";
          collection = canvasCalendar;
          permissions = "r";
        };
        "06-canvas-read-lam" = {
          user = "lam";
          collection = canvasCalendar;
          permissions = "r";
        };
        # Every other calendar directly under khoa's principal: lam reads and
        # writes these, the same grant `magi` has.
        "07-lam-write-other-calendars" = {
          user = "lam";
          collection = "khoa/[^/]+";
          permissions = "rw";
        };
        # The principal collection itself, only so /khoa/ lists its calendars.
        # Discovery, not a grant on the container: `R`, never `W`.
        "08-lam-read-principal" = {
          user = "lam";
          collection = "khoa";
          permissions = "R";
        };
        magi = {
          user = "magi";
          collection = "khoa/[^/]+";
          permissions = "rw";
        };
        root = {
          user = ".+";
          collection = "";
          permissions = "R";
        };
        principal = {
          user = ".+";
          collection = "{user}";
          permissions = "RW";
        };
        calendars = {
          user = ".+";
          collection = "{user}/[^/]+";
          permissions = "rw";
        };
      };
    };
  };
}
