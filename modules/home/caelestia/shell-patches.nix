{ config, lib, pkgs }:

let
  cfg = config.my.programs.caelestia;

  spotifyEnabled = cfg.spotify.enable;
  automationEnabled = cfg.mcp.enable && cfg.mcp.automation.enable;

  # Caelestia's dashboard tab list and config schema are fixed at build time
  # in the shell package, so patches edit the installed shell tree:
  #   - spotify: install Spotify.qml + spotify/ helpers and insert the tab
  #     after Media in Content.qml (backend command = `spotify` wrapper);
  #   - automation: install Automation.qml (IpcHandler target "automation") and
  #     hook tab registration in shell.qml + dashboard/Tabs.qml.
  basePatches = ''
    install -d $out/share/caelestia-shell/modules/dashboard/spotify
    install -m 0644 ${cfg.spotify.assets}/Spotify.qml $out/share/caelestia-shell/modules/dashboard/Spotify.qml
    install -m 0644 ${cfg.spotify.assets}/spotify/*.qml $out/share/caelestia-shell/modules/dashboard/spotify/
    python3 ${cfg.spotify.assets}/patch_shell.py \
      $out/share/caelestia-shell/modules/dashboard \
      ${lib.escapeShellArg cfg.spotify.command}
  '';

  automationPatch = ''
    python3 ${./assets/automation}/patch_shell.py $out/share/caelestia-shell
  '';
in
if !spotifyEnabled && !automationEnabled then
  cfg.package
else
  cfg.package.overrideAttrs
    (old: {
      nativeBuildInputs = (old.nativeBuildInputs or [ ]) ++ [ pkgs.python3 ];

      postInstall = (old.postInstall or "")
        + lib.optionalString spotifyEnabled basePatches
        + lib.optionalString automationEnabled automationPatch;
    })
