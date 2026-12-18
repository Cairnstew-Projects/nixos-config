{
  name = "spotify";
  description = "Spotify desktop client, spotatui TUI client, or Waybar now-playing widget with optional configuration";
  category = "music";
  tags = [ "spotify" "spotatui" "music" "tui" "gui" "audio" "waybar" "now-playing" ];
  provides = [
    "my.programs.spotify"
    "my.programs.spotify.theme"
    "my.programs.spotify.tui"
    "my.programs.spotify.wayland"
    "my.programs.spotify.passwordStore"
    "my.programs.spotify.player"
    "my.programs.spotify.player.upvote"
  ];
  expects = [ "my.theming.colors" ];
  complexity = "simple";
  theme = {
    kind = "tui";
    mechanism = "native";
    file = "theme.nix";
  };
  tested = false;
  homepage = "https://open.spotify.com";
  maintainer = "seanc";

  # External upstream this module wraps — see modules/AGENT.md §4 (upstream schema).
  # The upvote waybar widget delegates to the spotify-playlist-manager package
  # (consumed via the `spotify-playlist-manager` flake input); upstream changes
  # go in that repo's own checkout. Run `nix flake lock --update-input
  # spotify-playlist-manager` after an upstream push.
  upstream = {
    repo = "spotify-playlist-manager";
    mode = "wrapped";
    flakeInput = "spotify-playlist-manager";
  };
}
