# handy — dictation. SUPER+ALT+D starts a recording and SUPER+ALT+D again stops
# it; the words are typed into the focused window. The model and the microphone
# are chosen once in Handy's own window, opened from its tray icon.
{ pkgs, ... }:
{
  config = {
    environment.systemPackages = [ pkgs.handy ];

    habit.home =
      { lib, ... }:
      {
        systemd.user.services.handy = {
          Unit = {
            Description = "Handy dictation";
            PartOf = [ "graphical-session.target" ];
            After = [ "graphical-session.target" ];
          };
          Service = {
            ExecStart = "${pkgs.handy}/bin/handy --start-hidden";
            Restart = "on-failure";
            RestartSec = 5;
          };
          Install.WantedBy = [ "graphical-session.target" ];
        };

        # Handy types the transcript with wtype the moment it is ready, while
        # SUPER+ALT may still be held: the bind waits for the key to come up, and
        # share_states = 0 keeps held physical modifiers off wtype's keys, which
        # would otherwise turn each typed letter into a SUPER+ALT hotkey.
        wayland.windowManager.hyprland.settings = {
          config.input.virtualkeyboard.share_states = 0;
          bind = [
            {
              _args = [
                "SUPER + ALT + D"
                (lib.generators.mkLuaInline ''hl.dsp.exec_cmd("handy --toggle-transcription")'')
                { release = true; }
              ];
            }
          ];
        };
      };
  };
}
