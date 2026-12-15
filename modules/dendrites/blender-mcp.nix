# modules/dendrites/blender-mcp.nix — Blender, with the blender-mcp add-on loaded at
# every start, so an agent can edit in its video sequencer over MCP.
#
# The add-on sits in Blender's user `scripts/startup/`, which Blender imports and
# registers on launch; registering starts its bridge on localhost:9876. The MCP
# server (`mcp-for-blender`) talks to that bridge and is registered per project
# with `claude mcp add`.
{ pkgs, ... }:
let
  blender-mcp = pkgs.callPackage ../../pkgs/blender-mcp { };
in
{
  environment.systemPackages = [
    pkgs.blender
    blender-mcp
  ];

  habit.home =
    { lib, pkgs, ... }:
    {
      xdg.configFile."blender/${lib.versions.majorMinor pkgs.blender.version}/scripts/startup/blender_mcp_addon.py".source =
        "${blender-mcp}/share/blender-mcp/addon.py";
    };
}
