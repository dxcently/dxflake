# Read this before selecting it. Riot's macOS integrity check flags Darling on
# every session and the penalty is UNSUPPORTED_THIRD_PARTY_TOOLS: three days to a
# permanent ban of every account used on the machine, new ones included, even in
# the tutorial. Upstream says so in its own README; the fork that continues it
# dropped that warning. Selected on no host for that reason.
#
# This is the launcher and its build dependencies, not Darling and not the game.
# The first run builds a ~50 GiB runtime into ~/.darling and installs the client
# through Riot's own UI. Unprivileged namespaces need nothing from the host file:
# `autoSubUidGidRange` is true by default on this pin and /etc/subuid carries
# every user already.
#
# x86-64 only: upstream hardcodes `system = "x86_64-linux"`, so on any other
# platform the attribute below is missing and the eval fails naming it.
{ pkgs, inputs, ... }:
let
  launcher = inputs.darling-lol.packages.${pkgs.stdenv.hostPlatform.system}.default;

  # Both clients are Chromium and pace presentation to the detected display rate
  # (144 Hz here), through a Metal-to-Vulkan translation. Unpaced, the Riot
  # Client's renderer sat at 107% of a core while idle. Upstream measures 30 as
  # roughly halving the video decode load; the game is never paced by this.
  #
  # The other two switches upstream documents, for a client that animates
  # unevenly or tears after this: RCLOL_METAL_PRESENT_PACING=0 drops the
  # one-present-per-display-tick admission, and RCLOL_GPU_DIRECT_VSYNC=1 makes the
  # GL presenter follow the real display and ignore this variable.
  tuned = pkgs.symlinkJoin {
    name = "darling-lol-tuned";
    paths = [ launcher ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      for bin in "$out"/bin/*; do
        wrapProgram "$bin" --set-default RCLOL_CLIENT_REFRESH_HZ 30
      done
      # Upstream ships its own entry under the neutral name "Darling Launcher",
      # because its packaging policy keeps the game's name out of the desktop
      # file. This tree names it, so there is one app in the grid and not two.
      rm -f "$out/share/applications/darling-launcher.desktop"
    '';
  };

  # Riot's own icon, extracted from the bundle the client installs into ~/.darling
  # (Contents/LoL/League of Legends.app/Contents/Resources/Icon.icns, 256x256).
  # Terminal=true is not decoration: the launcher takes its readiness prompt on a
  # TTY, and the session prints its log to that terminal until the clients exit.
  entry = pkgs.runCommand "league-of-legends-desktop" { } ''
    install -Dm644 ${../../assets/icons/league-of-legends.png} \
      $out/share/icons/hicolor/256x256/apps/league-of-legends.png
    install -Dm644 ${pkgs.writeText "league-of-legends.desktop" ''
      [Desktop Entry]
      Type=Application
      Name=League of Legends
      GenericName=Game
      Comment=Riot's macOS client, through Darling
      Exec=darling-launcher
      Icon=league-of-legends
      Terminal=true
      Categories=Game;
      Keywords=League;LoL;Riot;
      StartupWMClass=Riot Client
    ''} $out/share/applications/league-of-legends.desktop
  '';
in
{
  config = {
    environment.systemPackages = [
      tuned
      entry
    ];
  };
}
