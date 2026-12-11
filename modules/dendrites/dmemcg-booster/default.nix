# dmemcg-booster — Valve's VRAM protection for 8 GB cards. The booster gives the
# session's app.slice (where games run) dmem.low over background and system
# cgroups, so under VRAM pressure their buffers are evicted to GTT before the
# game's are. It only holds under pressure from Linux 7.3 on (the TTM
# protection patches), which the assertion below refuses to fall short of.
#
# Vendored from nixpkgs PR #555970 (package.nix beside this file). Both units
# run: the system one turns the controller on down to user@<id>.service, the
# user one protects app.slice. When the PR merges, this becomes
# `services.dmemcg-booster.enable` and package.nix goes.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  package = pkgs.callPackage ./package.nix { };
in
{
  config = {
    assertions = [
      {
        assertion = lib.versionAtLeast config.boot.kernelPackages.kernel.version "7.3";
        message = "dmemcg-booster needs Linux 7.3 or later for its VRAM protection to hold; this host runs ${config.boot.kernelPackages.kernel.version}.";
      }
    ];
    systemd = {
      packages = [ package ];
      services.dmemcg-booster-system.wantedBy = [ "multi-user.target" ];
      user.services.dmemcg-booster-user.wantedBy = [ "graphical-session-pre.target" ];
    };
  };
}
