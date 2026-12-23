{ config, lib, ... }:

let
  types = lib.types;
in
{
  options.my.programs.caelestia.spotify = {
    enable = lib.mkEnableOption "integrated Spotify client tab in the Caelestia dashboard";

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
