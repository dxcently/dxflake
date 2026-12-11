# hyprglass — the gloss on top of the glass.
#
# A Hyprland decoration PLUGIN: refraction, fresnel and adaptive brightness
# layered OVER Hyprland's own gaussian blur. It lives in the hyprland
# provider's folder under dendrites/compositor/, because a compositor plugin is
# compiled against one compositor — see the ABI note below. A host that picks
# another compositor must never select this, and never evaluates
# `pkgs.hyprglass` if it doesn't.
#
# It only ever paints TRANSLUCENT content, so it is inert on an opaque desktop.
# That is why every part of it rides `aoideQuickshell` rather than plain selection:
# the surfaces it is aimed at (strillix-bar, -dock, -launcher, -powermenu) exist
# only when Aoide's Quickshell draws them. Selected without that shell, this
# dendrite is a no-op by construction — which is what lets the shell
# aggregation name it unconditionally.
#
# ABI: a Hyprland plugin is locked to the compositor commit it was compiled
# against. hyprglass's own pin table (hyprpm.toml) pairs hyprland 0.57.2 with
# v1.2.0, which modules/overrides/hyprglass.nix builds. Because the same
# nixpkgs provides both the plugin's build input and `programs.hyprland.package`,
# the running compositor and the .so can never drift apart in a rebuild.
#
# The package BUILD is not ours: pkgs/hyprglass lives in the Aoide input and
# reaches us through the packages-walker overlay flake.nix installs; the
# override record moves its source to v1.2.0.
{
  habit.home =
    {
      pkgs,
      osConfig,
      lib,
      config,
      ...
    }:
    let
      aoideQuickshell = osConfig.strillix.quickshell.enable;
      stylixPolarity =
        if (config ? stylix && config.stylix ? polarity) then config.stylix.polarity else "dark";
      hyprglassTheme = if stylixPolarity == "light" then "light" else "dark";
      inherit (lib.generators) toLua;
      glassed = [
        "strillix-bar"
        "strillix-dock"
        "strillix-launcher"
        "strillix-powermenu"
      ];
    in
    {
      wayland.windowManager.hyprland = {
        plugins = lib.optionals aoideQuickshell [ pkgs.hyprglass ];

        # hyprglass glosses; it does not blur. Hyprland's own `layerrule = blur
        # on` is what these surfaces sit on, and the plugin refracts over the
        # result — without this pair the plugin loads and shows nothing, which is
        # the usual "hyprglass isn't working" report. The bar is glassed like the
        # dock, launcher and powermenu: an opaque bar has no translucent pixels
        # for either to paint, so only a translucent rice's ground shows it.
        # strillix-bar also takes `blur_popups`, so its popouts frost too.
        # strillix-calendar is the one surface pinned blur OFF, so its cut-out day
        # grid shows the desktop crisply.
        #
        # The waybar rule is NOT here — it belongs to the desktop this flake
        # draws without Aoide's Quickshell, so hyprland-decoration owns it.
        settings.layer_rule = lib.optionals aoideQuickshell (
          map (namespace: {
            match = { inherit namespace; };
            blur = true;
            ignore_alpha = 5.0e-2;
          }) glassed
          ++ [
            {
              match.namespace = "strillix-bar";
              blur_popups = true;
            }
            {
              match.namespace = "strillix-calendar";
              blur = false;
            }
          ]
        );

        # ── Terminal window rule (pairs with the kitty dendrite) ─────────────
        # Terminals carry no opacity rule: the rice's terminal opacity is the
        # whole say for kitty, focused or not. It reaches kitty as its own
        # `background_opacity` (declared fragment, then the stage), which makes
        # the default background translucent and leaves glyphs opaque; a
        # Hyprland `opacity` rule would multiply it and dim the glyphs too.
        # Behind a translucent terminal the compositor still blurs
        # (`decoration.blur.ignore_opacity`) and hyprglass refracts, so an
        # opaque rice shows neither. No window is faded here either: nothing
        # sets `inactive_opacity`, and media and browser windows carry
        # arbitrary content that must never be faded. Global decoration
        # rounding is already 0; this pins kitty to match.
        settings.window_rule = lib.optionals aoideQuickshell [
          {
            name = "kitty-rounding";
            match.class = "kitty";
            rounding = 0;
          }
        ];

        # The plugin's own Lua namespace exists only once `hl.plugin.load` has
        # run, so the guard keeps a failed load from failing the whole config.
        #
        # Preserve Aoide's gloss tuning, but align the active preset with the
        # active Stylix polarity. The plugin validates this at runtime, so it
        # must not be hardcoded across both dark and light theme selections.
        #
        # manage_window_blur is GLOBAL — there is no per-class targeting. It
        # stays on because the shader only paints visible translucent
        # fragments: a kitty whose rice gives it a translucent background gains
        # refraction, while an opaque terminal is untouched, as is every other
        # opaque window.
        #
        # Every Aoide bar draws under the one strillix-bar namespace, so one
        # entry covers them all. The list is static on purpose: only
        # `kind = "surface"` rice widgets get a layer surface of their own, and
        # a rice declaring one would want its namespace added here by hand.
        extraConfig = lib.optionalString aoideQuickshell ''
          if hl.plugin.hyprglass then
            local hg = hl.plugin.hyprglass
            hg.config({
              manage_window_blur = true,
              default_theme = ${toLua { } hyprglassTheme},
              ${hyprglassTheme} = { glass_opacity = 0.82 },
              layers = { enabled = true },
            })
            for _, namespace in ipairs(${toLua { } glassed}) do
              hg.layer(namespace, { preset = "glass" })
            end
          end
        '';
      };
    };
}
