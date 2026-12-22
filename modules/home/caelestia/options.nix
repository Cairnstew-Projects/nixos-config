{ lib, pkgs, ... }:

let
  types = lib.types;
in
{
  options.my.programs.caelestia = {
    enable = lib.mkEnableOption "Caelestia Quickshell desktop shell";

    package = lib.mkOption {
      type = types.package;
      default = pkgs.caelestia-shell;
      defaultText = lib.literalExpression "pkgs.caelestia-shell";
      description = "Caelestia shell package (bar, launcher, dashboard, notifications, OSD, lock screen).";
    };

    settings = lib.mkOption {
      type = types.attrsOf types.anything;
      default = { };
      example = {
        background.wallpaperEnabled = false;
        appearance.transparency.enabled = true;
      };
      description = ''
        Raw Caelestia shell settings written to `~/.config/caelestia/shell.json`.
        Deep-merged **last**, after the typed `apps`, `ui`, `notifications`,
        `icons` and `theme` submodules, so anything set here wins. Prefer the
        typed submodules where they exist; use this as the escape hatch for
        new/rare upstream keys.
      '';
    };

    libSettings = lib.mkOption {
      type = types.attrsOf types.anything;
      default = { };
      description = ''
        Raw Caelestia core/lib settings written to `~/.config/caelestia/config.json`
        (paths, `scheme.smart`, theme targets), deep-merged last after the typed
        `theme`/`icons`/`wallpapersDir` options. `wallpapersDir` is a
        convenience alias for `paths.wallpapersDir`.
      '';
    };

    wallpapersDir = lib.mkOption {
      type = types.nullOr types.path;
      default = null;
      example = "/path/to/wallpapers";
      description = ''
        Directory scanned by the Caelestia shell's wallpaper picker (and
        exported as `CAELESTIA_WALLPAPERS_DIR` for the CLI). Written to
        `paths.wallpapersDir` in `~/.config/caelestia/config.json`. When null,
        Caelestia's default `~/Pictures/Wallpapers` is used.
      '';
    };

    cli = {
      enable = lib.mkOption {
        type = types.bool;
        default = true;
        description = ''
          Install the Caelestia CLI and write `~/.config/caelestia/cli.json`.
          Required when `wallpaper` is set: activation uses the CLI to
          initialise the wallpaper state and dynamic scheme.
        '';
      };

      package = lib.mkOption {
        type = types.package;
        default = pkgs.caelestia-cli;
        defaultText = lib.literalExpression "pkgs.caelestia-cli";
        description = "Caelestia CLI package (`caelestia` command).";
      };

      settings = lib.mkOption {
        type = types.attrsOf types.anything;
        default = { };
        description = ''
          Additional CLI settings written to `~/.config/caelestia/cli.json`,
          deep-merged over the module defaults. By default every CLI theme
          writer (`theme.enable*`) is disabled so the CLI never overwrites
          Nix-managed application configs.
        '';
      };
    };

    systemd = {
      enable = lib.mkOption {
        type = types.bool;
        default = true;
        description = "Run the Caelestia shell as a systemd user service.";
      };

      target = lib.mkOption {
        type = types.str;
        default = "hyprland-session.target";
        example = "graphical-session.target";
        description = "Systemd user target that starts (and owns) the Caelestia shell service.";
      };

      environment = lib.mkOption {
        type = types.listOf types.str;
        default = [ ];
        example = [ "QT_QPA_PLATFORMTHEME=gtk3" ];
        description = "Extra environment variables for the Caelestia shell service.";
      };
    };

    wallpaper = lib.mkOption {
      type = types.nullOr types.path;
      default = null;
      example = "/path/to/wallpaper.jpg";
      description = ''
        Wallpaper file to register with Caelestia for the dynamic
        wallpaper-derived Material You scheme. When set, activation writes
        Caelestia's wallpaper state and switches its scheme to `dynamic`.
        The shell's own wallpaper layer stays controlled by
        `ui.background.wallpaperEnabled` (or raw
        `settings.background.wallpaperEnabled`).
      '';
    };
  };
}
