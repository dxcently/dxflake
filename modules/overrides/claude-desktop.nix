# Ahead of the packaging flake: the desktop app pins the Code tab's CLI, so its
# version is what decides which models that tab can run.
#
# The desktop's generic families resolve to `Fixed`, a bitmap-only face, and
# the app's Electron (Chrome 152) draws no glyphs from it: every word is blank.
# The app alone gets DejaVu ahead of `Fixed`; everything else keeps the face.
{
  dendrites = [ "claude-desktop" ];
  overlay =
    final: prev:
    let
      fonts = final.writeText "claude-desktop-fonts.conf" ''
        <?xml version="1.0"?>
        <!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
        <fontconfig>
          <match target="pattern">
            <test qual="any" name="family"><string>sans-serif</string></test>
            <edit name="family" mode="prepend" binding="strong"><string>DejaVu Sans</string></edit>
          </match>
          <match target="pattern">
            <test qual="any" name="family"><string>serif</string></test>
            <edit name="family" mode="prepend" binding="strong"><string>DejaVu Serif</string></edit>
          </match>
          <match target="pattern">
            <test qual="any" name="family"><string>monospace</string></test>
            <edit name="family" mode="prepend" binding="strong"><string>DejaVu Sans Mono</string></edit>
          </match>
          <match target="pattern">
            <test qual="any" name="family"><string>Fixed</string></test>
            <edit name="family" mode="prepend" binding="strong"><string>DejaVu Sans</string></edit>
          </match>
          <include>/etc/fonts/fonts.conf</include>
        </fontconfig>
      '';
    in
    {
      claude-desktop = prev.claude-desktop.overrideAttrs (old: {
        version = "4.23118.1";
        src = final.fetchurl {
          url = "https://downloads.claude.ai/claude-desktop/apt/stable/pool/main/c/claude-desktop/claude-desktop_4.23118.1_amd64.deb";
          hash = "sha256-sJzN1ys4kWyWN9SFSNtw53xCXrLgm7RnRlQJ0v+dKHo=";
        };
        buildInputs = old.buildInputs ++ [ final.pipewire ];
        nativeBuildInputs = old.nativeBuildInputs ++ [ final.makeBinaryWrapper ];
        postFixup = (old.postFixup or "") + ''
          wrapProgram $out/bin/claude-desktop --set FONTCONFIG_FILE ${fonts}
        '';
      });
    };
}
