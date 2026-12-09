# voxtype — dictation. SUPER+ALT+D starts a recording and SUPER+ALT+D again
# stops it; the words are typed into the focused window. Speech is turned into
# text on this machine by a Whisper model, which is fetched once by hand:
# `voxtype setup --download`. Until then the daemon runs and a recording says
# the model is missing.
{ pkgs, ... }:
{
  config = {
    environment.systemPackages = [ pkgs.voxtype ];

    habit.home =
      { lib, ... }:
      {
        systemd.user.services.voxtype = {
          Unit = {
            Description = "voxtype dictation daemon";
            PartOf = [ "graphical-session.target" ];
            After = [ "graphical-session.target" ];
          };
          Service = {
            ExecStart = "${pkgs.voxtype}/bin/voxtype daemon";
            Restart = "on-failure";
            RestartSec = 5;
          };
          Install.WantedBy = [ "graphical-session.target" ];
        };

        wayland.windowManager.hyprland.settings.bind = [
          {
            _args = [
              "SUPER + ALT + D"
              (lib.generators.mkLuaInline ''hl.dsp.exec_cmd("voxtype record toggle")'')
            ];
          }
        ];
      };
  };
}
