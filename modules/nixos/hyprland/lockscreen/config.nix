{ config, lib, pkgs, ... }:
let
  cfg = config.my.desktop.hyprland;
  lockCfg = cfg.lockscreen;

  lockPkg = if lockCfg.useHyprlock then pkgs.hyprlock else lockCfg.package;
in
{
  config = lib.mkIf (cfg.enable && lockCfg.enable) {
    assertions = [
      {
        assertion = !(lockCfg.wallpaper.enable && lockCfg.useHyprlock)
          || !lib.any (img: lib.hasSuffix ".mp4" "${img.path}") cfg.wallpapers.resolvedImages;
        message = "lockscreen.wallpaper.enable cannot show video span segments; use an image source (span.format = \"image\") or mpvpaper without the lock-screen wallpaper.";
      }
    ];

    # Keep the option honest: `useHyprlock`'s description promises it sets the
    # package to hyprlock, and both the SUPER+L bind (core/config.nix) and
    # hypridle's lock_cmd derive the binary from this option. Without this the
    # option stayed swaylock and those two kept launching swaylock.
    my.desktop.hyprland.lockscreen.package =
      lib.mkIf lockCfg.useHyprlock (lib.mkDefault pkgs.hyprlock);

    environment.systemPackages = [ lockPkg ];

    # A locker that dies without sending `unlock_and_destroy` (killed, crashed)
    # leaves Hyprland's session-lock state stuck: `ext_session_lock` stays
    # "locked" with no surface, so the desktop renders locked with no password
    # prompt and every later lock request is refused with "Cannot re-lock,
    # misc:allow_session_lock_restore is disabled" (2026-12-12, desktop: the
    # night-window `try-restart hypridle` SIGTERM'd the running hyprlock, which
    # sits in hypridle's cgroup, and the session was unusable until unlock was
    # restored). With restore enabled, a fresh locker takes over instead.
    my.desktop.hyprland.settings.misc.allow_session_lock_restore = lib.mkDefault true;

    # The swaylock/hyprlock config files are written by ./theme.nix (all colour
    # code lives there).

    programs.hyprlock = lib.mkIf lockCfg.useHyprlock {
      enable = true;
      package = pkgs.hyprlock;
    };
  };
}
