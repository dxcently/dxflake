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
{
  config = {
    environment.systemPackages = [
      inputs.darling-lol.packages.${pkgs.stdenv.hostPlatform.system}.default
    ];
  };
}
