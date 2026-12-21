# modules/default.nix — the registry.
#
# A function of one optional argument, `packages`: the package paths, defaulting
# to dendrites/packages.nix (a test passes its own list). It returns the registry,
# plain data read by the constructor before any module graph exists: one catalogue
# line per capability, the generated package entries, and the aggregations
# discovered beside it. Nothing walks the dendrite tree — a capability exists
# here or it cannot be selected, and a name with no line is unreachable, which
# is what shelving means now.
#
# A dendrite with one implementation is one file at the dendrite root: a plain
# module whose `habit.home` is its home half. A dendrite with several is a
# directory whose default.nix lists provider paths and imports none of them. A
# directory is otherwise reserved for a capability that needs more than one file
# (fastfetch and its logo), or for one provider's own folder: a
# compositor-specific dendrite lives in its provider's folder under compositor/
# — beside the provider entry it is written against — and the catalogue still
# names each one. There is no grouping exception at the root any more. Grouping
# is the aggregations' job, so the root stays flat and the catalogue name is the
# file name.
{
  packages ? import ./dendrites/packages.nix,
  # Aoide's component providers (`inputs.aoide.parts`): the `strillix` provider
  # of each slot, a bare path. Only a host that selects a slot reads its entry.
  parts ? { },
}:
let
  strillixPart =
    name:
    parts.${name}
      or (throw "modules/default.nix: the strillix provider of the '${name}' slot is not in parts; pass inputs.aoide.parts");

  file = toString ./dendrites/packages.nix;

  # `kdePackages.filelight` is catalogue entry `filelight`.
  nameOf = path: baseNameOf (builtins.replaceStrings [ "." ] [ "/" ] path);
  count = x: list: builtins.length (builtins.filter (y: y == x) list);
  unique = list: builtins.foldl' (acc: x: if builtins.elem x acc then acc else acc ++ [ x ]) [ ] list;

  paths = unique packages;
  names = unique (map nameOf paths);

  clashing = builtins.filter (n: builtins.hasAttr n handWritten) names;
  listedTwice = builtins.filter (p: count p packages > 1) paths;
  sharing = builtins.filter (n: count n (map nameOf paths) > 1) names;

  entry = path: {
    _file = "${file}#${nameOf path}";
    imports = [
      (
        { pkgs, lib, ... }:
        {
          environment.systemPackages = lib.mkOrder 1400 [
            (lib.getAttrFromPath (lib.splitString "." path) pkgs)
          ];
        }
      )
    ];
  };

  generated = builtins.listToAttrs (
    map (path: {
      name = nameOf path;
      value = entry path;
    }) paths
  );

  checked =
    if clashing != [ ] then
      throw "${file}: '${builtins.head clashing}' names both a package line and a hand-written catalogue entry; rename one, or make the package a dendrite of its own"
    else if listedTwice != [ ] then
      throw "${file}: '${builtins.head listedTwice}' is listed twice; every package line needs its own path"
    else if sharing != [ ] then
      throw "${file}: ${
        builtins.concatStringsSep " and " (builtins.filter (p: nameOf p == builtins.head sharing) paths)
      } share the catalogue name '${builtins.head sharing}'; every package needs a distinct last segment"
    else
      generated;
  handWritten = {
    aagl = ./dendrites/aagl.nix;
    aoide = ./dendrites/aoide.nix;
    autologin = ./dendrites/autologin.nix;
    autopsy = ./dendrites/autopsy.nix;
    avahi = ./dendrites/avahi.nix;
    bash = ./dendrites/bash.nix;
    blender-mcp = ./dendrites/blender-mcp.nix;
    bluetooth = ./dendrites/bluetooth.nix;
    bonsai = ./dendrites/bonsai.nix;
    boot = ./dendrites/boot.nix;
    btop = ./dendrites/btop.nix;
    cheatsheet = ./dendrites/cheatsheet;
    claude-code = ./dendrites/claude-code.nix;
    claude-desktop = ./dendrites/claude-desktop.nix;
    cloudflared = ./dendrites/cloudflared.nix;
    comin = ./dendrites/comin.nix;
    composekey = ./dendrites/composekey.nix;
    compositor = ./dendrites/compositor;
    desktop-hardware = ./dendrites/desktop-hardware.nix;
    direnv = ./dendrites/direnv.nix;
    dmemcg-booster = ./dendrites/dmemcg-booster;
    fastfetch = ./dendrites/fastfetch;
    ffmpeg = ./dendrites/ffmpeg.nix;
    fcitx5 = ./dendrites/fcitx5.nix;
    flatpak = ./dendrites/flatpak.nix;
    foliate = ./dendrites/foliate.nix;
    fonts = ./dendrites/fonts.nix;
    eidolon = ./dendrites/eidolon.nix;
    git = ./dendrites/git.nix;
    globalprotect = ./dendrites/globalprotect.nix;
    gpu = ./dendrites/gpu;
    gpu-screen-recorder = ./dendrites/gpu-screen-recorder.nix;
    gtk = ./dendrites/gtk.nix;
    guymager = ./dendrites/guymager.nix;
    hyprglass = ./dendrites/compositor/hyprland/hyprglass.nix;
    hyprland-autostart = ./dendrites/compositor/hyprland/autostart.nix;
    hyprland-decoration = ./dendrites/compositor/hyprland/decoration.nix;
    hyprland-keybinds = ./dendrites/compositor/hyprland/keybinds.nix;
    immich = ./dendrites/immich.nix;
    inference = ./dendrites/inference.nix;
    jellyfin = ./dendrites/jellyfin.nix;
    k3b = ./dendrites/k3b.nix;
    kimi-cli = ./dendrites/kimi-cli.nix;
    kitty = ./dendrites/kitty.nix;
    lact = ./dendrites/lact.nix;
    laptop = ./dendrites/laptop.nix;
    league-of-legends = ./dendrites/league-of-legends.nix;
    librewolf = ./dendrites/librewolf;
    limusic = ./dendrites/limusic.nix;
    mcfly = ./dendrites/mcfly.nix;
    melete = ./dendrites/melete.nix;
    mneme = ./dendrites/mneme.nix;
    nas-mounts = ./dendrites/nas-mounts.nix;
    netbird = ./dendrites/netbird.nix;
    neovim = ./dendrites/neovim.nix;
    networking = ./dendrites/networking.nix;
    nh = ./dendrites/nh.nix;
    openai = ./dendrites/openai.nix;
    opencode = ./dendrites/opencode.nix;
    openrazer = ./dendrites/openrazer.nix;
    openssh = ./dendrites/openssh.nix;
    osaka-builder = ./dendrites/osaka-builder.nix;
    pi-coding-agent = ./dendrites/pi-coding-agent.nix;
    pipewire = ./dendrites/pipewire.nix;
    portmaster = ./dendrites/portmaster.nix;
    postgresql = ./dendrites/postgresql.nix;
    printing = ./dendrites/printing.nix;
    python = ./dendrites/python.nix;
    qt = ./dendrites/qt.nix;
    radicale = ./dendrites/radicale.nix;
    ros = ./dendrites/ros.nix;
    satty = ./dendrites/satty.nix;
    security = ./dendrites/security.nix;
    slskd = ./dendrites/slskd.nix;
    snowglobe = ./dendrites/snowglobe.nix;
    sops = ./dendrites/sops.nix;
    starship = ./dendrites/starship.nix;
    steam = ./dendrites/steam.nix;
    stylix = ./dendrites/stylix.nix;
    syncthing = ./dendrites/syncthing.nix;
    system = ./dendrites/system.nix;
    tailscale = ./dendrites/tailscale.nix;
    thunar = ./dendrites/thunar.nix;
    transmission = ./dendrites/transmission.nix;
    vesktop = ./dendrites/vesktop.nix;
    virtmanager = ./dendrites/virtmanager.nix;
    virtualisation = ./dendrites/virtualisation.nix;
    handy = ./dendrites/handy.nix;
    voxtype = ./dendrites/voxtype.nix;
    whispercli = ./dendrites/whispercli.nix;
    wireshark = ./dendrites/wireshark.nix;
    xserver = ./dendrites/xserver.nix;
    yazi = ./dendrites/yazi.nix;
    zoom = ./dendrites/zoom.nix;
  };

  # The component slots (CONTRACTS.md §2, §5). Each is filled by Aoide's
  # `strillix` provider, and by a dxflake provider where dxflake has one. A rice
  # body names a provider per slot, so all ten must exist in the merged registry:
  # nine here, and `wallpaper`, whose registry is Aoide's own (flake.nix's
  # aoideLanes), so its `skwd-wall` provider comes with it.
  slots = {
    bar.providers.strillix = strillixPart "bar";
    launcher.providers.strillix = strillixPart "launcher";
    powermenu.providers.strillix = strillixPart "powermenu";
    notifications.providers.strillix = strillixPart "notifications";
    dock.providers.strillix = strillixPart "dock";
    calendar.providers.strillix = strillixPart "calendar";
    switcher.providers.strillix = strillixPart "switcher";
    lock = {
      providers = {
        hyprlock = ./dendrites/hyprlock.nix;
        strillix = strillixPart "lock";
      };
    };
    greeter.providers.strillix = strillixPart "greeter";
  };

  catalogue = handWritten // slots // checked;
in
{
  inherit catalogue;

  # The override records, discovered beside the aggregations: capability-scoped
  # fixes, matched against what a host resolved. Names and paths only here; the
  # constructor imports each record to read its targets. See
  # modules/overrides/default.nix.
  overrides = import ./overrides;

  # The aggregations, discovered one level deep. Names and paths only: no body
  # is imported here, and the constructor imports only the ones this host or one
  # of its users selected. See modules/aggregations/default.nix.
  aggregations = import ./aggregations;

  # Each dendrite whose code writes `sops.*` needs sops, and immich, which writes
  # `dx.nas-mounts.mounts`, needs nas-mounts. melete is kept to sakaki by policy:
  # the rule refuses it elsewhere, and says nothing about what its code can run
  # on. mneme has no `hosts` rule: its container `mneme-a` is a habit host, and
  # `hosts` takes only the known hosts.
  rules = {
    cloudflared.needs = [ "sops" ];
    comin.needs = [ "sops" ];
    immich.needs = [ "nas-mounts" ];
    melete.hosts = [ "sakaki" ];
    slskd.needs = [ "sops" ];
    syncthing.needs = [ "sops" ];
    tailscale.needs = [ "sops" ];
  };
}
