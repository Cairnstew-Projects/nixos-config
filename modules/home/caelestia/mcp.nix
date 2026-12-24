{ config, lib, pkgs, ... }:

let
  cfg = config.my.programs.caelestia;
  mcp = cfg.mcp;

  shellPackage = import ./shell-patches.nix { inherit config lib pkgs; };
  python = pkgs.python3;

  mkBool = default: description: lib.mkOption {
    type = lib.types.bool;
    inherit default description;
  };

  gateFlags = lib.concatLists (
    lib.mapAttrsToList
      (name: enabled: if enabled then [ "--gate" name ] else [ ])
      {
        inherit (mcp)
          allowInput
          allowServiceRestart
          allowUnlock
          allowPower
          allowLauncherExec
          allowHyprDispatch
          allowNetworkConnect
          allowDevShell
          allowBackendActions;
      }
  );
in
{
  options.my.programs.caelestia.mcp = {
    enable = mkBool true ''
      Register the Caelestia MCP server with opencode (`my.programs.opencode.mcp.caelestia`):
      shell control over IPC/CLI/config/state, live UI observation helpers
      (grim screenshots, wlrctl input, journal QML-error scanning), the
      spotify-playlist-manager JSON surface, and the dev-shell overlay.
    '';

    automation.enable = mkBool false ''
      Patch the Caelestia shell package with `Automation.qml` (an
      `automation` IPC target exposing per-screen UI state, dashboard tab
      selection, service snapshots, and a plugin/control registry for custom
      UI). Requires a rebuild; default off until verified live.
    '';

    allowInput = mkBool true "Expose ui_click/ui_type (wlrctl/wtype real pointer + keyboard input).";
    allowServiceRestart = mkBool false "Expose shell_restart (systemctl --user restart caelestia.service).";
    allowUnlock = mkBool false "Allow the lock tool's unlock action (security boundary).";
    allowPower = mkBool false "Reserved for session/power actions (logout/reboot/shutdown).";
    allowLauncherExec = mkBool false "Reserved for executing configured launcher actions.";
    allowHyprDispatch = mkBool false "Expose hypr_dispatch (hyprctl dispatch window/workspace actions).";
    allowNetworkConnect = mkBool false "Reserved for Wi-Fi/VPN connect actions (credentials).";
    allowDevShell = mkBool false "Expose dev_overlay_sync/dev_start/dev_stop/dev_reload and qml_probe (dev_start stops caelestia.service while the dev shell runs).";
    allowBackendActions = mkBool false "Allow mutating spotify ui subcommands (play/rate/volume/shuffle/sync).";

    cacheDir = lib.mkOption {
      type = lib.types.str;
      default = "${config.xdg.cacheHome}/caelestia-mcp";
      defaultText = lib.literalExpression ''"''${config.xdg.cacheHome}/caelestia-mcp"'';
      description = "Cache directory for screenshots, dev overlay and QML probes.";
    };

    spotifyRepo = lib.mkOption {
      type = lib.types.str;
      default = "${config.home.homeDirectory}/Projects/spotify-playlist-manager";
      defaultText = lib.literalExpression ''"''${config.home.homeDirectory}/Projects/spotify-playlist-manager"'';
      description = "Checkout used by dev_overlay_sync/dev_diff_installed for live QML work.";
    };
  };

  config = lib.mkIf (cfg.enable && mcp.enable) {
    my.programs.opencode.mcp.caelestia = {
      enabled = true;
      type = "local";
      command = [
        "${python}/bin/python3"
        "${./mcp}/server.py"
        "--shell"
        "${shellPackage}/bin/caelestia-shell"
        "--cli"
        "${cfg.cli.package}/bin/caelestia"
        "--hyprctl"
        "${pkgs.hyprland}/bin/hyprctl"
        "--grim"
        "${pkgs.grim}/bin/grim"
        "--wlrctl"
        "${pkgs.wlrctl}/bin/wlrctl"
        "--wtype"
        "${pkgs.wtype}/bin/wtype"
        "--quickshell"
        "${pkgs.quickshell}/bin/quickshell"
        "--systemctl"
        "${pkgs.systemd}/bin/systemctl"
        "--journalctl"
        "${pkgs.systemd}/bin/journalctl"
        "--python"
        "${python}/bin/python3"
        "--spotify-ui"
        (
          if cfg.spotify.enable then
            cfg.spotify.command
          else
            "${pkgs.coreutils}/bin/false"
        )
        "--spotify-repo"
        mcp.spotifyRepo
        "--config-dir"
        "${config.xdg.configHome}/caelestia"
        "--state-dir"
        "${config.xdg.stateHome}/caelestia"
        "--cache-dir"
        mcp.cacheDir
      ]
      ++ gateFlags;
      timeout = 120000;
    };
  };
}
