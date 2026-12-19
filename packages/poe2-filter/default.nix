# =============================================================================
# poe2-filter/default.nix — PoE2 Filters desktop app (poe2filters.com)
# =============================================================================
# Purpose: Wraps the upstream Tauri AppImage that installs Path of Exile 2
#          loot filters and runs Adaptive Filtering (reads the game's
#          Client.txt, follows level/area/class, writes one adapted filter
#          into the game's filter folder).
#
# Not in nixpkgs: proprietary Adaptive engine, beta, released only as
# AppImage/.deb/Windows/macOS artifacts on GitHub.
# Upstream: https://github.com/mohamedmoheyeldin/poe2filters.com
#
# Bump: change `version` + `hash` together.
#   nix-prefetch-url https://github.com/mohamedmoheyeldin/poe2filters.com/releases/download/v<ver>/PoE2-Filter_<ver>_amd64.AppImage
#   (or take the hash from the `nix build` error message)
#
# Note: the app's self-updater is a no-op in a Nix store (it only replaces
# AppImages when APPIMAGE is set); it falls back to an "update available"
# desktop notification. Bump the pin above to update.
# =============================================================================

{ lib
, appimageTools
, fetchurl
}:

let
  pname = "poe2-filter";
  version = "0.16.0";

  src = fetchurl {
    url = "https://github.com/mohamedmoheyeldin/poe2filters.com/releases/download/v${version}/PoE2-Filter_${version}_amd64.AppImage";
    hash = "sha256-Yj3+qVn7hFUIbqPDIDSWWeijpPe6+AouvhR93z9XdTw=";
  };
in
appimageTools.wrapType2 {
  inherit pname version src;

  meta = {
    description = "PoE2 Filters desktop app: installs and adapts Path of Exile 2 loot filters from poe2filters.com";
    longDescription = ''
      Free Path of Exile 2 loot filter manager. The tray app installs
      poe2filters.com filters into the game folder, keeps them updated, and
      provides Adaptive Filtering: it follows the character's level, area and
      class from the game's local Client.txt log and writes a single adapted
      .filter file. Reload the filter in Options > Game > Item Filter.

      The AppImage bundles its own webkitgtk-4.1 / libsoup-3.0 /
      libappindicator stack; only the base X/GTK libraries come from the FHS
      environment provided by appimageTools.
    '';
    homepage = "https://poe2filters.com/adaptive";
    # App glue is Apache-2.0; the Adaptive Filtering engine (src-tauri/adaptive)
    # is proprietary (see upstream src-tauri/adaptive/LICENSE).
    license = lib.licenses.asl20;
    platforms = [ "x86_64-linux" ];
    sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
    mainProgram = "poe2-filter";
  };
}
