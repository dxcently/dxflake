# The htpasswd file is made by hand on the host, outside the nix store, so no
# credential or hash is committed. Nothing authenticates until it exists:
#
#   sudo install -d -m 0750 -o radicale -g radicale /etc/radicale
#   sudo htpasswd -cB /etc/radicale/htpasswd <user>
#   sudo chown radicale:radicale /etc/radicale/htpasswd
#   sudo chmod 0600 /etc/radicale/htpasswd
#
# Rights are file-based instead of `type = "owner_only"` because of exactly one
# login: `magi` is the agents' login. It may read and write items in the
# calendars that are direct children of khoa's principal (`khoa/<calendar>`),
# and it gets nothing else of khoa's principal -- not the principal collection
# itself, not a calendar nested deeper. It has its own principal like anyone
# else and no more. Deletes by magi are blocked at Melete's policy, not here, so
# no rule below tells a delete from a write.
#
# The grant is `rw`, the same word owner_only uses for a user's own calendars,
# and MKCALENDAR checks `w` too: magi can therefore also create a calendar under
# khoa's principal. That is a consequence of `rw` rather than a second grant,
# and it is stated here so it is not discovered later.
#
# `services.radicale.rights` renders this into the store, and the second and
# third rules are Radicale 3.9.2's `owner_only` spelled out, so every other
# login keeps today's behaviour: `.+` is the from_file idiom for "an
# authenticated user" (anonymous has an empty name and matches nothing, which
# is what owner_only refuses), `R` is read on a plain collection, `RW` on the
# principal itself, and `rw` on the calendars and address books one level
# inside it. Rules are tried first-match-wins, but nixpkgs' ini generator emits
# sections in attribute order, so the set below is disjoint by construction
# rather than by ordering: no path matches two of them.
{ ... }:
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
