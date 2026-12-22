{ config, lib, pkgs, ... }:

let
  cfg = config.my.programs.caelestia;
  themeCfg = cfg.theme;
  types = lib.types;

  templateType = types.submodule {
    options = {
      text = lib.mkOption {
        type = types.nullOr types.lines;
        default = null;
        description = ''
          Inline template content. Caelestia renders it with `{{ colour.form }}`
          (e.g. `{{ primary.hex }}`) and `{{ mode }}` placeholders whenever the
          scheme is applied.
        '';
      };

      source = lib.mkOption {
        type = types.nullOr types.path;
        default = null;
        description = "Template file to use instead of `text`.";
      };

      target = lib.mkOption {
        type = types.str;
        example = "~/.config/my-app/theme.json";
        description = ''
          Path that should expose the rendered template. Activation creates a
          symlink here pointing at Caelestia's rendered file
          (`renderedThemesDir/<name>`). Relative paths resolve against `$HOME`;
          `~` is expanded.
        '';
      };

      contrastMode = lib.mkOption {
        type = types.bool;
        default = false;
        description = ''
          Raise low-contrast foreground colours in the rendered template until
          they meet `contrastRatio` against the template's `background` colour.
          Deterministic: preserves hue and saturation and only adjusts lightness
          (lightens on dark backgrounds, darkens on light backgrounds). Keys
          that are background/border layers (`*background*`, `*Bg`, `border`,
          `borderSubtle`, `shadow`, `scrim`) are left unchanged. Currently
          supports JSON templates with `#rrggbb` colours.
        '';
      };

      contrastRatio = lib.mkOption {
        type = types.float;
        default = 7.0;
        description = ''
          Minimum WCAG contrast ratio for `contrastMode` (1–21; default 7.0 is
          WCAG AAA for normal text). Ignored when `contrastMode = false`.
        '';
      };
    };
  };

  # Caelestia's CLI scans ~/.config/caelestia/templates and renders every file
  # it finds into ~/.local/state/caelestia/theme/<name> (see
  # caelestia/utils/theme.py: apply_user_templates / user_templates_dir).
  templatesDir = "${config.xdg.configHome}/caelestia/templates";
  renderedThemesDir = "${stateDir}/theme";

  # Targets are user-facing paths: expand ~ and resolve relative paths against
  # $HOME at evaluation time so activation can create the symlinks directly.
  expandTarget = p:
    if lib.hasPrefix "~/" p then
      "${config.home.homeDirectory}/${lib.removePrefix "~/" p}"
    else if lib.hasPrefix "/" p then
      p
    else
      "${config.home.homeDirectory}/${p}";

  templateTargets = lib.mapAttrsToList
    (name: tpl: { inherit name; target = expandTarget tpl.target; })
    themeCfg.templates;

  contrastTemplates = lib.filterAttrs (_: tpl: tpl.contrastMode) themeCfg.templates;

  contrastApply = pkgs.writeShellApplication {
    name = "caelestia-theme-contrast-apply";
    runtimeInputs = [ pkgs.python3 ];
    text = ''
      set -euo pipefail
      ${lib.concatStringsSep "\n" (lib.mapAttrsToList
        (name: tpl: ''
          file=${lib.escapeShellArg "${renderedThemesDir}/${name}"}
          if [ -f "$file" ]; then
            python3 ${./assets/contrast-theme.py} ${toString tpl.contrastRatio} "$file"
          fi
        '')
        contrastTemplates)}
    '';
  };

  stateDir = "${config.xdg.stateHome}/caelestia";
  schemeFile = "${stateDir}/scheme.json";
  sequencesFile = "${stateDir}/sequences.txt";
  hyprSchemeFile = "${config.xdg.configHome}/caelestia/hypr/scheme/current.lua";

  knownTargets = [
    "terminal"
    "hypr"
    "discord"
    "spicetify"
    "pandora"
    "fuzzel"
    "btop"
    "nvtop"
    "htop"
    "gtk"
    "qt"
    "warp"
    "chromium"
    "zed"
    "cava"
  ];
in
{
  options.my.programs.caelestia.theme = {
    enable = lib.mkOption {
      type = types.bool;
      default = true;
      description = ''
        Apply the Caelestia theme integration: dynamic theme pointers, custom
        template rendering, theme targets and environment variables. Set to
        false to keep the shell enabled but let Caelestia own its theme config.
      '';
    };

    targets = lib.mkOption {
      type = types.attrsOf types.bool;
      default = lib.genAttrs knownTargets (_: false);
      description = ''
        Caelestia theme targets. Written to `theme.targets.*` in
        `config.json` (newer shell/lib) and to the corresponding
        `theme.enable*` flags in `cli.json` (the CLI that the nixpkgs 2.5.x
        shell delegates scheme/wallpaper applies to). Every target is disabled
        by default so the shell's wallpaper picker and CLI never overwrite
        Nix-managed application configs. Enable individual targets when you
        want Caelestia to manage that app's theme files.
      '';
    };

    postHook = lib.mkOption {
      type = types.str;
      default = "";
      example = "my-theme-reload";
      description = ''
        Shell command Caelestia runs after applying a scheme
        (`theme.postHook` in `config.json` and `cli.json`). Receives
        `SCHEME_NAME`, `SCHEME_FLAVOUR`, `SCHEME_MODE` and `SCHEME_COLOURS`
        in its environment.
      '';
    };

    postHooks = lib.mkOption {
      type = types.listOf types.str;
      default = [ ];
      example = [ "my-theme-reload" ];
      description = ''
        Additional commands run after each scheme apply, appended after
        `postHook`. Modules use this to hook their own theme consumers without
        clobbering a user-supplied `postHook`. The list is joined with
        newlines into the effective post-hook command.
      '';
    };

    smart = {
      mode = lib.mkOption {
        type = types.nullOr types.bool;
        default = null;
        description = "Let the dynamic scheme choose light/dark from the wallpaper (`scheme.smart.mode`).";
      };

      flavour = lib.mkOption {
        type = types.nullOr types.bool;
        default = null;
        description = "Let the dynamic scheme choose the flavour from the wallpaper (`scheme.smart.flavour`).";
      };
    };

    templates = lib.mkOption {
      type = types.attrsOf templateType;
      default = { };
      example = {
        my-app = {
          text = ''
            {
              "background": "{{ surface.hex }}",
              "foreground": "{{ onSurface.hex }}",
              "accent": "{{ primary.hex }}",
              "mode": "{{ mode }}"
            }
          '';
          target = "~/.config/my-app/theme.json";
        };
      };
      description = ''
        Custom Caelestia theme templates, keyed by template file name. Each
        entry is written under `~/.config/caelestia/templates/<name>`; the
        Caelestia CLI renders it to `~/.local/state/caelestia/theme/<name>` on
        every scheme/wallpaper change, and activation points `target` at that
        rendered file with a symlink. This is the supported way for custom
        software to follow Caelestia's dynamic Material You palette.
      '';
    };

    pointer = lib.mkOption {
      type = types.bool;
      default = true;
      description = ''
        Create a stable symlink at `pointerFile` pointing at Caelestia's
        dynamic scheme state (`stateDir/scheme.json`) so custom software has a
        predictable path to the current palette.
      '';
    };

    pointerFile = lib.mkOption {
      type = types.str;
      default = "${config.xdg.configHome}/caelestia/theme/current.json";
      defaultText = lib.literalExpression ''"''${config.xdg.configHome}/caelestia/theme/current.json"'';
      description = ''
        Stable path for the dynamic theme pointer symlink. Also exported as
        `CAELESTIA_THEME_FILE` when `pointer` is enabled.
      '';
    };

    stateDir = lib.mkOption {
      type = types.str;
      readOnly = true;
      default = stateDir;
      description = "Caelestia runtime state directory (`$XDG_STATE_HOME/caelestia`).";
    };

    schemeFile = lib.mkOption {
      type = types.str;
      readOnly = true;
      default = schemeFile;
      description = ''
        Caelestia's live dynamic scheme JSON (`stateDir/scheme.json`). Contains
        `name`, `flavour`, `mode` and the full Material You `colours` map.
        Exported as `CAELESTIA_SCHEME_FILE`.
      '';
    };

    sequencesFile = lib.mkOption {
      type = types.str;
      readOnly = true;
      default = sequencesFile;
      description = ''
        Terminal ANSI escape sequences written by Caelestia's terminal theme
        target (`stateDir/sequences.txt`). Exported as
        `CAELESTIA_SEQUENCES_FILE`.
      '';
    };

    hyprSchemeFile = lib.mkOption {
      type = types.str;
      readOnly = true;
      default = hyprSchemeFile;
      description = ''
        Lua scheme file Caelestia writes when `theme.targets.hypr` is enabled
        (`~/.config/caelestia/hypr/scheme/current.lua`).
      '';
    };

    templatesDir = lib.mkOption {
      type = types.str;
      readOnly = true;
      default = templatesDir;
      description = ''
        Directory the Caelestia CLI scans for custom templates
        (`~/.config/caelestia/templates`).
      '';
    };

    renderedThemesDir = lib.mkOption {
      type = types.str;
      readOnly = true;
      default = renderedThemesDir;
      description = ''
        Directory Caelestia renders custom templates into
        (`~/.local/state/caelestia/theme`).
      '';
    };
  };

  config = lib.mkIf (cfg.enable && themeCfg.enable) {
    xdg.configFile = lib.mapAttrs'
      (name: tpl:
        lib.nameValuePair "caelestia/templates/${name}" (
          if tpl.text != null then { text = tpl.text; } else { source = tpl.source; }
        ))
      themeCfg.templates;

    home.sessionVariables = {
      CAELESTIA_SCHEME_FILE = schemeFile;
      CAELESTIA_THEME_FILE = if themeCfg.pointer then themeCfg.pointerFile else schemeFile;
      CAELESTIA_SEQUENCES_FILE = sequencesFile;
      CAELESTIA_THEMES_DIR = templatesDir;
    };

    home.activation.caelestiaThemePointer = lib.mkIf themeCfg.pointer (
      lib.hm.dag.entryAfter [ "linkGeneration" ] ''
        pointer=${lib.escapeShellArg themeCfg.pointerFile}
        case "$pointer" in
          "~/"*) pointer="$HOME/''${pointer#\~/}" ;;
        esac
        scheme=${lib.escapeShellArg schemeFile}
        $DRY_RUN_CMD mkdir -p "$(dirname "$pointer")"
        $DRY_RUN_CMD ln -sfn "$scheme" "$pointer"
      ''
    );

    # Point every configured template target at the file Caelestia renders for
    # it, then re-apply the current scheme so the rendered files exist after a
    # template change (apply_user_templates runs inside apply_colours). Guarded
    # on scheme.json so this never creates a default scheme before
    # caelestiaDynamicScheme has seeded the wallpaper-derived one.
    home.activation.caelestiaThemeTemplates = lib.mkIf (themeCfg.templates != { }) (
      lib.hm.dag.entryAfter [ "linkGeneration" ] ''
        caelestia_bin=${lib.escapeShellArg "${cfg.cli.package}/bin/caelestia"}
        scheme_file=${lib.escapeShellArg schemeFile}
        ${lib.concatStringsSep "\n" (map (t: ''
          target=${lib.escapeShellArg t.target}
          $DRY_RUN_CMD mkdir -p "$(dirname "$target")"
          $DRY_RUN_CMD ln -sfn ${lib.escapeShellArg "${renderedThemesDir}/${t.name}"} "$target"
        '') templateTargets)}
        if [ -r "$scheme_file" ] && [ -x "$caelestia_bin" ]; then
          caelestia_scheme="$("$caelestia_bin" scheme get -n 2>/dev/null || true)"
          if [ -n "$caelestia_scheme" ]; then
            $DRY_RUN_CMD "$caelestia_bin" scheme set -n "$caelestia_scheme" \
              || echo "caelestia: failed to render custom theme templates" >&2
          fi
        fi
        ${lib.optionalString (contrastTemplates != { }) ''
          $DRY_RUN_CMD ${contrastApply}/bin/caelestia-theme-contrast-apply \
            || echo "caelestia: failed to apply contrast mode to rendered themes" >&2
        ''}
      ''
    );

    # Contrast mode runs after Caelestia renders custom templates (the CLI's
    # post-hook runs after apply_user_templates), so every scheme/wallpaper
    # change gets the contrast-adjusted output.
    my.programs.caelestia.theme.postHooks = lib.mkIf (contrastTemplates != { }) [
      "${contrastApply}/bin/caelestia-theme-contrast-apply"
    ];
  };
}
