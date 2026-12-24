{
  name = "caelestia";
  description = "Caelestia Quickshell desktop shell (bar, launcher, dashboard, notifications, OSD, lock screen) with dynamic wallpaper-derived Material You colours";
  category = "desktop";
  tags = [ "desktop" "shell" "quickshell" "caelestia" "hyprland" "wayland" "bar" "launcher" "notifications" "lockscreen" ];
  provides = [
    "my.programs.caelestia"
    "my.programs.caelestia.cli"
    "my.programs.caelestia.settings"
    "my.programs.caelestia.libSettings"
    "my.programs.caelestia.wallpapersDir"
    "my.programs.caelestia.apps"
    "my.programs.caelestia.theme"
    "my.programs.caelestia.notifications"
    "my.programs.caelestia.icons"
    "my.programs.caelestia.ui"
    "my.programs.caelestia.spotify"
    "my.programs.caelestia.mcp"
  ];
  expects = [ "flake.config.preferences" ];
  complexity = "medium";
  tested = true;
  theme = {
    kind = "gui";
    mechanism = "generated";
    file = "theme.nix";
  };
  homepage = "https://github.com/caelestia-dots/shell";
  maintainer = "seanc";
}
