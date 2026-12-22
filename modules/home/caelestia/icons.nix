{ config, lib, pkgs, ... }:

let
  cfg = config.my.programs.caelestia;
  iconsCfg = cfg.icons;
  types = lib.types;

  nullable = type: description: lib.mkOption {
    type = types.nullOr type;
    default = null;
    inherit description;
  };

  iconRuleType = types.submodule {
    options = {
      name = nullable types.str "Exact window class / app name to match.";
      regex = nullable types.str "Regular expression matched against the window class.";
      flags = nullable types.str "JavaScript regex flags for `regex` (e.g. `i`).";
      icon = lib.mkOption {
        type = types.str;
        example = "terminal";
        description = "Material Symbols icon name to show.";
      };
    };
  };

  traySubType = types.submodule {
    options = {
      icon = nullable types.str "Icon name for this tray item.";
      image = nullable types.str "Image path/URL for this tray item (wins over `icon`).";
    };
  };

  # Caelestia's default window icon rules only know Steam. These cover the
  # common applications in this config so workspace/active-window icons do not
  # fall back to the generic category icon. Extend or override by setting
  # `my.programs.caelestia.icons.windowRules.<label>`.
  defaultWindowRules = {
    steam = { regex = "steam(_app_(default|[0-9]+))?"; icon = "sports_esports"; };
    ghostty = { regex = "^(ghostty|com.mitchellh.ghostty)$"; icon = "terminal"; };
    opencode = { regex = "^(opencode|OpenCode)$"; icon = "terminal"; };
    helium = { regex = "^(helium|Helium)$"; icon = "web"; };
    firefox = { regex = "^(firefox|Firefox)$"; icon = "web"; };
    chromium = { regex = "^(chromium|Chromium|google-chrome)$"; icon = "web"; };
    qutebrowser = { regex = "^(qutebrowser)$"; icon = "web"; };
    spotify = { regex = "^(spotify|Spotify)$"; icon = "music_note"; };
    youtube-music = { regex = "^(YouTube Music|youtube-music)$"; icon = "music_note"; };
    discord = { regex = "^(discord|Discord)$"; icon = "forum"; };
    obsidian = { regex = "^(obsidian|Obsidian)$"; icon = "edit_note"; };
    thunderbird = { regex = "^(thunderbird|Thunderbird)$"; icon = "mail"; };
    vscode = { regex = "^(code|Code|code-url-handler)$"; icon = "code"; };
    zed = { regex = "^(zed|Zed)$"; icon = "code"; };
    thunar = { regex = "^(thunar|Thunar|org.gnome.Nautilus)$"; icon = "files"; };
    mpv = { regex = "^(mpv|mpv.net.mpv)$"; icon = "movie"; };
    obs-studio = { regex = "^(obs|obs-studio)$"; icon = "videocam"; };
    jellyfin = { regex = "^(jellyfin|Jellyfin)$"; icon = "live_tv"; };
    pavucontrol = { regex = "^(pavucontrol|org.pulseaudio.pavucontrol)$"; icon = "volume_up"; };
    poe2-filter = { regex = "^(poe2-filter)$"; icon = "filter_alt"; };
    vncviewer = { regex = "^(vncviewer|Vncviewer|tigervnc)$"; icon = "desktop_windows"; };
    project-zomboid = { regex = "^(ProjectZomboid|projectzomboid)$"; icon = "sports_esports"; };
    godot = { regex = "^(Godot|godot)$"; icon = "code"; };
    libreoffice = { regex = "^(libreoffice|soffice)$"; icon = "description"; };
    gimp = { regex = "^(gimp|Gimp)$"; icon = "image"; };
  };
in
{
  options.my.programs.caelestia.icons = {
    enable = lib.mkOption {
      type = types.bool;
      default = true;
      description = "Configure Caelestia icon rules and install the icon theme.";
    };

    package = lib.mkOption {
      type = types.nullOr types.package;
      default = pkgs.papirus-icon-theme;
      defaultText = lib.literalExpression "pkgs.papirus-icon-theme";
      description = ''
        Icon theme package to install. Caelestia defaults to Papirus-Dark /
        Papirus-Light; set to null to skip installation.
      '';
    };

    theme = nullable types.str "Fallback Caelestia icon theme (`theme.iconTheme` in `config.json`).";
    light = lib.mkOption {
      type = types.str;
      default = "Papirus-Light";
      description = "Icon theme used by Caelestia in light mode (`theme.iconThemeLight`).";
    };
    dark = lib.mkOption {
      type = types.str;
      default = "Papirus-Dark";
      description = "Icon theme used by Caelestia in dark mode (`theme.iconThemeDark`).";
    };

    gtk = lib.mkOption {
      type = types.bool;
      default = true;
      description = ''
        Also set the Home Manager GTK icon theme to `light`/`dark` following
        `my.theming.polarity`, so GTK apps and Qt/GTK consumers of the system
        icon theme see the same icons as Caelestia.
      '';
    };

    windowRules = lib.mkOption {
      type = types.attrsOf iconRuleType;
      default = defaultWindowRules;
      description = ''
        Window-class -> Material Symbols icon rules (`bar.workspaces.windowIcons`),
        keyed by a label so modules can add or override individual rules.
        Defaults cover the common apps in this config.
      '';
    };

    workspaceRules = lib.mkOption {
      type = types.attrsOf iconRuleType;
      default = { };
      description = "Workspace name -> icon rules (`bar.workspaces.workspaceIcons`).";
    };

    specialWorkspaceRules = lib.mkOption {
      type = types.attrsOf iconRuleType;
      default = { };
      description = ''
        Special workspace name -> icon rules
        (`bar.workspaces.specialWorkspaceIcons`). When empty, Caelestia's
        built-in rules are left untouched.
      '';
    };

    traySubs = lib.mkOption {
      type = types.attrsOf traySubType;
      default = { };
      description = ''
        Tray item id -> icon substitution (`bar.tray.iconSubs`), keyed by the
        tray item id. Useful when a tray app advertises a missing icon.
      '';
    };

    hiddenTrayIcons = lib.mkOption {
      type = types.listOf types.str;
      default = [ ];
      description = "Tray item ids to hide from the Caelestia bar (`bar.tray.hiddenIcons`).";
    };
  };

  config = lib.mkIf (cfg.enable && iconsCfg.enable) {
    home.packages = lib.optionals (iconsCfg.package != null) [ iconsCfg.package ];

    gtk = lib.mkIf (iconsCfg.gtk && iconsCfg.package != null) {
      enable = lib.mkDefault true;
      iconTheme = {
        name = if (config.my.theming.polarity or "dark") == "light" then iconsCfg.light else iconsCfg.dark;
        package = iconsCfg.package;
      };
    };
  };
}
