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

        wayland.windowManager.hyprland.settings.bind = [
          {
            _args = [
              "SUPER + ALT + D"
              (lib.generators.mkLuaInline ''hl.dsp.exec_cmd("handy --toggle-transcription")'')
            ];
          }
        ];
      };
  };
}
