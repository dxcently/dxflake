# hyprland-decoration — how the desktop looks and moves.
#
# Gaps, borders, blur, shadows, animations, layout defaults. Split out because
# look is the axis most likely to be answered by something else: chiyo hands it
# to Aoide's compositor lane wholesale, and a host that wants dxflake's
# keybinds with someone else's paint says so by not selecting this.
#
# Border colour is the one place look reaches outside itself. When Aoide's
# stylix lane owns the palette the borders follow the resolved theme;
# otherwise they fall back to the flake's own plain white/black pair. Both
# branches were here before the split and neither changed.
{
  habit.home =
    {
      osConfig,
      lib,
      resolveAoideTheme,
      ...
    }:
    let
      ownsAoideStylix = osConfig.strillix.stylix.enable;
      resolvedLivery = resolveAoideTheme osConfig.strillix.theme;
      themeActiveBorder =
        if resolvedLivery.window.border != null then
          resolvedLivery.window.border
        else
          resolvedLivery.palette.accent;
      themeInactiveBorder =
        if resolvedLivery.window.borderInactive != null then
          resolvedLivery.window.borderInactive
        else
          resolvedLivery.palette.bg;
      activeBorder =
        if ownsAoideStylix then "rgb(${lib.removePrefix "#" themeActiveBorder})" else "rgba(ffffff99)";
      inactiveBorder =
        if ownsAoideStylix then "rgb(${lib.removePrefix "#" themeInactiveBorder})" else "rgba(000000cc)";
      animation =
        leaf: bezier: style:
        {
          inherit leaf bezier;
          enabled = true;
          speed = 3;
        }
        // lib.optionalAttrs (style != null) { inherit style; };
    in
    {
      wayland.windowManager.hyprland.settings = {
        config = {
          general = {
            gaps_in = 2;
            gaps_out = 4;
            border_size = 1;
            "col.active_border" = lib.mkForce activeBorder;
            "col.inactive_border" = lib.mkForce inactiveBorder;
            layout = "dwindle";
            allow_tearing = true;
          };

          decoration = {
            rounding = 0;
            blur = {
              enabled = true;
              size = 2;
              passes = 2;
              xray = true;
              vibrancy_darkness = 1.0;
              ignore_opacity = true;
              new_optimizations = true;
            };
            shadow = {
              enabled = false;
              range = 4;
              render_power = 3;
              scale = 1.0;
            };
          };

          animations.enabled = true;

          dwindle.preserve_split = true;

          master.new_status = "master";

          # A vertical monitor (transform 3) takes the scrolling layout from a
          # host's workspace rule. The tape grows downward so windows stack
          # top-to-bottom and you scroll through them instead of shrink-to-fit.
          scrolling.direction = "down";

          misc.force_default_wallpaper = -1;

          ecosystem = {
            no_update_news = true;
            no_donation_nag = true;
          };
        };

        # Hyprland's own blur is what layer surfaces sit on. The waybar rule is
        # this flake's own bar; the Aoide surfaces' rules ride hyprglass, which
        # refracts over the blur this produces.
        layer_rule = [
          {
            match.namespace = "waybar";
            blur = true;
          }
        ];

        curve = [
          {
            _args = [
              "myBezier"
              {
                type = "bezier";
                points = [
                  [
                    0.05
                    0.9
                  ]
                  [
                    0.1
                    1.05
                  ]
                ];
              }
            ];
          }
        ];

        animation = [
          (animation "windows" "myBezier" null)
          (animation "border" "default" null)
          (animation "borderangle" "default" null)
          (animation "workspaces" "default" null)
          (animation "windowsOut" "default" "popin 80%")
          ((animation "fade" "default" null) // { speed = 2; })
        ];
      };
    };
}
