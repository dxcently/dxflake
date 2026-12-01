{
  lib,
  rustPlatform,
  pkg-config,
  sqlite,
  src,
}:

# Melete, built from the `melete-src` flake input — github.com/noah427/melete
# master, re-locked by `nix flake update melete-src` (flake.nix carries the
# why). A local ~/melete worktree is only ever built via an explicit
# `--override-input melete-src path:/home/khoa/melete`. This replaces the
# release-asset fetch that used to live in pkgs/melete-client-package.nix,
# along with the whole NIX_GITHUB_RELEASE_TOKEN / impure-env apparatus it
# needed to reach a private repo's assets (git history has both, if a
# fetch-the-release build is ever wanted again).
#
# Version comes from the fetched source's own Cargo.toml, so it tracks the
# repo rather than a number pinned here that has to be bumped in lockstep.
#
# MELETE_RELEASE is deliberately NOT stamped: that env var is a *release*
# identity (src/self_update/mod.rs), and a dev build is not a release. Unset,
# CURRENT_RELEASE falls back to CARGO_PKG_VERSION, which reads as up to date
# against a channel pointing at the matching v-tag (the comparison strips a
# leading `v`). The moment the dev tree's Cargo version runs ahead of the
# released tag, though, a self-updating instance would see a difference and
# swap this build out for the release binary. sakaki is already safe from that
# — ~/.config/melete/config.toml carries
#   [self_update]
#   managed_externally = true
#   enabled = false
# (out-of-band, not Nix-managed), so updates are reported and never applied.
# Keep that posture on any host that runs a build from here.
let
  cargoToml = lib.importTOML (src + "/Cargo.toml");
in
rustPlatform.buildRustPackage {
  pname = "melete";
  version = cargoToml.package.version;

  # `git+https:` already delivers a clean tree; the filter is what makes the
  # `path:` override (uncommitted edits — see flake.nix) usable, since that
  # fetcher copies the directory verbatim and .git/ churn alone would
  # otherwise force a full rebuild.
  src = lib.cleanSourceWith {
    inherit src;
    filter =
      path: _type:
      let
        base = baseNameOf (toString path);
      in
      base != ".git" && base != "target";
  };

  cargoLock = {
    lockFile = src + "/Cargo.lock";
    # Git dependencies (harnox, eidolon) live in PRIVATE noah427 repos. A
    # sandboxed fixed-output fetch has no credentials and can never reach
    # them, so let importCargoLock use builtins.fetchGit instead: it runs in
    # the evaluator, as the user running the rebuild, with that user's git
    # credential helper (gh). Pinned by exact rev from Cargo.lock, so still
    # reproducible. Consequence: rebuild as khoa (`nh os switch`), not via
    # a bare `sudo nixos-rebuild` — root has no GitHub credentials.
    allowBuiltinFetchGit = true;
  };

  # nixpkgs' cargo hook sets LIBSQLITE3_SYS_USE_PKG_CONFIG, which overrides
  # rusqlite's `bundled` feature, so the system sqlite has to be present.
  nativeBuildInputs = [ pkg-config ];
  buildInputs = [ sqlite ];

  # Upstream CI owns the test suite; this build exists to produce the binary
  # this host runs.
  doCheck = false;

  meta = {
    description = "Melete — Mneme's companion AI harness, built from upstream master";
    mainProgram = "melete";
  };
}
