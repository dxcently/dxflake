# chiyo — the laptop. Painted as osaka is: Aoide's strillix surfaces over
# dxflake's own Hyprland, whose config is the Lua that Hyprland 0.57 reads.
{
  lib,
  pkgs,
  username,
  ...
}:
{
  habit.rice.declared = "sonata";
  # Built in, not performed: barcarolle is in the runtime rices, staged from
  # the RICE menu or `strx rice mode stage barcarolle`, without a rebuild.
  habit.rice.available = [ "barcarolle" ];

  habit.aggregation = {
    nucleus.enable = true;
    aoide.enable = true;
    network.enable = true;
    desktop.enable = true;
    apps.enable = true;
    forensic-tools.enable = true; # the forensics suite: autopsy, imhex, guymager and the sleuthkit CLI.
    offsec.enable = true;
    shell = {
      enable = true;
      compositor.provider = "hyprland";
    };
  };

  habit.dendrites = {
    aoide.enable = true;
    blender-mcp.enable = true; # Blender's sequencer, driven over MCP: the class-demo talk edit.
    # Aoide's lanes over dxflake's own paint, as on osaka.
    stylix.enable = true;
    quickshell.enable = true;
    dunst.enable = true;
    aoide-stylix.enable = true;
    bluetooth.enable = true;
    claude-code.enable = true;
    claude-desktop.enable = true;
    cloudflared.enable = true;
    eidolon.enable = true;
    gpu = {
      enable = true;
      provider = "intel";
    };
    lock = {
      enable = true;
      provider = "hyprlock";
    };
    kimi-cli.enable = true;
    laptop.enable = true;
    opencode.enable = true;
    ros.enable = true;
    syncthing.enable = true;
    comin.enable = true;
    osaka-builder.enable = true;
    postgresql.enable = true;
    handy.enable = true;
    whispercli.enable = true; # whisper.cpp + ggml-small.en: a time for every word.
    auto-editor.enable = true; # cuts the audio on those times; reads/writes a v1 edit list.
  };

  habit.users.khoa = {
    definition = ../../users/khoa.nix;
    home.enable = true;
    # The person, not the machine: these groups contribute home halves.
    aggregation = {
      desktop.enable = true;
      apps.enable = true;
      hyprland.enable = true;
      shell.enable = true;
    };
    dendrites.pi-coding-agent.enable = true;
  };

  imports = [ ./hardware.nix ];
  # Says on the desktop when comin has switched to a new main commit.
  services.comin.desktop.enable = true;
  # The door can exec an agent for peer-summoned sessions (`peer spawn
  # chiyo`), the same wiring sakaki carries — without it the door refuses
  # with "A2A spawn not configured" (observed live 2026-08-28, first
  # yomi→chiyo summon attempt after pairing).
  aoide.a2a = {
    spawnAgent = "claude";
    spawnPath = [ pkgs.claude-code ];
  };
  # The file `strx rice declare --host` and the Declare button rewrite.
  strillix.hostConfig = "/home/${username}/dxflake/hosts/chiyo/default.nix";
  # Rosé Pine over whichever rice chiyo performs (osaka applies it to sonata only).
  # The palette is the rice's, not this host's: the fixed Rosé Pine, read from
  # the one file that authors it, so chiyo and osaka paint identically rather
  # than each carrying a copy of the same sixteen hexes — which is how they
  # drifted apart in the two slots they disagreed on (hot and base0F).
  # Blur re-renders behind every moving window; the UHD 620 can't afford it.
  strillix.theme.geometry.blurEnabled = false;
  strillix.theme.override = (import ../../modules/aggregations/shell/palette.nix).override;
  stylix.polarity = "dark";
  # The palette is baked into gtksourceview, so every theme change rebuilt
  # it (and virt-manager above it) here, where its 30 s test timeout fails.
  stylix.targets.gtksourceview.enable = false;
  habit.dendrites.librewolf.enable = true;
  habit.dendrites.netbird.enable = true;
  habit.dendrites.globalprotect.enable = true;
  # upowerd on the system bus — the bar's battery gauge and the power stele
  # read Quickshell.Services.UPower, a client only; without the daemon every
  # battery renders as absent ("AC — no battery present").
  services.upower.enable = true;
  home-manager.users.${username} = {
    # The laptop panel, after the provider's catch-all. Blur re-renders behind
    # every moving window, which the UHD 620 can't afford.
    wayland.windowManager.hyprland.settings = {
      monitor = lib.mkAfter [
        {
          output = "eDP-1";
          mode = "1920x1080@60";
          position = "auto";
          scale = "1";
        }
      ];
      config.decoration.blur.enabled = lib.mkForce false;
    };
    # a laptop locks sooner
    services.hypridle.settings.listener = lib.mkForce [
      {
        timeout = 600;
        on-timeout = "loginctl lock-session";
      }
      {
        timeout = 900;
        on-timeout = "hyprctl dispatch dpms off";
        on-resume = "hyprctl dispatch dpms on";
      }
    ];
  };
  # No web service runs here (no services.caddy),
  # so this tunnel carries ssh only: sshHostnames routes straight to chiyo's
  # own sshd (already on by default, modules/dendrites/openssh.nix), with no
  # Caddy in the path. See modules/dendrites/cloudflared.nix for the
  # one-time `cloudflared tunnel create` + sops steps this depends on.
  dx.cloudflared = {
    tunnelId = "18bb461d-818f-4768-adb1-89b5f21e5a10";
    credentialsSopsFile = ../../secrets/cloudflared-chiyo.yaml;
    sshHostnames = [ "chiyo-ssh.necoconeco.net" ];
  };

  # The off-tailnet sync path. This laptop spends its day on wifi that lets 443
  # out and little else — controlplane.tailscale.com and syncthing's relays are
  # both blackholed there, so neither the tailnet nor the public relay can find
  # sakaki. sakaki therefore publishes its sync port through the tunnel as raw
  # TCP, and this side parks it on 127.0.0.1:22001, one of the addresses on
  # sakaki's device entry below. Nothing replaces the tailnet: the tunnel is
  # only the last address in the list.
  systemd.user.services.cloudflared-syncthing-sync = {
    description = "cloudflared access tcp to sakaki's syncthing sync port";
    wantedBy = [ "default.target" ];
    serviceConfig = {
      ExecStart = "${pkgs.cloudflared}/bin/cloudflared access tcp --hostname syncthing-sync.necoconeco.net --url 127.0.0.1:22001";
      Restart = "always";
      RestartSec = 5;
    };
  };
  # The device entry keeps every path, in the order syncthing should try them:
  # `dynamic` (discovery + relays, for a network that lets them through),
  # MagicDNS `sakaki` (a direct tailnet dial — discovery alone would not find
  # it, since broadcast never crosses the tailnet), and the tunnel's local port
  # as the fallback. There is no LAN path to keep: sakaki opens 22000 only on
  # tailscale0. sakaki's own entry for chiyo stays `dynamic` — this side does
  # the dialing.
  services.syncthing.settings.devices.sakaki.addresses = [
    "dynamic"
    "tcp://sakaki:22000"
    "tcp://127.0.0.1:22001"
  ];
  boot = {
    initrd.kernelModules = [ "nvme" ];
    resumeDevice = "/dev/nvme0n1p3";
  };

  # Pins stateful-data formats from the first install; do not change it.
  system.stateVersion = "23.11";

}
