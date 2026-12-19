{ lib, pkgs, flake, ... }:

let
  inherit (lib) mkOption mkEnableOption types;
  self = flake.inputs.self;
in
{
  options.my.programs.poe2Filter = {
    enable = mkEnableOption "PoE2 Filter desktop app (poe2filters.com loot filters + Adaptive Filtering)";

    package = mkOption {
      type = types.package;
      default = self.packages.${pkgs.stdenv.hostPlatform.system}.poe2-filter;
      defaultText = lib.literalExpression "self.packages.\${system}.poe2-filter";
      description = "PoE2 Filter package (the wrapped Tauri AppImage from packages/poe2-filter).";
    };

    autostart = mkOption {
      type = types.bool;
      default = true;
      description = ''
        Start the tray app in the background (<literal>--background</literal>) on
        graphical login, so it keeps the active filter updated and Adaptive
        Filtering follows the game log without opening the window first. Leave
        the in-app "Start at login" toggle off: Home Manager owns the autostart
        entry.
      '';
    };
  };
}
