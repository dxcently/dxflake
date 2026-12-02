# Hyprland, as a compositor — and nothing else.
#
# This file is the `compositor` dendrite's hyprland provider. Its whole job is
# to make a Hyprland session RUN: the compositor package, the Wayland
# environment, the monitors, and the guarded handoff that hands this instance's
# environment to the systemd and D-Bus user managers. A host that selects it
# gets a working, navigable desktop and no opinions.
#
# Everything opinionated is an ecosystem dendrite selected by name. What is
# written against Hyprland itself — keybinds, decoration, autostart, hyprglass —
# lives in this folder beside this file and is named by the hyprland
# aggregation; the compositor-agnostic surfaces (satty) sit at the dendrite
# root and are named by shell. docs/HYPRLAND-SPLIT.md maps
# every old block to its owner.
#
# Nothing here installs a package. Package membership is the shell
# aggregation's, and each ecosystem dendrite carries only what it itself calls.
{ lib, ... }:
{
  config = {
    programs.hyprland = {
      enable = true;
      withUWSM = true;
    };
    # The session a greeter with no picker launches (the strillix greeter names
    # it). This dendrite runs hyprland through UWSM, so the UWSM session is named.
    services.displayManager.defaultSession = lib.mkDefault "hyprland-uwsm";

    habit.home =
      {
        pkgs,
        lib,
        ...
      }:
      let
        # The guarded session handoff. See session-import.nix, and
        # hypr-session-import.sh for why it exists at all.
        sessionImport = import ./session-import.nix { inherit pkgs; };
        inherit (lib.generators) mkLuaInline toLua;
        handoff = "${sessionImport}/bin/hypr-session-import";
      in
      {
        home.sessionVariables.NIXOS_OZONE_WL = "1";

        wayland.windowManager.hyprland = {
          enable = true;
          # Hyprland 0.57 reads only hyprland.lua; the hyprlang parser is gone.
          configType = "lua";
          # ── Session handoff: guarded, not home-manager's ─────────────────────
          # `systemd.enable = false` switches OFF the start and shutdown hooks
          # the HM module would write into hyprland.lua — and ONLY those.
          # Everything they did still happens, from the `hyprland.start` and
          # `hyprland.shutdown` hooks below, through hypr-session-import: the
          # environment import, the target restart, the stop on exit. What
          # changes is that each one now asks Hyprland whether this instance owns
          # the login session first.
          #
          # It has to be done here rather than through an HM option because the
          # generated command is `dbus-update-activation-environment … &&
          # systemctl …` — `systemd.variables` and `systemd.extraCommands` are
          # spliced into the middle of it, so neither can put a condition in
          # front of the part that does the damage.
          #
          # hyprland-session.target is re-declared below, identically, because it
          # is the other thing `systemd.enable` produced and waybar (through
          # graphical-session.target) and the portals are wantedBy it.
          systemd.enable = false;
          xwayland.enable = true;

          settings = {
            # The catch-all fallback. A host's own panels follow it, from its file.
            monitor = [
              {
                output = "";
                mode = "preferred";
                position = "auto";
                scale = "1";
              }
            ];

            env = map (pair: { _args = pair; }) [
              [
                "XCURSOR_SIZE"
                "40"
              ]
              [
                "QT_QPA_PLATFORMTHEME"
                "qt5ct"
              ]
              [
                "WLR_NO_HARDWARE_CURSORS"
                "1"
              ]
              [
                "HYPRLAND_NO_START_WRAPPERS"
                "1"
              ]
            ];

            # FIRST, ahead of everything that needs a session: the environment
            # import and hyprland-session.target, guarded so a nested Hyprland
            # cannot move the real desktop into its own window. Hyprland runs
            # hyprland.lua more than once while it starts, so anything run once
            # hangs off `hyprland.start`, never the top level.
            #
            # `mkBefore` is load-bearing: hyprland-autostart registers its own
            # start hooks into this same list from another file, list
            # definitions concatenate in module order, and handlers run in
            # registration order. tests/session-guard asserts the rendered order.
            #
            # The shutdown hook is the sharper edge: unguarded, closing a NESTED
            # Hyprland stops the real session's target and takes the desktop
            # down with it. `os.execute` waits for it, as `exec-shutdown` did.
            on = lib.mkBefore [
              {
                _args = [
                  "hyprland.start"
                  (mkLuaInline "function() hl.exec_cmd(${toLua { } "${handoff} start"}) end")
                ];
              }
              {
                _args = [
                  "hyprland.shutdown"
                  (mkLuaInline "function() os.execute(${toLua { } "${handoff} stop"}) end")
                ];
              }
            ];
          };
        };

        # ── hyprland-session.target ──────────────────────────────────────────
        # The other half of what `wayland.windowManager.hyprland.systemd.enable`
        # produced, kept verbatim from the home-manager module so that turning
        # its start hook off changes nothing else. This target is the whole
        # session graph on these hosts: it BindsTo graphical-session.target, and
        # waybar, the portals and the Aoide user services all hang off that.
        # Deleting it — not guarding the start hook — would be the change that
        # "disables the HM integration".
        systemd.user.targets.hyprland-session = {
          Unit = {
            Description = "Hyprland compositor session";
            Documentation = [ "man:systemd.special(7)" ];
            BindsTo = [ "graphical-session.target" ];
            Wants = [
              "graphical-session-pre.target"
              # `systemd.enableXdgAutostart = true` was the other setting this
              # dendrite carried; these two lines are what it did.
              "xdg-desktop-autostart.target"
            ];
            After = [ "graphical-session-pre.target" ];
            Before = [ "xdg-desktop-autostart.target" ];
            PropagatesStopTo = [ "graphical-session.target" ];
          };
        };
      };
  };
}
