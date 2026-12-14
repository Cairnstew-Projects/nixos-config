# modules/home/helium/options.nix
# User-level option surface for the Helium browser (Chromium, ungoogled-based).
#
# The package comes from the pinned `helium` flake input, not from this repo:
# that flake repackages imputnet's prebuilt .deb and its CI bumps version +
# source hash daily. Our pin is refreshed by `nix run .#update` and the weekly
# update-flake workflow (it is listed in primary-inputs), so no version or hash
# is ever maintained here.
#
# Policies, extensions and search/homepage defaults live in the NixOS module
# (modules/nixos/helium) — Helium only reads /etc/chromium/policies.
{ flake, lib, pkgs, config, ... }:
let
  inherit (lib) literalExpression mkEnableOption mkOption types;
  system = pkgs.stdenv.hostPlatform.system;
  cfg = config.my.programs.helium;

  # Shared with modules/nixos/helium so both bookmark channels take one shape.
  bookmarks = import ../../nixos/helium/bookmarks.nix { inherit lib; };
in
{
  options.my.programs.helium = {
    enable = mkOption {
      type = types.bool;
      default = false;
      description = "Install the Helium browser (Chromium-based, no Google services).";
    };

    package = mkOption {
      type = types.package;
      default = flake.inputs.helium.packages.${system}.helium;
      defaultText = literalExpression "flake.inputs.helium.packages.\${system}.helium";
      description = ''
        The Helium package to use. Defaults to the prebuilt binary from the
        pinned `helium` flake input. It must expose `override { flags = …; }`
        when `my.programs.helium.flags` is non-empty.
      '';
    };

    flags = mkOption {
      type = types.listOf types.str;
      default = [ ];
      example = literalExpression ''[ "--password-store=gnome-libsecret" ]'';
      description = ''
        Command-line flags baked into the browser wrapper (always applied).
        Prefer this over `~/.config/helium-flags.conf`, which is not managed by
        Nix.

        Useful values: `--password-store=gnome-libsecret` (encrypt cookies with
        the desktop keyring; needs `services.gnome.gnome-keyring`),
        `--enable-features=TouchpadOverscrollHistoryNavigation`.
      '';
    };

    runtimeFlags = mkOption {
      type = types.listOf types.str;
      readOnly = true;
      internal = true;
      description = ''
        The flags actually baked into the wrapper: {option}`flags` plus the
        Chrome DevTools Protocol port when
        {option}`remoteDebugging.enable` is set.
      '';
      default =
        cfg.flags
        ++ lib.optional cfg.remoteDebugging.enable
          "--remote-debugging-port=${toString cfg.remoteDebugging.port}";
    };

    remoteDebugging = {
      enable = mkEnableOption ''
        the Chrome DevTools Protocol port (browser automation, MCP servers,
        DevTools attach)
      '';

      port = mkOption {
        type = types.port;
        default = 9222;
        description = ''
          Port for `--remote-debugging-port`. The default is fixed so the
          browser is not flagged as automated: `--remote-debugging-port=0`
          makes Chromium set `navigator.webdriver = true`, which Cloudflare
          Turnstile detects and turns into a "Verify you are human" loop
          (observed on Helium 0.23.1.1 / Chromium 159). `0` still asks Chromium
          for an ephemeral port written to `<profileDir>/DevToolsActivePort`,
          which {option}`remoteDebugging.mcpPackage` reads, but it should be
          avoided for a profile used for normal browsing.
        '';
      };

      mcpPackage = mkOption {
        type = types.nullOr types.package;
        default = null;
        internal = true;
        description = ''
          Wrapper that resolves the CDP port (fixed or from
          `DevToolsActivePort`) and execs `chrome-devtools-mcp` with
          `--browserUrl`. Set by {file}`config.nix` when
          {option}`remoteDebugging.enable` is on; registered as an opencode MCP
          server by `modules/home/opencode`.
        '';
      };
    };

    defaultBrowser = mkOption {
      type = types.bool;
      default = false;
      description = ''
        Register Helium as the handler for `http(s)`/HTML. This takes priority
        over `my.system.userDefaults` (which derives the browser from
        `flake.config.defaults.browser`) via `mkForce`, so it is explicit opt-in.
      '';
    };

    profileDir = mkOption {
      type = types.str;
      default = "${config.xdg.configHome}/net.imput.helium";
      defaultText = literalExpression ''"''${config.xdg.configHome}/net.imput.helium"'';
      description = ''
        Helium's user-data directory — the `net.imput.helium` directory the app
        creates under `$XDG_CONFIG_HOME`. Only used by
        {option}`my.programs.helium.initialPrefs` and
        {option}`my.programs.helium.initialBookmarks`.
      '';
    };

    initialPrefs = mkOption {
      type = types.attrsOf types.anything;
      default = { };
      example = literalExpression ''
        {
          profile.name = "Sean Cairns"; # avatar-menu profile display name
          helium.browser = {
            layout = 1;                  # 0 classic / 1 compact / 2 vertical / 3 dynamic
            zen_mode = true;
            centered_location_bar = false;
            minimal_location_bar = true;
          };
          bookmark_bar.show_on_all_tabs = true;
        }
      '';
      description = ''
        Chromium profile preferences seeded into `Default/Preferences` — the
        only way to set Helium's own UI settings (`helium.browser.layout`,
        `zen_mode`, `centered_location_bar`, …) from Nix, because Helium reads
        neither user-level policy files nor `/etc/chromium/initial_preferences`.
        The same channel seeds `profile.name` (the avatar-menu display name).

        **Seeded once.** The file is written only when
        {file}`Default/Preferences` does not exist yet — a fresh user, or a
        wiped {option}`my.programs.helium.profileDir`. Chromium owns the file
        afterwards: editing this option later does not change a live profile,
        and the browser overwrites its in-memory values on exit. Set
        {option}`my.programs.helium.applyToExistingProfile` to re-assert these
        values on every activation instead.

        Keys are Chromium pref paths. Read the current values out of a live
        profile with
        `jq .helium.browser ~/.config/net.imput.helium/Default/Preferences`.
      '';
    };

    applyToExistingProfile = mkOption {
      type = types.bool;
      default = false;
      description = ''
        Treat the configured prefs as the authority for an **existing** profile:
        on every activation, merge `initialPrefs` plus the new-tab prefs into
        `Default/Preferences` (deep merge, config wins).

        * Keys the config does not own — window placement, content settings,
          onboarding state, download directories, … — are preserved.
        * Profile identity is applied to `Local State.profile.info_cache`, which
          is authoritative once a profile exists (`profile.name` /
          `profile.avatar_index` in Preferences are only the first-run defaults),
          so a rename or avatar change made in the browser is reverted too.
        * New-tab shortcuts are unioned by URL: the configured entries are
          enforced, and extra shortcuts you added in the browser survive. That
          keeps a shortcut whose URL the repo must not carry (a token-bearing
          link) usable.
        * The merge is skipped with a warning while Helium is running, because
          Chromium keeps the file in memory and overwrites it on exit. Close
          Helium and re-run the activation to apply.
        * `initialBookmarks` stays a fresh-profile seed: editable bookmarks are
          user data and are never replaced.

        Off by default, so enabling `my.programs.helium` never rewrites an
        existing browser profile unless the host asks for it.
      '';
    };

    initialBookmarks = mkOption {
      type = bookmarks.type;
      default = [ ];
      example = literalExpression ''
        [
          { name = "NixOS"; url = "https://nixos.org/"; }
          {
            name = "Docs";
            children = [
              { name = "Nixpkgs"; url = "https://github.com/NixOS/nixpkgs"; }
            ];
          }
        ]
      '';
      description = ''
        Bookmarks seeded into the **bookmarks bar** of a fresh profile by
        writing `Default/Bookmarks` once. They are ordinary editable bookmarks
        — unlike {option}`my.programs.helium.bookmarks`, which is the
        system-wide read-only managed folder and works on existing profiles.

        **Seeded once**, like {option}`my.programs.helium.initialPrefs`: the
        file is only written when `Default/Bookmarks` does not exist, so this
        never clobbers bookmarks the user added in the browser.
      '';
    };

    newTabShortcuts = mkOption {
      type = types.listOf (
        types.submodule {
          options = {
            title = mkOption {
              type = types.str;
              description = "Shortcut title.";
            };
            url = mkOption {
              type = types.str;
              description = "Shortcut URL.";
            };
          };
        }
      );
      default = [ ];
      example = literalExpression ''
        [
          { title = "NixOS"; url = "https://nixos.org/"; }
        ]
      '';
      description = ''
        Shortcuts seeded into the new-tab page (`custom_links.list`) of a fresh
        profile, together with `ntp.custom_links_visible` and
        `ntp.shortcuts_auto_removal_disabled`. An existing profile keeps
        whatever the user has edited.

        This is personal data: never put a token-bearing URL (e.g. an
        `opencode.ai/console/wrk_…` link) here.
      '';
    };

    widevine = {
      enable = mkEnableOption "the Widevine CDM for DRM playback (Spotify Web, Netflix, Prime Video)";

      package = mkOption {
        type = types.package;
        default = pkgs.widevine-cdm;
        defaultText = literalExpression "pkgs.widevine-cdm";
        description = ''
          Package providing the Widevine CDM. It must contain
          `share/google/chrome/WidevineCdm/manifest.json` and the matching
          `_platform_specific/linux_x64/libwidevinecdm.so`; nixpkgs'
          `widevine-cdm` does. The package is unfree (the repo sets
          `nixpkgs.config.allowUnfree = true`).

          Helium does not ship the CDM, and a fresh profile's `WidevineCdm`
          directory is empty. This option symlinks the package into that
          directory and writes Chromium's `latest-component-updated-widevine-cdm`
          hint file, so the CDM is registered on the next browser start.
        '';
      };
    };
  };
}
