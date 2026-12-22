# Desktop notification when an OpenCode chat completes.
#
# The `notify-complete` plugin (plugins/notify-complete.ts) listens for
# OpenCode 2's `session.idle` event and calls `notify-send`; on Caelestia hosts
# the Caelestia notification daemon renders it with the custom `opencode` icon.
{ config, lib, pkgs, ... }:

let
  cfg = config.my.programs.opencode;
in
{
  options.my.programs.opencode.notifications = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Send a desktop notification when a primary OpenCode chat completes.
        The plugin ignores subagent sessions and uses <command>notify-send</command>
        (installed here via <package>libnotify</package>), which the Caelestia
        notification daemon displays with the <literal>opencode</literal> icon.
      '';
    };
  };

  config = lib.mkIf (cfg.enable && cfg.notifications.enable) {
    home.packages = [ pkgs.libnotify ];
  };
}
