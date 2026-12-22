{ config, lib, pkgs, ... }:

let
  cfg = config.my.programs.poe2Filter;
  settingsDir = "${config.xdg.configHome}/poe2-filter-updater";
in
{
  config = lib.mkIf cfg.enable {
    home.packages = [ cfg.package ];

    # Application-menu launcher for the tray window.
    xdg.desktopEntries.poe2-filter = {
      name = "PoE2-Filter";
      comment = "Path of Exile 2 loot filters and Adaptive Filtering";
      icon = "applications-games";
      exec = "${cfg.package}/bin/poe2-filter %U";
      categories = [ "Utility" ];
      mimeType = [ "x-scheme-handler/poe2filters" ];
      terminal = false;
      settings.StartupWMClass = "poe2-filter";
    };

    # The app defaults `start_at_login` to true and, on every start, writes its
    # own ~/.config/autostart/PoE2 Filter.desktop pointing at the extracted
    # AppDir binary inside /nix/store — which fails without the FHS wrapper.
    # Seed the settings file once with it off so the app removes/never writes
    # that entry; Hyprland session startup is owned by services.nix instead.
    home.activation.poe2FilterSeedSettings = lib.mkIf cfg.startWithHyprland (
      lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        settings="${settingsDir}/settings.json"
        if [ ! -e "$settings" ]; then
          mkdir -p "${settingsDir}"
          printf '{"start_at_login":false}\n' > "$settings"
        fi
      ''
    );
  };
}
