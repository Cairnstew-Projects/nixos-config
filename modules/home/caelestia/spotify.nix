{ config, lib, ... }:

let
  types = lib.types;
in
{
  options.my.programs.caelestia.spotify = {
    enable = lib.mkEnableOption "integrated Spotify client tab in the Caelestia dashboard";

    assets = lib.mkOption {
      type = types.str;
      default = "${config.services.spotify-playlist-manager.package}/share/spotify-playlist-manager/caelestia";
      defaultText = lib.literalExpression ''
        "''${config.services.spotify-playlist-manager.package}/share/spotify-playlist-manager/caelestia"
      '';
      description = ''
        Directory containing the Caelestia dashboard-tab QML assets
        (`Spotify.qml`, `spotify/*.qml`) and `patch_shell.py`, shipped by the
        upstream `spotify-playlist-manager` package so this repo does not vendor
        copies.
      '';
    };

    command = lib.mkOption {
      type = types.str;
      default = "${config.services.spotify-playlist-manager.customClient.package}/bin/spotify";
      defaultText = lib.literalExpression ''
        "''${config.services.spotify-playlist-manager.customClient.package}/bin/spotify"
      '';
      description = ''
        Executable invoked as `<command> ui <subcommand>` by the dashboard tab
        (playlists, playlist, search, play, rate, ratings, sync, now). Defaults
        to the `spotify` wrapper installed by the upstream
        `services.spotify-playlist-manager` Home Manager module, which sources
        the runtime credential file and sets the shared token cache path.
      '';
    };
  };
}
