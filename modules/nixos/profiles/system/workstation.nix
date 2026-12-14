# modules/nixos/profiles/system/workstation.nix
# Workstation profile for desktop/laptop systems
{ config, lib, pkgs, flake, ... }:
let
  cfg = config.my.profiles.workstation;
  # Get preferences from flake config for defaults
  prefs = flake.config.preferences or { };
  inherit (flake.config.me) username;

  # Repo packages (`packages/`) are perSystem outputs, not nixpkgs attributes.
  selfPkgs = flake.inputs.self.packages.${pkgs.stdenv.hostPlatform.system};

  # This host's tailnet record, when it is registered in flake.config.tailnet.
  selfTailnet =
    lib.findFirst (host: host.hostname == config.networking.hostName) null
      (lib.attrValues (flake.config.tailnet or { }));

  # The service dashboard URL for the Helium Home button: only when this host
  # actually serves the dashboard over `tailscale serve` and its MagicDNS name
  # is known. Otherwise the homepage stays unset (Helium's new-tab page).
  dashboardUrl =
    if
      config.my.services.proxy.enable
      && config.my.services.proxy.dashboard.enable
      && config.my.services.proxy.tailscaleServe.enable
      && selfTailnet != null
      && selfTailnet.magicDnsName != null
    then
      "https://${selfTailnet.magicDnsName}/"
    else
      null;
in
{
  config = lib.mkIf cfg.enable {
    # ── Audio & Media ─────────────────────────────────────────────────────
    # mkDefault true: Workstations typically need audio/bluetooth
    # Override when: Headless workstation or audio handled differently
    my.system.audio.enable = lib.mkDefault true;
    my.system.bluetooth.enable = lib.mkDefault true;

    # ── Input/Output ───────────────────────────────────────────────────────
    # mkDefault for printing: Most workstations need printer support
    # Override when: No printers used or CUPS not desired
    services.printing.enable = lib.mkDefault true;

    # Keyboard layout from preferences (defaults to GB)
    # Override when: Different regional layout needed
    services.xserver.xkb.layout = lib.mkDefault (prefs.keyboardLayout or "us");

    # ── Common workstation programs ────────────────────────────────────────
    # mkAfter for packages: Core GUI apps for daily use. mkDefault was dropped
    # silently by common.nix's plain environment.systemPackages list (priority
    # 1000 beats priority 100); mkAfter merges this list instead of losing it.
    # Override when: Different browser/office suite preferred, or minimal setup
    environment.systemPackages = lib.mkAfter (with pkgs; [
      thunderbird
      libreoffice
    ]);

    # ── Defaults ───────────────────────────────────────────────────────────
    # mkDefault true: Common workstation apps/services
    # Override when: Not using Docker or Tailscale
    # Renamed from my.programs.spotify (firewall shim) — now my.services.spotify
    my.services.spotify.enable = lib.mkDefault true;
    my.programs.tor-browser.enable = lib.mkDefault true;
    my.virtualisation.docker.enable = lib.mkDefault true;
    # Duplicate of common.nix my.services.tailscale.enable (same mkDefault) — removed (G12)

    # ── Browsers ───────────────────────────────────────────────────────────
    # Helium (Chromium/ungoogled-based) is configured once for every
    # workstation: system policies on this side because Helium only reads
    # /etc/chromium/policies/… (modules/nixos/helium/README.md), the browser
    # itself installed per-user by the home module (below).
    my.programs.helium = {
      # The live profile shows the bar. BookmarkBarEnabled maps to
      # `bookmark_bar.show_on_all_tabs`, and the module writes it as a
      # *recommended* policy, so a browser-side override still wins.
      bookmarksBar = lib.mkDefault true;
      # Helium's compiled default is DuckDuckGo; pin it so a re-onboard or an
      # upstream default change cannot move it.
      defaultSearch = lib.mkDefault "duckduckgo";
      # Home button → this host's service dashboard when it is exposed over
      # `tailscale serve` (derived in the let block above).
      homepage = lib.mkDefault dashboardUrl;
      # Helium has no password manager and no sync, so 1Password is
      # force-installed by policy instead. It must be a pinned CRX, not a Web
      # Store ID: Helium's extension updater omits `prodversion`, the store
      # answers `status="noupdate"`, so a Web Store force-install installs
      # nothing (GOTCHAS.md). The pinned CRX keeps the store extension ID, so
      # 1Password's native messaging host still matches.
      pinnedExtensions = lib.mkDefault [ selfPkgs.onepassword-extension ];
    };

    # ── Home Manager program defaults ─────────────────────────────────────
    home-manager.users.${username}.my.programs = {
      spotify.enable = lib.mkDefault true;
      helium = {
        enable = lib.mkDefault true;
        # Chromium's cookie crypto backend. Needs a libsecret provider
        # (`services.gnome.gnome-keyring`, only enabled by the GNOME desktop
        # profile); without one Helium falls back to its built-in basic store,
        # so the flag is inert but harmless on the Hyprland hosts.
        flags = lib.mkDefault [
          "--password-store=gnome-libsecret"
          # Cloudflare's interactive challenge loads an IPv6-only helper at
          # `brunhild.challenges.cloudflare.com`. Plusnet is still IPv4-only
          # here, so the AAAA lookup ends in ERR_ADDRESS_UNREACHABLE and
          # Turnstile loops "Verify you are human" forever (claude.ai, …).
          # Resolving it to NXDOMAIN instead is the path Cloudflare documents
          # as expected for IPv4-only clients. Chromium's rule syntax needs
          # spaces, but Helium's wrapper pastes `flags` into its exec line
          # unquoted — keep the backslash escapes.
          "--host-resolver-rules=MAP\\ brunhild.challenges.cloudflare.com\\ ~NOTFOUND"
        ];
        # Expose the Chrome DevTools Protocol port so the opencode `helium` MCP
        # can enumerate and drive every live window. Port 0 = ephemeral; the
        # MCP wrapper reads it from <profileDir>/DevToolsActivePort. Any local
        # process can control the browser while this is on, and the flag only
        # takes effect on the next Helium start.
        remoteDebugging.enable = lib.mkDefault true;
        # Manual UI choices from the live desktop profile. The profile seed
        # writes them on a fresh profile; `applyToExistingProfile` re-asserts
        # them (config wins) on every activation while Helium is closed, so a
        # live tweak is temporary until it is declared here.
        applyToExistingProfile = lib.mkDefault true;
        initialPrefs = lib.mkDefault {
          # Avatar-menu identity as set in the live profile (a profile that
          # already exists keeps its own name/avatar — Chromium owns them).
          profile = {
            name = "Seanc - Main";
            avatar_index = 34;
          };
          helium.browser = {
            layout = 3; # 0 classic / 1 compact / 2 vertical / 3 dynamic
            centered_location_bar = true;
            minimal_location_bar = true;
            zen_mode = false;
            zen_mode_top_chrome_pinned = false;
          };
          # Gmail as the mailto handler, captured from the live profile.
          custom_handlers = {
            enabled = true;
            ignored_protocol_handlers = [ ];
            registered_protocol_handlers = [
              {
                default = true;
                is_allowed_in_incognito = false;
                is_confirmed = true;
                last_modified = "13441418343769162";
                protocol = "mailto";
                security_level = 0;
                url = "https://mail.google.com/mail/?extsrc=mailto&url=%s";
              }
            ];
          };
          # Custom light colour theme (`user_color_theme_id`) from the live
          # profile; the Stylix BrowserThemeColor policy may take precedence.
          browser.theme = {
            color_scheme2 = 0;
            color_variant2 = 1;
            user_color2 = -3355444;
          };
          extensions.theme.id = "user_color_theme_id";
        };
        # The new-tab wallpaper needs no setting here: theme.nix generates it
        # from the resolved palette, so it follows my.theming.scheme.
        #
        # Personal shortcuts as they stand in the live profile (2026-12-13),
        # minus the opencode console entry (its URL carries a wrk_ token that
        # must not be committed; it survives as a browser-side extra because
        # the merge unions by URL).
        newTabShortcuts = lib.mkDefault [
          { title = "YouTube"; url = "https://www.youtube.com/"; }
          { title = "Nixos-config"; url = "https://github.com/Cairnstew/nixos-config"; }
          { title = "Wattpad"; url = "https://www.wattpad.com/home"; }
          { title = "Spotify"; url = "https://open.spotify.com/"; }
          { title = "Kick - XQC"; url = "https://kick.com/xqc"; }
          { title = "ChatGPT"; url = "https://chatgpt.com/"; }
          { title = "Claude"; url = "https://claude.ai/new?redirect=claude.com&via=cookie"; }
          { title = "GCP Cloud"; url = "https://console.cloud.google.com/"; }
        ];
        # Spotify Web / Netflix need the Widevine CDM, which Helium does not
        # ship. The module links the unfree package into the profile and writes
        # Chromium's component hint; restart Helium after the first activation.
        widevine.enable = lib.mkDefault true;
      };
      discord.tui = {
        enable = lib.mkDefault false;
      };
    };
  };
}
