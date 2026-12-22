{ lib, flake, ... }:

let
  types = lib.types;
in
{
  options.my.programs.caelestia.apps = {
    terminal = lib.mkOption {
      type = types.listOf types.str;
      default = [ (flake.config.preferences.terminal or "ghostty") ];
      description = "Terminal command Caelestia launches (`general.apps.terminal`).";
    };

    explorer = lib.mkOption {
      type = types.listOf types.str;
      default = [ "thunar" ];
      description = "File manager command Caelestia launches (`general.apps.explorer`).";
    };

    audio = lib.mkOption {
      type = types.listOf types.str;
      default = [ "pavucontrol" ];
      description = "Audio control command Caelestia launches (`general.apps.audio`).";
    };

    playback = lib.mkOption {
      type = types.listOf types.str;
      default = [ "mpv" ];
      description = "Media player command Caelestia launches (`general.apps.playback`).";
    };
  };
}
