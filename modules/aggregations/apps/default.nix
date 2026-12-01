# apps — the applications a person works in, on top of a `desktop` session.
#
# Nothing here keeps a session running: a host that wants a few of them names
# those by catalogue name instead of selecting the group.
{
  description = "Desktop applications, on top of the desktop session.";

  system = {
    members = [
      "mission-center"
      "file-roller"
      "gparted"
      "mpv"
      "vlc"
      "strawberry"
      "obs-studio"
      "losslesscut-bin"
      "scrcpy"
      "zen-browser"
      "chromium"
      "libreoffice"
      "qbittorrent"
      "nicotine-plus"
      "zoom-us"
      "obsidian"
      "anki-bin"
      "limusic"
      "gimp3-with-plugins"
      "webcamoid"
      "orca-slicer"
    ];

    module.programs.virt-manager.enable = true;
  };

  home.members = [
    "foliate"
    "vesktop"
    "virtmanager"
  ];
}
