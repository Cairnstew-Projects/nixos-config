# OpenCode desktop app entry + icon.
#
# Caelestia's launcher handles `terminal = true` entries by prepending its
# configured terminal (general.apps.terminal), so the entry launches OpenCode
# in ghostty. The SVG icon is installed into the hicolor theme so the launcher,
# window rules and notification daemon can resolve `opencode`.
{ config, lib, ... }:

let
  cfg = config.my.programs.opencode;
in
{
  config = lib.mkIf cfg.enable {
    xdg.dataFile."icons/hicolor/scalable/apps/opencode.svg".source = ./opencode.svg;

    xdg.desktopEntries.opencode = {
      name = "OpenCode";
      genericName = "AI Coding Agent";
      comment = "AI coding agent for the terminal";
      exec = "opencode";
      icon = "opencode";
      terminal = true;
      categories = [ "Development" "Utility" ];
      settings.Keywords = "opencode;ai;coding;agent;terminal;";
    };
  };
}
