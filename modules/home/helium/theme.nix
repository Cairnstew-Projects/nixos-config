# Helium theming — dynamic Caelestia palette + new-tab background.
#
# Helium's UI chrome follows the `BrowserThemeColor` / `BrowserColorScheme`
# policy in `/etc/chromium/policies/managed`, and the new-tab page renders
# `<profile>/Default/background.jpg`. Both are refreshed from Caelestia's live
# `scheme.json` by `helium-theme-sync`:
#
#   * activation runs the sync once, so the browser matches the current scheme
#     even after a rebuild;
#   * on Caelestia hosts the sync is registered as a Caelestia `postHooks`
#     command, so every wallpaper/scheme apply (including the shell picker,
#     which delegates to the CLI) updates both surfaces immediately.
#
# When Caelestia is not enabled (or its scheme file is not available yet) the
# sync falls back to this app's resolved `my.theming` palette and polarity.
# The root policy write goes through the narrow NOPASSWD helper installed by
# `modules/nixos/helium/theme.nix`.
{ config, lib, pkgs, ... }:

let
  cfg = config.my.programs.helium;

  themeLib = import ../../../lib/theme.nix { inherit lib; };

  # Helium content-sniffs the file, so the `.jpg` name it uses is irrelevant.
  # `pkgs.python3` writes the PNG (stdlib zlib/struct) — Nix has no encoder.
  fallbackBackground = cfg.theme.palette.background;
  fallbackSurface = lib.removePrefix "#" (cfg.theme.palette.surface or cfg.theme.palette.background);
  fallbackMode = if (config.my.theming.polarity or "dark") == "light" then "light" else "dark";

  schemeFile = config.my.programs.caelestia.theme.schemeFile;
  policyHelper = "/run/current-system/sw/bin/helium-caelestia-policy";

  themeSync = pkgs.writeShellApplication {
    name = "helium-theme-sync";
    runtimeInputs = [ pkgs.python3 pkgs.jq pkgs.coreutils ];
    text = ''
      set -euo pipefail

      profile=${lib.escapeShellArg cfg.profileDir}
      scheme_file=${lib.escapeShellArg schemeFile}
      bg=${lib.escapeShellArg fallbackBackground}
      surface=${lib.escapeShellArg fallbackSurface}
      mode=${lib.escapeShellArg fallbackMode}

      if [ -r "$scheme_file" ]; then
        c_bg="$(jq -r '.colours.background // empty' "$scheme_file" 2>/dev/null || true)"
        c_surface="$(jq -r '.colours.surface // empty' "$scheme_file" 2>/dev/null || true)"
        c_mode="$(jq -r '.mode // empty' "$scheme_file" 2>/dev/null || true)"
        if [[ "$c_bg" =~ ^[0-9a-fA-F]{6}$ ]]; then
          bg="#$c_bg"
        fi
        if [[ "$c_surface" =~ ^[0-9a-fA-F]{6}$ ]]; then
          surface="$c_surface"
        fi
        if [ "$c_mode" = "light" ] || [ "$c_mode" = "dark" ]; then
          mode="$c_mode"
        fi
      fi

      # New-tab wallpaper: a solid PNG in the palette's background role.
      if [ ! -d "$profile/Default" ]; then
        mkdir -p "$profile/Default"
        chmod 0700 "$profile" "$profile/Default"
      fi
      tmp="$profile/Default/background.jpg.tmp"
      python3 ${./assets/solid-png.py} "$bg" "$tmp"
      chmod 0600 "$tmp"
      mv -f "$tmp" "$profile/Default/background.jpg"

      # Browser chrome theme policy (root helper validates the arguments).
      # Home Manager activation runs with a minimal PATH, so prefer NixOS's
      # setuid wrapper over a `sudo` lookup; `command -v` is only a fallback.
      sudo_bin=/run/wrappers/bin/sudo
      if [ ! -x "$sudo_bin" ]; then
        sudo_bin="$(command -v sudo || true)"
      fi
      if [ -x ${lib.escapeShellArg policyHelper} ]; then
        if [ -z "$sudo_bin" ] || ! "$sudo_bin" -n ${lib.escapeShellArg policyHelper} "$surface" "$mode"; then
          echo "helium-theme-sync: could not update the browser theme policy (${policyHelper} failed)" >&2
        fi
      else
        echo "helium-theme-sync: ${policyHelper} not found; skipping browser theme policy" >&2
      fi
    '';
  };
in
{
  # Declared here, not in options.nix: this is Helium's only theming surface.
  options.my.programs.helium.theme = themeLib.mkAppTheme {
    base = config.my.theming.colors;
    extraOptions =
      { ... }:
      {
        syncPackage = lib.mkOption {
          type = lib.types.package;
          readOnly = true;
          internal = true;
          default = themeSync;
          defaultText = lib.literalExpression ''
            the `helium-theme-sync` script derivation
          '';
          description = ''
            Derived sync script: writes `Default/background.jpg` and updates the
            Chromium theme policy from Caelestia's `scheme.json` (falling back
            to this app's resolved palette). Read-only; activation runs it and
            Caelestia's post-hook invokes it on every scheme apply.
          '';
        };
      };
  };

  config = lib.mkIf (cfg.enable && cfg.theme.enable) {
    # Written on every activation (idempotent): Nix owns the wallpaper and the
    # browser chrome policy, so a Customize Chrome change is reverted on the
    # next switch or Caelestia scheme apply.
    home.activation.seedHeliumBackground =
      lib.hm.dag.entryAfter [ "linkGeneration" ] ''
        $DRY_RUN_CMD ${cfg.theme.syncPackage}/bin/helium-theme-sync \
          || echo "helium: theme sync failed" >&2
      '';

    # Refresh Helium whenever Caelestia applies a scheme or wallpaper.
    my.programs.caelestia.theme.postHooks =
      lib.mkIf (config.my.programs.caelestia.enable && config.my.programs.caelestia.theme.enable) [
        "${cfg.theme.syncPackage}/bin/helium-theme-sync"
      ];
  };
}
