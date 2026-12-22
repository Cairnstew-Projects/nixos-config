{
  name = "helium";
  description = "System-level Helium defaults: Chrome Enterprise policies (managed + recommended), force-installed extensions, search and homepage.";
  category = "programs";
  tags = [ "browser" "helium" "chromium" "policies" "extensions" ];
  provides = [ "my.programs.helium" ];
  expects = [ "my.programs.helium (home module installs the browser)" ];
  complexity = "simple";
  tested = true;
  maintainer = "seanc";

  # System side installs the narrow root helper that writes Helium's
  # Chromium managed-policy file (BrowserThemeColor/BrowserColorScheme).
  theme = {
    kind = "gui";
    mechanism = "native";
    file = "theme.nix";
  };
}
