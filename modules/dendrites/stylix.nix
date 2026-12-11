{
  pkgs,
  config,
  lib,
  ...
}:
let
  aoideStylix = config.strillix.stylix.enable;
  # dxflake's floor scheme: the one palette osaka and chiyo also paint Aoide with.
  palette = import ../aggregations/shell/palette.nix;
in
{
  # The stylix option TREE comes from Aoide's nucleus on every host; a
  # second import here would be a second copy that does not deduplicate.
  # Selecting this dendrite is what applies dxflake's scheme. When Aoide's
  # stylix lane is active, this keeps only personal defaults and stays out of
  # color ownership for `stylix.base16Scheme`/`stylix.polarity`.
  config = {
    stylix =
      (
        {
          enable = true;
        }
        // lib.optionalAttrs (!aoideStylix) {
          polarity = "dark";
          base16Scheme = palette.base16;
        }
      )
      // {
        # Aoide's stylix lane pins polarity and owns the full resolved scheme
        # when active; only fixed-theme hosts keep the Rosé Pine dark contract.
        opacity.terminal = 1.0;
        icons = {
          enable = true;
          package = pkgs.windows10-icons;
          dark = "windows10";
          light = "windows10";
        };
        cursor = {
          size = 40;
          package = pkgs.maplestory-cursor;
          name = "Maple";
        };
        # The serif look, with a fixed-width face for terminals and code.
        # Scalable faces only: Chromium and Electron draw no text in a
        # bitmap-only face.
        fonts = {
          monospace = {
            package = pkgs.cm_unicode;
            name = "CMU Typewriter Text";
          };
          serif = {
            package = pkgs.libertine;
            name = "Linux Libertine O";
          };
          sansSerif = {
            package = pkgs.libertine;
            name = "Linux Libertine O";
          };
        };
      };

    #stylix.image = ./

    habit.home = {
      stylix = {
        autoEnable = true;
        targets = {
          librewolf.enable = false;
          gtk.enable = true;
          kitty.enable = true;
          neovim.enable = false;
          nvf.enable = false;
          vesktop.enable = false;
          qt = {
            enable = true;
            platform = "qtct";
          };
        };
      };
    };
  };
}
