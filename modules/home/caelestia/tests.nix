{ config, lib, pkgs, ... }:

let
  cfg = config.my.programs.caelestia;

  badTemplates = lib.filterAttrs
    (_: tpl: (tpl.text != null) == (tpl.source != null))
    cfg.theme.templates;

  badContrastTemplates = lib.filterAttrs
    (_: tpl: tpl.contrastMode && (tpl.contrastRatio < 1.0 || tpl.contrastRatio > 21.0))
    cfg.theme.templates;

  hasContrastTemplates = lib.any (tpl: tpl.contrastMode) (lib.attrValues cfg.theme.templates);
in
{
  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = pkgs.stdenv.hostPlatform.isLinux;
        message = "my.programs.caelestia is Linux-only (Wayland/Hyprland shell); it cannot be enabled on ${pkgs.stdenv.hostPlatform.system}.";
      }
      {
        assertion = cfg.wallpaper == null || cfg.cli.enable;
        message = "my.programs.caelestia.wallpaper requires my.programs.caelestia.cli.enable = true (activation uses the Caelestia CLI to initialise the dynamic scheme).";
      }
      {
        assertion = !cfg.systemd.enable || cfg.systemd.target != "";
        message = "my.programs.caelestia.systemd.target must not be empty.";
      }
      {
        assertion = !cfg.spotify.enable || cfg.spotify.command != "";
        message = "my.programs.caelestia.spotify.command must not be empty.";
      }
      {
        assertion = config.xdg.configFile ? "caelestia/shell.json";
        message = "my.programs.caelestia: expected ~/.config/caelestia/shell.json to be generated.";
      }
      {
        assertion = config.xdg.configFile ? "caelestia/config.json";
        message = "my.programs.caelestia: expected ~/.config/caelestia/config.json to be generated.";
      }
      {
        assertion = cfg.wallpapersDir == null || config.xdg.configFile ? "caelestia/config.json";
        message = "my.programs.caelestia.wallpapersDir requires ~/.config/caelestia/config.json to be generated.";
      }
      {
        assertion = !cfg.cli.enable || config.xdg.configFile ? "caelestia/cli.json";
        message = "my.programs.caelestia.cli.enable = true requires ~/.config/caelestia/cli.json to be generated.";
      }
      {
        assertion =
          !cfg.theme.enable
          || cfg.theme.templates == { }
          || cfg.cli.enable;
        message = "my.programs.caelestia.theme.templates requires my.programs.caelestia.cli.enable = true (the Caelestia CLI renders the templates).";
      }
      {
        assertion =
          !cfg.theme.enable
          || lib.all
            (name: config.xdg.configFile ? "caelestia/templates/${name}")
            (lib.attrNames cfg.theme.templates);
        message = "my.programs.caelestia.theme.enable = true requires every template to be installed under ~/.config/caelestia/templates/<name>.";
      }
      {
        assertion = badTemplates == { };
        message = "my.programs.caelestia.theme.templates.${toString (builtins.head (builtins.attrNames badTemplates))}: set exactly one of `text` or `source`.";
      }
      {
        assertion = badContrastTemplates == { };
        message = "my.programs.caelestia.theme.templates.${toString (builtins.head (builtins.attrNames badContrastTemplates))}: contrastRatio must be between 1.0 and 21.0.";
      }
      {
        assertion =
          !cfg.theme.enable
          || !hasContrastTemplates
          || lib.any
            (hook: lib.hasInfix "caelestia-theme-contrast-apply" hook)
            cfg.theme.postHooks;
        message = "my.programs.caelestia.theme.templates.*.contrastMode requires the contrast-apply post-hook so scheme/wallpaper changes stay contrast-adjusted.";
      }
      {
        assertion = !cfg.theme.pointer || cfg.theme.pointerFile != "";
        message = "my.programs.caelestia.theme.pointerFile must not be empty.";
      }
      {
        assertion = !(cfg.mcp.enable && cfg.mcp.automation.enable) || cfg.mcp.enable;
        message = "my.programs.caelestia.mcp.automation.enable requires my.programs.caelestia.mcp.enable.";
      }
      {
        assertion =
          !(cfg.enable && cfg.mcp.enable)
          || (
            config.my.programs.opencode.mcp ? caelestia
            && config.my.programs.opencode.mcp.caelestia.enabled
          );
        message = "my.programs.caelestia.mcp.enable registers my.programs.opencode.mcp.caelestia, but it is missing.";
      }
      {
        assertion = cfg.mcp.cacheDir != "" && cfg.mcp.spotifyRepo != "";
        message = "my.programs.caelestia.mcp.cacheDir and spotifyRepo must be non-empty paths.";
      }
    ];
  };
}
