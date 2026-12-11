# hyprland-keybinds — how the desktop is driven.
#
# Binds, mouse binds, input, workspace assignment and the per-window placement
# rules. Split out because this is the layer with a real competitor: chiyo sets
# `aoide.hyprland.enable` and takes AoideOS's behaviour dendrite instead, and
# the two must never both be selected — they bind the same keys.
#
# Deliberately NOT in scope, unchanged from before the split: media and
# brightness XF86 keys. Those are the desktop aggregation's and the laptop
# dendrite's respectively, because which of them exists is a property of the
# hardware, not of the compositor.
#
# Selected only alongside the hyprland provider. A host's own workspace rules
# come from its file, after these.
{
  habit.home =
    {
      pkgs,
      osConfig,
      lib,
      ...
    }:
    let
      aoideQuickshell = osConfig.strillix.quickshell.enable;
      inherit (lib.generators) mkLuaInline toLua;
      bind = keys: dsp: {
        _args = [
          keys
          (mkLuaInline dsp)
        ];
      };
      exec = cmd: "hl.dsp.exec_cmd(${toLua { } cmd})";
      global = name: "hl.dsp.global(${toLua { } "strillix:${name}"})";
      directions = [
        {
          key = "H";
          dir = "left";
          x = "-20";
          y = "0";
        }
        {
          key = "J";
          dir = "down";
          x = "0";
          y = "40";
        }
        {
          key = "K";
          dir = "up";
          x = "0";
          y = "-40";
        }
        {
          key = "L";
          dir = "right";
          x = "20";
          y = "0";
        }
      ];
      specials = [
        {
          key = "X";
          name = "magic";
        }
        {
          key = "Z";
          name = "scratch";
        }
        {
          key = "D";
          name = "discord";
        }
      ];
    in
    {
      # Its own dependencies, not free-floating membership: the screenshot and
      # colour-picker binds below are the only callers either package has.
      home.packages = with pkgs; [
        hyprshot
        hyprpicker
      ];

      wayland.windowManager.hyprland.settings = {
        # Workspace Assignments: the shared rules here. A host appends its own
        # with lib.mkAfter in its file.
        workspace_rule = [
          {
            workspace = "special:scratch";
            layout = "scrolling";
          }
        ];

        # Keybindings
        #
        # Aoide's summoned surfaces (launcher, dock, wallpaper picker) have no
        # CLI entry point at all — each registers an appid under hyprland-
        # global-shortcuts-v1 from inside the running Quickshell process, so
        # `hl.dsp.global("strillix:<name>")` is the ONLY way to reach them (the
        # old `aoide shell launcher`/`dock` commands are unimplemented stubs).
        # Without these binds the shell would draw a bar and nothing the
        # keyboard could summon.
        #
        # SUPER+SPACE, SUPER+C and SUPER+Tab are the swaps: each is rofi's
        # here, so the shell takes it over and hands it straight back when
        # switched off.
        # The riced clipboard reads cliphist's default database, which the
        # autostart's `wl-paste --watch cliphist store` fills. SUPER+G, SUPER+W
        # and SUPER+SHIFT+Escape are additive — unbound here otherwise.
        bind = [
          (bind "SUPER + RETURN" (exec "kitty"))
        ]
        ++ (
          if aoideQuickshell then
            [
              (bind "SUPER + SPACE" (global "launcher"))
              (bind "SUPER + G" (global "dock"))
              (bind "SUPER + W" (global "wallpaper"))
              (bind "SUPER + C" (global "clipboard"))
              (bind "SUPER + SHIFT + Escape" (global "powermenu"))
              (bind "SUPER + Tab" (global "switcher"))
            ]
          else
            [
              (bind "SUPER + SPACE" (exec "rofi -show drun"))
              (bind "SUPER + C" (exec "cliphist list | rofi -dmenu | cliphist decode | wl-copy"))
              (bind "SUPER + Tab" (exec "rofi -show"))
            ]
        )
        ++ [
          (bind "SUPER + T" "hl.dsp.exec_cmd(${toLua { } "thunar"}, { float = true })")
          (bind "SUPER + S" (exec "pkill hyprpicker; hyprshot -z --raw -m region | satty --filename -"))
          (bind "SUPER + SHIFT + S" (
            exec "pkill hyprpicker; hyprshot -z --raw -m output | satty --filename -"
          ))
          # The binary is the cheatsheet dendrite's, by NAME; a host that does
          # not select it gets an inert key.
          (bind "SUPER + B" (exec "cheatsheet"))
          (bind "SUPER + Q" "hl.dsp.window.close()")
          (bind "SUPER + V" "hl.dsp.window.float({ action = \"toggle\" })")
          (bind "SUPER + F" "hl.dsp.window.fullscreen()")
        ]
        ++ lib.concatMap (d: [
          (bind "SUPER + ${d.key}" "hl.dsp.focus({ direction = \"${d.dir}\" })")
          (bind "SUPER + SHIFT + ${d.key}" "hl.dsp.window.move({ direction = \"${d.dir}\" })")
          (bind "SUPER + ALT + ${d.key}" "hl.dsp.window.resize({ x = ${d.x}, y = ${d.y}, relative = true })")
        ]) directions
        ++ [
          # Scrolling layout. No-ops on dwindle workspaces.
          (bind "SUPER + p" "hl.dsp.layout(\"promote\")")
          (bind "SUPER + comma" "hl.dsp.layout(\"fit visible\")")
          (bind "SUPER + period" "hl.dsp.layout(\"fit active\")")

          (bind "ALT + Tab" "hl.dsp.focus({ workspace = \"previous\" })")
        ]
        ++ lib.concatMap (
          n:
          let
            key = toString (lib.mod n 10);
          in
          [
            (bind "SUPER + ${key}" "hl.dsp.focus({ workspace = ${toString n} })")
            (bind "SUPER + SHIFT + ${key}" "hl.dsp.window.move({ workspace = ${toString n} })")
          ]
        ) (lib.range 1 10)
        ++ lib.concatMap (s: [
          (bind "SUPER + ${s.key}" "hl.dsp.workspace.toggle_special(\"${s.name}\")")
          (bind "SUPER + SHIFT + ${s.key}" "hl.dsp.window.move({ workspace = \"special:${s.name}\" })")
        ]) specials
        ++ [
          (bind "SUPER + R" "hl.dsp.workspace.toggle_special(\"replay\")")
          (bind "XF86AudioLowerVolume" (exec "wpctl set-volume @DEFAULT_AUDIO_SINK@ 4%-"))
          (bind "XF86AudioRaiseVolume" (exec "wpctl set-volume @DEFAULT_AUDIO_SINK@ 4%+"))
          (bind "XF86AudioMute" (exec "wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"))
          (bind "XF86AudioMicMute" (exec "wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"))
          (bind "XF86MonBrightnessDown" (exec "brightnessctl s 5%-"))
          (bind "XF86MonBrightnessUp" (exec "brightnessctl s 5%+"))

          # Move and resize with the mouse.
          {
            _args = [
              "SUPER + mouse:272"
              (mkLuaInline "hl.dsp.window.drag()")
              { mouse = true; }
            ];
          }
          {
            _args = [
              "SUPER + mouse:273"
              (mkLuaInline "hl.dsp.window.resize()")
              { mouse = true; }
            ];
          }
        ];

        config.input = {
          kb_layout = "us";
          kb_options = "compose:caps";
          follow_mouse = 1;
          sensitivity = 0.8;
          accel_profile = "flat";
          force_no_accel = true;
          touchpad = {
            natural_scroll = true;
            middle_button_emulation = true;
            clickfinger_behavior = true;
          };
        };

        # ── Window placement ────────────────────────────────────────────────
        window_rule = [
          {
            name = "fl-studio-opacity";
            match.title = "^(FL Studio)$";
            opacity = "0.8 override 0.8 override";
          }
          {
            name = "steam-scratch";
            match.class = "^([Ss]team)$";
            workspace = "special:scratch";
          }
          {
            name = "obsidian-scratch";
            match.class = "^([Oo]bsidian)$";
            workspace = "special:scratch";
          }
          # Zoom's share controls and its floating video are separate
          # XWayland windows. They float on every workspace, the way Zoom draws
          # them on X11, and none of them takes focus from the window being
          # shared when it appears.
          {
            name = "zoom-share-toolbar";
            match = {
              class = "^(zoom)$";
              title = "^(as_toolbar)$";
            };
            float = true;
            pin = true;
            no_initial_focus = true;
            border_size = 0;
            no_shadow = true;
            no_anim = true;
          }
          {
            name = "zoom-share-preview";
            match = {
              class = "^(zoom)$";
              title = "^(as_preview)$";
            };
            float = true;
            no_initial_focus = true;
            no_anim = true;
          }
          {
            name = "zoom-float-video";
            match = {
              class = "^(zoom)$";
              title = "^(zoom_linux_float_video_window)$";
            };
            float = true;
            pin = true;
            no_initial_focus = true;
          }
        ];
      };
    };
}
