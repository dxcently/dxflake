# osaka — the workstation. Selection first, then this host's own platform
# settings; the shared user is attached, not copied.
{
  pkgs,
  lib,
  config,
  username,
  ...
}:
{
  # The rice carries the theme (palette + component tiers) and nothing else —
  # host-agnostic by contract, so this one line is the whole rice swap.
  habit.rice.declared = "barcarolle";
  # Built in, not performed. Each switch refreshes these rices' copies in the
  # runtime rices (`strx rice refresh`: repo changes reach the files the
  # machine never edited); staging one is a row in the bar's RICE menu or
  # `strx rice mode stage <rice>`.
  habit.rice.available = [
    "cadenza"
    "etude"
    "fugue"
    "nocturne"
    "quodlibet"
    "sonata"
  ];

  habit.aggregation = {
    nucleus.enable = true;
    aoide.enable = true;
    network.enable = true;
    desktop.enable = true;
    apps.enable = true;
    gaming.enable = true;
    offsec.enable = true;
    shell = {
      enable = true;
      compositor.provider = "hyprland";
    };
  };

  habit.dendrites = {
    aoide.enable = true;
    stylix.enable = true;
    # Aoide's lanes over dxflake's own paint: the Quickshell surface (bar, dock,
    # launcher, OSD, wallpaper, notifications; the strillix runtime and its
    # shellbridge arrive through those providers), the dunst daemon behind the notifications (the shell aggregation ships only the
    # package, so no second daemon), and Aoide's stylix lane for colours
    # (the stylix dendrite keeps fonts, cursors, icons). Aoide's compositor lane stays
    # unselected so dxflake's Hyprland is the only compositor writer.
    quickshell.enable = true;
    dunst.enable = true;
    aoide-stylix.enable = true;
    autopsy.enable = true;
    bonsai.enable = true;
    claude-code.enable = true;
    claude-desktop.enable = true;
    eidolon.enable = true;
    # Radeon. The intel provider is never imported on this box.
    gpu = {
      enable = true;
      provider = "amd";
    };
    gpu-screen-recorder.enable = true;
    handy.enable = true;
    lock = {
      enable = true;
      provider = "hyprlock";
    };
    inference.enable = true;
    k3b.enable = true;
    lact.enable = true;
    dmemcg-booster.enable = true;
    kimi-cli.enable = true;
    nas-mounts.enable = true;
    # Codex + the ChatGPT desktop, from dxflake's own dendrite. This replaces
    # `aoide.openai.enable`, which made installing two applications depend on
    # an Aoide option surface.
    openai.enable = true;
    openrazer.enable = true;
    # ROS 2 on the workstation too (chiyo carries the same dendrite): the CLI
    # tools, the ros.cachix.org substituter and the DDS port range, no service.
    ros.enable = true;
    syncthing.enable = true;
    snowglobe.enable = true;
    virtualisation.enable = true;
    comin.enable = true;
    postgresql.enable = true;
  };

  habit.users.khoa = {
    definition = ../../users/khoa.nix;
    home.enable = true;
    # The person, not the machine: these groups contribute home halves.
    aggregation = {
      desktop.enable = true;
      apps.enable = true;
      # The Hyprland-only half of the desktop (keybinds, decoration, autostart,
      # hyprglass). Separate from `shell` so a host on another compositor never
      # evaluates it — see modules/aggregations/hyprland/default.nix.
      hyprland.enable = true;
      shell.enable = true;
    };
    dendrites.pi-coding-agent.enable = true;
  };

  imports = [ ./hardware.nix ];
  # Says on the desktop when comin has switched to a new main commit.
  services.comin.desktop.enable = true;
  # Build machine for the hosts that select osaka-builder. Each client's
  # nix-daemon signs in with its own SSH host key, so no new secret exists.
  users.users.nixremote = {
    isSystemUser = true;
    group = "nixremote";
    shell = pkgs.bashInteractive;
    openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIA+D5ugzZE3y6ex8tMVNWvGcBruvb619tbNnwyIp/FSJ chiyo"
    ];
  };
  users.groups.nixremote = { };
  nix.settings.trusted-users = [ "nixremote" ];
  # The pairing popup (Aoide task #135). Raises the typed-code dialog the
  # moment an inbound pairing request parks, instead of it waiting in a
  # terminal for someone to go looking. The unit's gate is
  # `a2a.enable && pairingPopup` — a graphical session and a dialog binary,
  # not Aoide's shell — so it fires here on the zenity path regardless of
  # the quickshell lane.
  aoide.a2a = {
    spawnAgent = "claude";
    spawnPath = [ pkgs.claude-code ];
    discoveryAdvertise = true;
    pairingPopup = true;
  };
  # Secrets broker (Aoide workstream #58; the aoide dendrite enables it):
  # own uid behind a socket-only door, TOTP-gated. The operator joins the
  # access group; enrollment is a separate, User-initiated act — never part
  # of the switch.
  aoide.secrets.members = [ "khoa" ];

  # The dev checkout is ~/aoide here; the option's default is ~/Aoide, which
  # does not exist on this box. It becomes AOIDE_FLAKE_ROOT on aoided and the
  # shellbridge, and `strx preview` and `strx rice declare` refuse a missing one.
  aoide.checkout = "/home/${username}/aoide";
  # The file `strx rice declare --host` and the Declare button rewrite.
  strillix.hostConfig = "/home/${username}/dxflake/hosts/osaka/default.nix";
  # The rotated HDMI-A-1 took the greeter; the greeter belongs on DP-1.
  strillix.greeter.output = "DP-1";

  # ── Aoide's face, laid over dxflake's own paint ───────────────────────────
  # The quickshell lane composes with dxflake's own Hyprland + Stylix
  # dendrites: it needs nothing but graphical-session.target and a compositor
  # that exports WAYLAND_DISPLAY/HYPRLAND_INSTANCE_SIGNATURE, which the
  # compositor dendrite already provides. Colours follow the theme through
  # Aoide's stylix lane while the stylix dendrite keeps fonts/cursors/icons.
  #
  # Deselecting the quickshell lane turns off the waybar/awww/rofi stand-down in
  # modules/dendrites/compositor/hyprland/, which keys on `strillix.quickshell.enable`,
  # so those come back, and aoided anchors on default.target again. It does not
  # give back the bar, launcher and powermenu slots: the declared rice (barcarolle)
  # pins them to strillix, so a revert needs a rice that does not pin them.
  #
  # With the lane on, aoided and the A2A door are `partOf`
  # graphical-session.target — the door lives and dies with the desktop
  # session rather than with the boot.

  # ── Cover art: the venue's own ground ────────────────────────────────────
  # Both nocturne and sonata leave the cover note null on purpose ("no cover"
  # → the lane paints a deterministic solid from palette.bg), and with
  # dxflake's awww calls now stood down there is nothing else drawing a
  # desktop image — that is why the wallpaper read as broken rather than as a
  # chosen flat ground. This bakes osaka's own image as an immutable store
  # path, which is the seam that SURVIVES a rebuild: the live alternative,
  # $STRILLIX_ROOT/stage/wallpaper.json, is runtime state nothing re-seeds (StrillixWallpaper.
  # qml's own header names "background gone after rebuild" as the bug the
  # baked path exists to fix).
  #
  # mkForce is load-bearing: sonata assigns this option null at normal
  # priority, so a plain assignment would collide. Scoped to sonata, so a rice
  # with cover art of its own (barcarolle) keeps it.
  strillix.theme.wallpaper = lib.mkIf (config.strillix.rice == "sonata") (
    lib.mkForce ../../wallpapers/hero.webp
  );

  # Rosé Pine (modules/aggregations/shell/palette.nix) over sonata, in the
  # override tier rather than theme.json: the rice itself is shared. The
  # palette is read from the file, not restated here, so this
  # host and chiyo are the same sixteen colours; a host that wants its own
  # accent back states that one slot (`strillix.theme.override.base16.base0F = …`)
  # and the rest stays the palette's.
  strillix.theme.override = lib.mkIf (
    config.strillix.rice == "sonata"
  ) (import ../../modules/aggregations/shell/palette.nix).override;
  # sonata is opaque here. It has no terminalOpacity opinion, and Aoide
  # answers "no opinion" with its own 0.86 on every `rice stage`, so the venue
  # states one. Scoped to sonata: a rice with an opinion of its own (cadenza's
  # 0.7) owns it, and this then defines nothing for it to collide with.
  # Aoide's seed publishes the value as $STRILLIX_ROOT/declared/terminal-opacity.conf,
  # which covers a box that has never staged. A re-stage of sonata reads the
  # declared twin ($STRILLIX_ROOT/declared/theme.json), which carries no geometry yet,
  # so it honours this only once Aoide carries geometry into that twin. Until
  # then a re-stage of sonata writes Aoide's 0.86.
  strillix.theme.geometry.terminalOpacity = lib.mkIf (config.strillix.rice == "sonata") 1.0;
  stylix.polarity = "dark";
  # Keep the serif look, with a fixed-width face for terminals and code.
  stylix.fonts = {
    monospace = lib.mkForce {
      package = pkgs.cm_unicode;
      name = "CMU Typewriter Text";
    };
    serif = lib.mkForce {
      package = pkgs.libertine;
      name = "Linux Libertine O";
    };
    sansSerif = lib.mkForce {
      package = pkgs.libertine;
      name = "Linux Libertine O";
    };
  };

  # ── Host wallpapers ─────────────────────────────────────────────────────
  # The wallpaper picker reads Strillix's `$STRILLIX_ROOT/wallpapers`, a plain
  # user-writable library the user fills. This host links nothing into it, so
  # the picker's grid is whatever the user has put there.
  #
  # The baked cover above stays the DEFAULT ground that survives a rebuild.
  home-manager.users.${username} = {
    # LibreWolf opens once at login on workspace 1, through the librewolf
    # dendrite's launcher so a lock left by a crash is cleared first.
    wayland.windowManager.hyprland.settings = {
      # osaka runs a sideways-T: the horizontal AOC meets the middle of the rotated
      # Samsung. The Samsung is 1080x1920 after transform 3 and stays anchored at
      # 1920x0, so the AOC (1080 tall) is dropped by (1920-1080)/2 = 420 to center
      # its full right edge inside the tall panel; otherwise only the top ~half of
      # the shared edge is crossable. Panels are pinned by description so geometry
      # survives a DP/HDMI port swap. The AOC runs FreeSync for fullscreen only
      # (vrr 2), so the desktop never flickers.
      monitor = lib.mkAfter [
        {
          output = "desc:AOC 24G1WG4 0x000391EC";
          mode = "1920x1080@144";
          position = "0x420";
          scale = "1";
          vrr = 2;
        }
        {
          output = "desc:Samsung Electric Company C24F390 HCNN907588";
          mode = "1920x1080@60";
          position = "1920x0";
          scale = "1";
          transform = 3;
        }
      ];
      workspace_rule = lib.mkAfter [
        {
          workspace = "n";
          monitor = "HDMI-A-1";
          default = true;
        }
        {
          workspace = "special:discord";
          monitor = "HDMI-A-1";
        }
        {
          workspace = "2";
          monitor = "HDMI-A-1";
          persistent = true;
        }
        # Every workspace on the vertical monitor uses the scrolling layout. The
        # rule keys off the HDMI-A-1 connector because m[] selectors cannot hold a
        # spaced description.
        {
          workspace = "m[HDMI-A-1]";
          layout = "scrolling";
        }
      ];
      on = lib.mkAfter [
        {
          _args = [
            "hyprland.start"
            (lib.generators.mkLuaInline ''function() hl.exec_cmd("librewolf-launch --name librewolf", { workspace = "1" }) end'')
          ];
        }
      ];
    };
    # ANSI bright black is secondary text (e.g. nom's elapsed-time labels).
    # Override the template's base02 surface shade with muted ink. Ordered
    # after the kitty dendrite's include block, whose staged file carries that
    # same base02 line. That holds for a NEW kitty instance only: a live stage
    # pushes the staged colours to the windows already open and resets slot 8
    # there.
    programs.kitty.extraConfig = lib.mkOrder 1600 ''
      color8 #${config.lib.stylix.colors.base04}
    '';
    # snowglobe on the local disk for now; storage.mode = "partition" plus
    # snowglobe.host.storage.device once the WD partition exists.
    snowglobe = {
      enable = true;
      budget.mem = 40960;
      # sakaki's snowglobed in this UI, through an ssh tunnel (a stopgap until aoide's gate carries it).
      peers = [ "sakaki" ];
      # ~/snowglobe is the snowglobe repo here; drop folders are off inside a git tree.
      filesDir = "/home/khoa/snowglobe-files";
      # VMs composed from this flake's dendrites, groups and vms/ presets (summon --dendrite/--group/--preset).
      registry = "git+file:///home/khoa/dxflake?ref=main";
    };
  };
  dx.nas-mounts.mounts."/mnt/kaori-media".export = "/volume1/media";
  # An upstream package fix for this nixpkgs pin. Osaka is the only
  # consumer, so the overlay lives here rather than in nucleus.
  #
  # soundconverter 4.0.6 breaks under Python 3.14 (tests/test.py does
  # args[1:] on a None argv); skip the install-check.
  nixpkgs.overlays = [
    (final: prev: {
      soundconverter = prev.soundconverter.overrideAttrs (_: {
        doInstallCheck = false;
      });
    })
  ];
  # This host's own additions to the shared list. The overlay above fixes
  # one of them, host-locally.
  habit.dendrites.soundconverter.enable = true;
  habit.dendrites.udiskie.enable = true;
  habit.dendrites.filezilla.enable = true;
  habit.dendrites.filelight.enable = true;
  habit.dendrites.tor-browser.enable = true;
  habit.dendrites.librewolf.enable = true;
  habit.dendrites.globalprotect.enable = true;
  habit.dendrites.stremio-linux-shell.enable = true;
  boot = {
    initrd.kernelModules = [ "nvme" ];
    kernelParams = [ "mitigations=off" ];
    # 7.3 carries the TTM patches dmemcg-booster needs to protect a game's VRAM.
    kernelPackages = pkgs.linuxPackages_latest;
  };

  # Pins stateful-data formats from the first install; do not change it.
  system.stateVersion = "23.11";

}
