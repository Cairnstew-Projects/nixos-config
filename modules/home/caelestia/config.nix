{ config, lib, pkgs, ... }:

let
  cfg = config.my.programs.caelestia;

  jsonFormat = pkgs.formats.json { };

  settings = import ./settings.nix { inherit config lib; };

  shellJson = jsonFormat.generate "caelestia-shell.json" settings.shellSettings;
  cliJson = jsonFormat.generate "caelestia-cli.json" settings.cliSettings;
  libJson = jsonFormat.generate "caelestia-config.json" settings.libSettings;

  caelestiaBin = "${cfg.cli.package}/bin/caelestia";

  spotifyAssets = cfg.spotify.assets;

  # Caelestia's dashboard tab list and dashboard config schema are fixed at
  # build time in the shell package, so the Spotify tab is added by patching
  # the installed shell tree: install Spotify.qml + its `spotify/` helpers
  # (inherited from the upstream spotify-playlist-manager package output) and
  # insert the tab/Component after Media in Content.qml. The backend command
  # injected into Backend.qml is the `spotify` wrapper (env file + cache path).
  shellPackage =
    if cfg.spotify.enable then
      cfg.package.overrideAttrs
        (old: {
          nativeBuildInputs = (old.nativeBuildInputs or [ ]) ++ [ pkgs.python3 ];

          postInstall = (old.postInstall or "") + ''
            install -d $out/share/caelestia-shell/modules/dashboard/spotify
            install -m 0644 ${spotifyAssets}/Spotify.qml $out/share/caelestia-shell/modules/dashboard/Spotify.qml
            install -m 0644 ${spotifyAssets}/spotify/*.qml $out/share/caelestia-shell/modules/dashboard/spotify/
            python3 ${spotifyAssets}/patch_shell.py \
              $out/share/caelestia-shell/modules/dashboard \
              ${lib.escapeShellArg cfg.spotify.command}
          '';
        })
    else
      cfg.package;
in
{
  config = lib.mkIf cfg.enable {
    home.packages = [ shellPackage ] ++ lib.optional cfg.cli.enable cfg.cli.package;

    xdg.configFile."caelestia/shell.json".source = shellJson;
    xdg.configFile."caelestia/config.json".source = libJson;

    xdg.configFile."caelestia/cli.json" = lib.mkIf cfg.cli.enable {
      source = cliJson;
    };

    home.sessionVariables = lib.mkIf (cfg.wallpapersDir != null) {
      CAELESTIA_WALLPAPERS_DIR = "${cfg.wallpapersDir}";
    };

    # Caelestia keeps two pieces of runtime state for dynamic theming:
    #   ~/.local/state/caelestia/wallpaper/path.txt  (current wallpaper)
    #   ~/.local/state/caelestia/scheme.json         (scheme name/flavour/mode)
    # Writing path.txt alone is not enough: the shell uses its static default
    # scheme unless scheme.json names `dynamic` (and the CLI's dynamic colour
    # generation needs the thumbnail symlink created by `wallpaper -f`).
    # Seed both through the CLI after Home Manager writes the config files;
    # the `caelestia wallpaper`/`scheme get` queries make this idempotent.
    home.activation.caelestiaDynamicScheme = lib.mkIf (cfg.wallpaper != null) (
      lib.hm.dag.entryAfter [ "linkGeneration" ] ''
        caelestia_bin=${lib.escapeShellArg caelestiaBin}
        caelestia_wall=${lib.escapeShellArg "${cfg.wallpaper}"}
        caelestia_state_dir="''${XDG_STATE_HOME:-$HOME/.local/state}/caelestia"
        caelestia_marker="$caelestia_state_dir/nix-wallpaper"

        if [ ! -r "$caelestia_wall" ]; then
          echo "caelestia: wallpaper $caelestia_wall is not readable; skipping dynamic scheme setup" >&2
        else
          caelestia_last_nix="$(cat "$caelestia_marker" 2>/dev/null || true)"
          caelestia_should_seed=0
          if [ "$caelestia_last_nix" != "$caelestia_wall" ] \
            || [ ! -e "$caelestia_state_dir/wallpaper/path.txt" ] \
            || [ ! -e "$caelestia_state_dir/wallpaper/thumbnail.jpg" ]; then
            caelestia_should_seed=1
          fi

          if [ "$caelestia_should_seed" -eq 1 ]; then
            if $DRY_RUN_CMD "$caelestia_bin" wallpaper -f "$caelestia_wall" --no-smart; then
              $DRY_RUN_CMD mkdir -p "$caelestia_state_dir"
              printf '%s\n' "$caelestia_wall" | $DRY_RUN_CMD tee "$caelestia_marker" >/dev/null || true
            else
              echo "caelestia: failed to register wallpaper $caelestia_wall" >&2
            fi
          fi

          if [ "$caelestia_should_seed" -eq 1 ] || [ ! -e "$caelestia_state_dir/scheme.json" ]; then
            caelestia_current_scheme="$("$caelestia_bin" scheme get -n 2>/dev/null || true)"
            if [ "$caelestia_current_scheme" != "dynamic" ]; then
              $DRY_RUN_CMD "$caelestia_bin" scheme set -n dynamic \
                || echo "caelestia: failed to switch to the dynamic scheme" >&2
            fi
          fi
        fi
      ''
    );

    systemd.user.services.caelestia = lib.mkIf cfg.systemd.enable {
      Unit = {
        Description = "Caelestia Quickshell desktop shell";
        After = [ cfg.systemd.target ];
        PartOf = [ cfg.systemd.target ];
        # Config changes rewrite the generated JSON; restart onto them.
        X-Restart-Triggers = [ "${shellJson}" "${libJson}" ];
      };

      Service = {
        Type = "exec";
        ExecStart = "${shellPackage}/bin/caelestia-shell";
        Restart = "on-failure";
        RestartSec = "5s";
        TimeoutStopSec = "5s";
        Environment =
          [ "QT_QPA_PLATFORM=wayland" ]
          ++ lib.optional (cfg.wallpapersDir != null) "CAELESTIA_WALLPAPERS_DIR=${cfg.wallpapersDir}"
          ++ cfg.systemd.environment;
        Slice = "session.slice";
      };

      Install.WantedBy = [ cfg.systemd.target ];
    };
  };
}
