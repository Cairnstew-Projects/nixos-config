# OpenCode ← Caelestia dynamic theme integration.
#
# Caelestia renders `caelestia-theme.json` into its state theme directory on
# every scheme/wallpaper change; the Caelestia theme module symlinks that
# rendered file to ~/.config/opencode/themes/caelestia.json. This module owns
# the template registration and the CLI theme selection, so it only activates
# on hosts where both OpenCode theming and Caelestia theming are enabled.
{ config, lib, ... }:

let
  cfg = config.my.programs.opencode;
  caelestia = config.my.programs.caelestia;
in
{
  config = lib.mkIf (cfg.enable && cfg.theme.enable && caelestia.enable && caelestia.theme.enable) {
    my.programs.caelestia.theme.templates."opencode.json" = {
      source = ./caelestia-theme.json;
      target = "~/.config/opencode/themes/caelestia.json";
      # The generated Material You palette can put muted text/comments too
      # close to the surface for comfortable reading in the TUI/editor; raise
      # foreground contrast deterministically while keeping the hue/saturation.
      contrastMode = true;
    };

    # OpenCode 2 reads the theme name from cli.json. Prefer the dynamic
    # Caelestia theme over the static stylix fallback set in
    # modules/nixos/homeManager/config.nix; mkOverride 900 beats that
    # mkDefault while still letting a host override with a normal definition.
    my.programs.opencode.cli.theme.name = lib.mkOverride 900 "caelestia";
  };
}
