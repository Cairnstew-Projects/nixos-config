# Root helper for Helium's dynamic browser chrome theme.
#
# Helium only reads BrowserThemeColor/BrowserColorScheme from
# /etc/chromium/policies/{managed,recommended} (verified with strace; see
# README.md), so the Caelestia integration needs a narrow root helper to update
# the policy on every wallpaper/scheme change. This mirrors caelestia-lib's
# `caelestia-chromium-policy` helper: validate the arguments, write
# `/etc/chromium/policies/managed/caelestia.json` atomically, and allow the
# desktop user to invoke only this helper through sudo.
{ config, lib, pkgs, flake, ... }:
let
  inherit (flake.config.me) username;

  policyHelper = pkgs.writeShellApplication {
    name = "helium-caelestia-policy";
    runtimeInputs = [ pkgs.coreutils ];
    text = ''
      set -euo pipefail

      if [ "$#" -ne 2 ]; then
        echo "usage: helium-caelestia-policy <rrggbb> <dark|light>" >&2
        exit 2
      fi

      colour="$1"
      mode="$2"

      case "$colour" in
        *[!0-9a-fA-F]*|"")
          echo "helium-caelestia-policy: invalid colour: $colour" >&2
          exit 2
          ;;
      esac
      if [ "''${#colour}" -ne 6 ]; then
        echo "helium-caelestia-policy: colour must be 6 hex digits: $colour" >&2
        exit 2
      fi
      case "$mode" in
        dark|light) ;;
        *)
          echo "helium-caelestia-policy: mode must be dark or light: $mode" >&2
          exit 2
          ;;
      esac

      dir=/etc/chromium/policies/managed
      mkdir -p "$dir"
      tmp="$(mktemp "$dir/.caelestia.json.XXXXXX")"
      trap 'rm -f "$tmp"' EXIT
      printf '{"BrowserThemeColor":"#%s","BrowserColorScheme":"%s"}\n' "$colour" "$mode" > "$tmp"
      chmod 0644 "$tmp"
      mv -f "$tmp" "$dir/caelestia.json"
      trap - EXIT
    '';
  };
in
{
  environment.systemPackages = [ policyHelper ];

  # Narrow NOPASSWD rule: only this root helper, only the desktop user. The
  # helper validates both arguments before writing the policy file.
  security.sudo.extraRules = [
    {
      users = [ username ];
      commands = [
        {
          command = "/run/current-system/sw/bin/helium-caelestia-policy";
          options = [ "NOPASSWD" ];
        }
      ];
    }
  ];
}
