# Keep hyprglass built against the Hyprland nixpkgs ships. nixpkgs e713fda5
# moved Hyprland to 0.57.2, and the Aoide pin's hyprglass (0.7.0-unstable,
# vetted for 0.56) no longer compiles against its headers. Upstream's
# hyprpm.toml pins hyprland 0.57.2 -> hyprglass v1.2.0 (56714382).
# Remove once the pinned Aoide package carries v1.2.0 or newer.
{
  # chiyo gets hyprglass through Aoide's compositor lane, not the dendrite.
  dendrites = [
    "hyprglass"
    "aoide-compositor"
  ];

  # Aoide introduces the package in a normal-order overlay. Run after it so
  # its collision guard sees only the original nixpkgs package set.
  system = { lib, ... }: {
    nixpkgs.overlays = lib.mkAfter [
      (final: prev: {
        hyprglass = prev.hyprglass.overrideAttrs (old: {
          version = "1.2.0";
          # v1.2.0 generates its item-helper protocol at build time.
          nativeBuildInputs = old.nativeBuildInputs ++ [ final.wayland-scanner ];
          src = final.fetchFromGitHub {
            owner = "hyprnux";
            repo = "hyprglass";
            rev = "56714382e7ee6a46826bc8586f6d68b662c60c8a";
            hash = "sha256-yWfeuLNVhoLYDmrFrZ8YDoHSFObwvKoplwHvTulPWTs=";
          };
        });
      })
    ];
  };
}
