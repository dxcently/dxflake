# hyprland-autostart — what the session launches once it is up.
#
# The compositor provider starts the session; this starts the things that live
# in it. Split out because "which programs come up with my desktop" is the most
# host-specific question in the whole Hyprland stack, and answering it
# differently should not mean forking the compositor.
#
# The guarded session handoff is NOT here. It is a `hyprland.start` hook too,
# but it is the compositor's own bootstrap and must run FIRST — see
# modules/dendrites/compositor/hyprland/hyprland.nix, which pins it with
# `lib.mkBefore` ahead of everything in this list. tests/session-guard asserts
# that ordering against the rendered config, so it cannot drift back.
{
  habit.home =
    {
      pkgs,
      osConfig,
      lib,
      ...
    }:
    let
      # Aoide's Quickshell is a SURFACE owner: once it runs it draws the
      # bar, the wallpaper, the launcher, the OSD and the notification notifications
      # itself. dxflake's own waybar + awww draw the same surfaces, so on a host
      # that selects the quickshell lane they must stand down or both stacks
      # paint at once — two bars layered, two wallpapers racing the same output.
      #
      # Keyed on the `strillix.quickshell.enable` fact, never on a host name. Read
      # through `osConfig` because the fact is a NixOS option and this is the
      # home half.
      aoideQuickshell = osConfig.strillix.quickshell.enable;
    in
    {
      # This dendrite's own dependency, not free-floating membership: the
      # `systemctl --user start` below is its only caller, and the unit it
      # starts ships inside the package.
      home.packages = [ pkgs.hyprpolkitagent ];

      # The wallpaper + bar block is spliced in place (not appended) so that
      # with `aoideQuickshell` off the list is character-for-character what it
      # was before the Quickshell seam existed — order included. awww-daemon leaves with
      # its two `img` calls: nothing else drives it, and a daemon with no image
      # to hold is just a process sitting on the Quickshell wallpaper surface's
      # output.
      #
      # One `hyprland.start` hook per program, registered after the provider's
      # session handoff, so each runs once per session and in this order.
      wayland.windowManager.hyprland.settings.on =
        map
          (cmd: {
            _args = [
              "hyprland.start"
              (lib.generators.mkLuaInline "function() hl.exec_cmd(${lib.generators.toLua { } cmd}) end")
            ];
          })
          (
            [
              "systemctl --user start hyprpolkitagent"
              "nm-applet --indicator"
              "systemd"
            ]
            ++ lib.optionals (!aoideQuickshell) [
              "awww-daemon"
              "awww img -o DP-1 ~/dxflake/wallpapers/hero.webp"
              "waybar"
            ]
            ++ [
              "wl-paste --type text --watch cliphist store"
              "wl-paste --type image --watch cliphist store"
              "fcitx5"
            ]
          );
    };
}
