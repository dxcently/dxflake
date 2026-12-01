# yomi — the borrowed school PC (Strix Halo). Dev tools and a few apps for
# work, under the same Aoide paint as before it joined dxflake. The machine
# keeps the name yomi-strix: it sits on the school club's tailnet, and the
# Minerva ingress your ssh rides reaches it by that name.
{
  lib,
  pkgs,
  username,
  ...
}:
{
  habit.rice.declared = "barcarolle";

  habit.aggregation = {
    nucleus.enable = true;
    aoide.enable = true;
    network.enable = true;
    desktop.enable = true;
    offsec.enable = true;
  };

  habit.dendrites = {
    aoide.enable = true;
    # Aoide's paint carrier, as on chiyo.
    quickshell.enable = true;
    strillix.enable = true;
    dunst.enable = true;
    clipboard.enable = true;
    screenshot.enable = true;
    hyprland.enable = true;
    aoide-stylix.enable = true;
    aoide-compositor = {
      enable = true;
      provider = "hyprland";
    };
    lock = {
      enable = true;
      provider = "hyprlock";
    };
    wallpaper.provider = "skwd-wall";
    gpu = {
      enable = true;
      provider = "amd";
    };
    bluetooth.enable = true;
    # The club's tailnet, not ours: tailscaled runs below without our authkey.
    tailscale.enable = false;
    comin.enable = true;

    claude-code.enable = true;
    eidolon.enable = true;
    kimi-cli.enable = true;
    openai.enable = true;
    inference.enable = true;

    claude-desktop.enable = true;
    librewolf.enable = true;
    limusic.enable = true;
    obsidian.enable = true;
    qbittorrent.enable = true;
    scrcpy.enable = true;
  };

  habit.users.khoa = {
    definition = ../../users/khoa.nix;
    home.enable = true;
    aggregation.desktop.enable = true;
    dendrites = {
      pi-coding-agent.enable = true;
      vesktop.enable = true;
    };
  };

  imports = [ ./hardware.nix ];

  networking.hostName = lib.mkForce "yomi-strix";
  services.comin = {
    hostname = "yomi";
    desktop.enable = true;
  };

  # Off campus, owls-nest's subnet route is how this machine reaches
  # *.minerva-csc.club.
  services.tailscale = {
    enable = true;
    useRoutingFeatures = "client";
    extraSetFlags = [ "--accept-routes" ];
  };

  aoide = {
    usage.enable = true;
    a2a = {
      discoveryAdvertise = true;
      pairingPopup = true;
    };
    secrets.members = [ username ];
  };

  users.users.${username}.openssh.authorizedKeys.keys = [
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIEyoERlxyi80OB0h+nw1NKO7Ki5gBfUCv8ufo5D8b8Kk sakaki-to-yomi-strix"
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAICSHb3e535b2U/hWEmIsFC2j99SmEayq3HS/IH1c61Aw osaka-to-yomi-strix"
  ];

  # Strix Halo is new silicon: the latest kernel for the freshest amdgpu, and
  # 24 GiB of the unified memory the iGPU may map, so models fit in "VRAM".
  boot = {
    kernelPackages = pkgs.linuxPackages_latest;
    initrd.kernelModules = [ "amdgpu" ];
    kernelParams = [
      "amdgpu.gttsize=24576"
      "ttm.pages_limit=6291456"
    ];
  };
  # Ollama drops integrated GPUs unless told otherwise.
  services.ollama.environmentVariables.OLLAMA_IGPU_ENABLE = "1";
  hardware.graphics.enable32Bit = true;
  # OCR for agents looking at the screen; Aoide's `vision` lane carried it.
  environment.systemPackages = [ pkgs.tesseract ];
  zramSwap.enable = true;

  # Pins stateful-data formats from the first install; do not change it.
  system.stateVersion = "23.11";
}
