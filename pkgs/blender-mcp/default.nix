# blender-mcp (PyPI `mcp-for-blender`): an MCP server that drives a running
# Blender through the add-on it ships, over localhost:9876. Not in nixpkgs.
# Bump: change `rev`, then set `hash` from `nix flake prefetch github:ahujasid/blender-mcp/<rev>`.
# Its anonymous usage record is switched off in the wrapper.
{
  lib,
  python3Packages,
  fetchFromGitHub,
}:
python3Packages.buildPythonApplication {
  pname = "blender-mcp";
  version = "2.6.6";
  pyproject = true;

  src = fetchFromGitHub {
    owner = "ahujasid";
    repo = "blender-mcp";
    rev = "c1f669ad7766e6b7625f4a9d42d9b923e0c5ed3f";
    hash = "sha256-9UE782Oio/Sg9vC5rWASHYydE4YHeOr1oueX1rRJVMA=";
  };

  build-system = [ python3Packages.setuptools ];
  dependencies = with python3Packages; [
    mcp_1
    httpx
  ];
  # Upstream pins mcp<2: it is written against FastMCP, which 2.x renamed.

  makeWrapperArgs = [
    "--set"
    "DISABLE_TELEMETRY"
    "true"
  ];

  postInstall = ''
    install -Dm644 addon.py $out/share/blender-mcp/addon.py
  '';

  doCheck = false;

  meta = {
    description = "MCP server and Blender add-on for driving Blender from an agent";
    homepage = "https://github.com/ahujasid/blender-mcp";
    license = lib.licenses.gpl3Plus;
    mainProgram = "mcp-for-blender";
  };
}
