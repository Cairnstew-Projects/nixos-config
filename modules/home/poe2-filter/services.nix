{ config, lib, ... }:

let
  cfg = config.my.programs.poe2Filter;
in
{
  config = lib.mkIf (cfg.enable && cfg.startWithHyprland) {
    # Tray/background checker bound to the Hyprland session rather than XDG
    # autostart: greetd launches Hyprland directly and only hyprland-session.target
    # is started (core/config.nix imports WAYLAND_DISPLAY then starts it), so
    # ~/.config/autostart entries are never processed on this desktop.
    # Same lifecycle as hypridle/waybar/pyprland: starts with the session, stops
    # with it (PartOf), restarts on failure.
    systemd.user.services.poe2-filter = {
      Unit = {
        Description = "PoE2 Filter background checker (poe2filters.com adaptive loot filters)";
        Documentation = [ "https://poe2filters.com/adaptive" ];
        After = [ "hyprland-session.target" ];
        PartOf = [ "hyprland-session.target" ];
        # A rebuilt package changes the store path; restart the checker onto it.
        X-Restart-Triggers = [ cfg.package ];
      };
      Service = {
        Type = "simple";
        ExecStart = "${cfg.package}/bin/poe2-filter --background";
        Restart = "on-failure";
        RestartSec = 2;
      };
      Install.WantedBy = [ "hyprland-session.target" ];
    };
  };
}
