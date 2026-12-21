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
        wrapProgram "$bin" --set RCLOL_CLIENT_REFRESH_HZ 30
      done
    '';
  };
in
{
  config = {
    environment.systemPackages = [ tuned ];
  };
}
