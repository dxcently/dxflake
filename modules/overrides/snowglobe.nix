# nixpkgs' cargo hook sets LIBSQLITE3_SYS_USE_PKG_CONFIG, which overrides
# rusqlite's `bundled` feature, so snowglobed links the system sqlite and needs
# it present. Remove once the pinned snowglobe package carries sqlite itself.
{
  dendrites = [ "snowglobe" ];

  home =
    { options, pkgs, ... }:
    {
      snowglobe.package = options.snowglobe.package.default.overrideAttrs (old: {
        nativeBuildInputs = (old.nativeBuildInputs or [ ]) ++ [ pkgs.pkg-config ];
        buildInputs = (old.buildInputs or [ ]) ++ [ pkgs.sqlite ];
      });
    };
}
