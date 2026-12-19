{ config, lib, pkgs, ... }:

let
  cfg = config.my.programs.poe2Filter;
in
{
  config = lib.mkIf cfg.enable {
    home.packages = [ cfg.package ];

    # Application-menu launcher for the tray window.
    xdg.desktopEntries.poe2-filter = {
      name = "PoE2-Filter";
      comment = "Path of Exile 2 loot filters and Adaptive Filtering";
      exec = "${cfg.package}/bin/poe2-filter %U";
      categories = [ "Utility" ];
      mimeType = [ "x-scheme-handler/poe2filters" ];
      terminal = false;
      settings.StartupWMClass = "poe2-filter";
    };

    # The app is a background tray process: Adaptive Filtering tails the
    # game's Client.txt and rewrites the .filter file in the filter folder as
    # level/area/class change. `--background` starts it without a window.
    #
    # File name matches what tauri-plugin-autostart uses on Linux (app_name
    # "PoE2 Filter"), so on first launch the app finds the entry already
    # enabled and does not rewrite it — its own version would point at the
    # extracted AppDir inside /nix/store, which GC can remove.
    home.file.".config/autostart/PoE2 Filter.desktop" = lib.mkIf cfg.autostart {
      text = ''
        [Desktop Entry]
        Type=Application
        Name=PoE2 Filter
        Exec=${cfg.package}/bin/poe2-filter --background
        StartupNotify=false
        Terminal=false
        X-GNOME-Autostart-enabled=true
      '';
    };
  };
}
