# Applications graphiques par catégorie (`gui.pkgs.<catégorie>`), partagées avec modules/home
pkgs: with pkgs;
{
  base = [
    thunderbird
    onlyoffice-desktopeditors
    calibre
    pinta
    imagemagick
    #pdfsam-basic
    #pdfslicer
    keepassxc
    #alacritty

    clementine
    vlc
    mpv
    #mplayer
    smplayer
    yt-dlp

    wine
    #anydesk
    #barrier
    ntfs3g
    nextcloud-client
  ];
  android = [
    better-adb-sync
  ];
  game = [
    wesnoth
    appimage-run
    discord
  ];
  art = [
    krita
    gimp
    darktable
    inkscape
  ];
  "3d" = [
    #cura
    freecad
  ];
  audio = [
    audacity
    picard
  ];
  video = [
    mkvtoolnix
    mkvtoolnix-cli
    makemkv
    obs-studio
    #openshot-qt
    #olive-editor
    shotcut
    aegisub
    kodi
    ffmpeg
    davinci-resolve
  ];
}
