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

    startWithHyprland = mkOption {
      type = types.bool;
      default = true;
      description = ''
        Run the tray app in the background (<literal>--background</literal>) as a
        systemd user service bound to <literal>hyprland-session.target</literal>
        (<literal>poe2-filter.service</literal>), so it keeps the active filter
        updated and Adaptive Filtering follows the game log whenever the Hyprland
        session is up. Nothing is written to <literal>~/.config/autostart</literal>;
        leave the app's own "Start when my computer starts" switch off.
      '';
    };
  };
}
