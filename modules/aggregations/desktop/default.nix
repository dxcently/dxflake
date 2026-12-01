# desktop — a graphical session.
#
# The platform a session runs on: audio, fonts, input methods, portals, a
# terminal and a file manager. Login is a greeter slot (modules/default.nix),
# not this aggregation's. The applications a person works in are the `apps`
# aggregation, so a host can take a working session without them; the session's
# own surfaces are the `shell` aggregation, which is why chiyo can take this one
# and let Aoide draw the rest.
{
  description = "A graphical session: audio, fonts, input methods, portals.";

  system = {
    members = [
      "desktop-hardware"
      "fcitx5"
      "flatpak"
      "fonts"
      "kitty"
      "pipewire"
      "printing"
      "thunar"
      "xserver"

      # The session's own tools, one catalogue entry per package.
      "wireplumber"
      "pavucontrol"
      "playerctl"
      "ffmpegthumbnailer"
      "grim"
      "slurp"
    ];

    module =
      { pkgs, ... }:
      {
        programs.nm-applet.enable = true;

        # Flatpak/portal plumbing — a desktop concern, not the universal floor.
        # Hyprland adds its own portal on top when that aggregation is present.
        xdg.portal = {
          enable = true;
          extraPortals = [ pkgs.xdg-desktop-portal-gtk ];
        };

        # Gaming and electron want a high mmap count; shared by every desktop.
        boot.kernel.sysctl."vm.max_map_count" = 2147483642;
      };
  };

  home.members = [
    "cheatsheet"
    "composekey"
    "gtk"
    "qt"
  ];
}
