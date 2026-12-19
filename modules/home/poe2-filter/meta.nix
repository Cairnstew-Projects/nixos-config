{
  name = "poe2-filter";
  description = "PoE2 Filter desktop app (poe2filters.com) for Path of Exile 2 loot filters with Adaptive Filtering";
  category = "gaming";
  tags = [ "gaming" "path-of-exile-2" "poe2" "loot-filter" "tauri" "appimage" "tray" ];
  provides = [ "my.programs.poe2Filter" ];
  complexity = "simple";
  tested = true;
  homepage = "https://poe2filters.com/adaptive";
  maintainer = "seanc";
  theme = {
    kind = "gui";
    mechanism = "none";
    reason = "Tauri tray app renders its own fixed webview UI and exposes no config file or CSS hook for theming.";
  };
  upstream = {
    repo = "github:mohamedmoheyeldin/poe2filters.com";
    mode = "wrapped";
  };
}
