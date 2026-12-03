# Zoom, sharing the screen through the portal.
#
# With `enableWaylandShare=false` Zoom captures the screen the X11 way from
# inside XWayland, which Hyprland gives nothing: the share freezes on its first
# frame, and because it never started cleanly Zoom never ends it, so its
# share toolbar stays up after the share is closed. `true` routes the share
# through xdg-desktop-portal-hyprland instead, picker and all.
#
# Zoom rewrites ~/.config/zoomus.conf whenever it likes, so the file stays
# Zoom's: activation sets the one key and leaves every other line alone. A
# linked, read-only file would stop Zoom saving its own settings.
{ pkgs, ... }:
{
  environment.systemPackages = [ pkgs.zoom-us ];

  habit.home =
    {
      lib,
      pkgs,
      config,
      ...
    }:
    let
      seed = pkgs.writeText "zoomus.conf" ''
        [General]
        enableWaylandShare=true
      '';
    in
    {
      home.activation.zoomWaylandShare = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        conf="${config.xdg.configHome}/zoomus.conf"
        if [ ! -e "$conf" ]; then
          run install -Dm644 ${seed} "$conf"
        elif grep -q '^enableWaylandShare=' "$conf"; then
          run sed -i 's/^enableWaylandShare=.*/enableWaylandShare=true/' "$conf"
        else
          run sed -i '/^\[General\]/a enableWaylandShare=true' "$conf"
        fi
      '';
    };
}
