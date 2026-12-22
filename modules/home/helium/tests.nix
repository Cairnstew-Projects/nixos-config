# modules/home/helium/tests.nix
# L0 assertions. Helium is a user-scoped browser (no systemd unit, no port), so
# L1/L2 do not apply.
{ config, lib, ... }:
let
  cfg = config.my.programs.helium;

  bookmarksLib = import ../../nixos/helium/bookmarks.nix { inherit lib; };
  seedsProfile =
    cfg.initialPrefs != { }
    || cfg.initialBookmarks != [ ]
    || cfg.newTabShortcuts != [ ]
    || cfg.theme.enable;
  widevineManifest = "${cfg.widevine.package}/share/google/chrome/WidevineCdm/manifest.json";
in
{
  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = cfg.flags == [ ] || cfg.package ? override;
        message = "my.programs.helium.flags requires a package exposing `.override { flags = …; }` (the default Helium derivation does).";
      }
      {
        assertion =
          !cfg.remoteDebugging.enable
          || lib.any (f: lib.hasPrefix "--remote-debugging-port=" f) cfg.runtimeFlags;
        message = "my.programs.helium.remoteDebugging.enable: the CDP port flag was not added to runtimeFlags.";
      }
      {
        assertion = !cfg.remoteDebugging.enable || cfg.remoteDebugging.mcpPackage != null;
        message = "my.programs.helium.remoteDebugging.enable: the MCP wrapper package was not built.";
      }
      {
        assertion =
          cfg.remoteDebugging.mcpPackage == null
          || lib.isDerivation cfg.remoteDebugging.mcpPackage;
        message = "my.programs.helium.remoteDebugging.mcpPackage must be a derivation when set.";
      }
      {
        assertion = lib.getName cfg.package == "helium";
        message = "my.programs.helium.package must be a Helium derivation (pname 'helium').";
      }
      {
        assertion = bookmarksLib.isWellFormed cfg.initialBookmarks;
        message = "my.programs.helium.initialBookmarks: every entry needs exactly one of `url` (a bookmark) or `children` (a folder).";
      }
      {
        assertion = seedsProfile == (config.home.activation ? seedHeliumProfile);
        message = "my.programs.helium: the profile seed runs only when `initialPrefs`, `initialBookmarks`, `newTabShortcuts` or a themed new-tab wallpaper is set (an empty activation script would be dead weight).";
      }
      {
        assertion =
          builtins.match "#[0-9a-fA-F]{6}" cfg.theme.palette.background != null;
        message = "my.programs.helium.theme.palette.background must be a 6-digit hex colour; the new-tab wallpaper generator expects one.";
      }
      {
        assertion = !cfg.theme.enable || lib.isDerivation cfg.theme.syncPackage;
        message = "my.programs.helium.theme.enable: the theme sync script derivation was not generated.";
      }
      {
        assertion = !cfg.theme.enable || (config.home.activation ? seedHeliumBackground);
        message = "my.programs.helium.theme.enable: the new-tab wallpaper activation script was not registered.";
      }
      {
        assertion =
          !cfg.theme.enable
          || !(config.my.programs.caelestia.enable && config.my.programs.caelestia.theme.enable)
          || lib.any
            (hook: lib.hasInfix "helium-theme-sync" hook)
            config.my.programs.caelestia.theme.postHooks;
        message = "my.programs.helium.theme.enable + Caelestia: the helium-theme-sync post-hook was not registered, so wallpaper/scheme changes would not refresh Helium.";
      }
      {
        assertion = lib.all (s: s.title != "" && s.url != "") cfg.newTabShortcuts;
        message = "my.programs.helium.newTabShortcuts: every entry needs a non-empty `title` and `url`.";
      }
      {
        assertion =
          !cfg.widevine.enable
          || (
            builtins.pathExists widevineManifest
            && (builtins.fromJSON (builtins.readFile widevineManifest) ? version)
          );
        message = "my.programs.helium.widevine.package: expected share/google/chrome/WidevineCdm/manifest.json with a `version` (nixpkgs' widevine-cdm does).";
      }
      {
        assertion = !cfg.widevine.enable || (config.home.activation ? seedHeliumWidevine);
        message = "my.programs.helium.widevine.enable: the CDM activation script was not registered.";
      }
    ];
  };
}
