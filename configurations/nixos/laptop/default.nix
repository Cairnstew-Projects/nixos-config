# Laptop Configuration
# See: ../../AGENT.md for configuration conventions
{ flake, config, lib, pkgs, ... }:
{
  imports = [
    # Import hardware config FIRST to set hostPlatform
    ./hardware-configuration.nix
    flake.inputs.self.nixosModules.common
    flake.inputs.self.nixosModules.eduroam
  ];

  # ── Bootloader (was in configuration.nix, now inlined) ─────────────────
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;
  boot.kernelParams = [ "acpi_backlight=native" ];

  # ── System State ─────────────────────────────────────────────────────────
  system.stateVersion = "24.05";

  # ── System Identity ──────────────────────────────────────────────────────
  networking.hostName = "laptop";
  nixos-unified.sshTarget = "seanc@laptop";

  # ── System Profiles ──────────────────────────────────────────────────────
  my.profiles = {
    # Role
    workstation.enable = true;
    # development.enable removed (H12): common.nix:277 sets
    # my.profiles.development.enable = lib.mkDefault true for every host.

    # Desktop — Hyprland
    desktop.choice = "hyprland";

    # Hardware
    gpu.mesa.enable = true;
    location.enable = true;
    # Battery-aware power management (auto-cpufreq, thermald, logind lid
    # handling). Replaces power.laptop, which is GNOME-only and asserts
    # desktop.gnome.enable. For Hyprland, idle/lock/suspend is handled by
    # hypridle (my.desktop.hyprland.idle).
    battery.enable = true;

    # Theming
    theming.stylix.enable = true;
  };

  # ── Monitor layout ───────────────────────────────────────────────────────
  # eDP-1: 2256×1504 @ 60Hz, 280×190 mm (~205 DPI) — the 13" panel.
  # Declared explicitly so the scale stays 1 (2256×1504 logical) instead of
  # falling through to the no-monitors fallback, which emits `scale = "auto"`
  # — Hyprland rounds this 205-DPI panel up to scale 2 (1128×752 logical),
  # which is what doubled the UI at the 0.57 Lua migration (commit 97c6f589).
  # Only `desktop` previously set my.monitors. This also feeds
  # wallpapers.span and workspace pinning.
  my.monitors = [
    {
      name = "eDP-1";
      width = 2256;
      height = 1504;
      refreshRate = 60;
      scale = 1;
      x = 0;
      y = 0;
      primary = true;
      workspace = "1";
    }
  ];

  # ── Login screen: SDDM (matches the desktop) ─────────────────────────────
  # The default greeter is greetd + tuigreet, a text TUI on the TTY — visually
  # nothing like the hyprlock idle screen. SDDM gives the boot/login screen the
  # same palette-themed graphical look as the desktop's, and the background
  # reuses the span wallpaper crop that hyprlock also draws.
  my.desktop.hyprland.displayManager = {
    greeter = "sddm";
    sddm.background = lib.mkIf
      (config.my.desktop.hyprland.wallpapers.resolvedImages != [ ])
      (builtins.head config.my.desktop.hyprland.wallpapers.resolvedImages).path;
  };

  # ── Hyprland idle: screen off at 15 min, then suspend ────────────────────
  # dpmsTimeout (900s) comes from the desktop.hyprland profile; auto-suspend is
  # opt-in per host because the profile mkDefaults suspendTimeout to 0 (the
  # desktop pins 0 to stay reachable over SSH/Tailscale).
  my.desktop.hyprland.idle.suspendTimeout = 900;

  # ── Wallpaper ────────────────────────────────────────────────────────────
  # Single 3:2 panel, so `span` is only a build-time cover-crop: the 1915×821
  # source is scaled to fill 2256×1504 and centre-cropped into one PNG for
  # eDP-1 (no `segments` needed — they derive from my.monitors above). Using
  # span rather than `wallpapers.images` also fills the hyprlock background,
  # which otherwise falls back to the flat palette colour.
  my.desktop.hyprland.wallpapers.span = {
    enable = true;
    fit = "cover";
    # Checked in under wallpapers.wallpaperDir (originally
    # https://i.redd.it/m9r2tbm6cc6i1.png).
    source = config.my.desktop.hyprland.wallpapers.wallpaperDir + "/reddit-m9r2tbm6cc6i1.png";
  };

  # ── Home Profiles ──────────────────────────────────────────────────────
  my.homeProfiles = {
    common.enable = true;
    desktop.enable = true;
    development.enable = true;
  };

  # ── SSH Access
  # F12: authorizedKeys inherited from common.nix mkDefault (single source of truth)

  # ── nix-ld (run unpatched ELF binaries) ──────────────────────────────────
  # Same reason as desktop: Zed downloads its own Node/ruff language servers
  # (nothing puts a system node on PATH), and NixOS' stub-ld loader cannot exec
  # them. See modules/nixos/nix-ld/README.md.
  my.system.nix-ld.enable = true;

  # ── Eduroam (GCU WiFi) ─────────────────────────────────────────────────────
  # Declarative WPA2-Enterprise profile. Password stored in agenix secret.
  # On campus: eduroam auto-connects. Off campus: profile is inert.
  # To set the secret:  echo -n 'yourpassword' > /tmp/eduroam-pw
  #                     agenix-manager new eduroam-password --file /tmp/eduroam-pw
  my.networking.eduroam = {
    enable = true;
    identity = "SCAIRN303@gcu.ac.uk"; # ← replace with your GCU student/staff email
    interface = "wlp170s0";
    domain = "gcu.ac.uk";
  };

  # ── Laptop-specific services ─────────────────────────────────────────────
  services.fwupd.enable = true;

  # ── Reverse Proxy ────────────────────────────────────────────────────────
  # Unified proxy module: services auto-register with my.services.proxy.upstreams.
  # Caddy serves the service dashboard at / and proxies subpaths to each backend.
  # tailscale serve forwards :443 → Caddy:8081 so each service is at
  # https://laptop.tail685690.ts.net/<service>/.
  my.services.proxy = {
    listenAddresses = [ "100.108.181.64" "127.0.0.1" ];
    tailscaleServe.enable = true;
    dashboard.title = "${lib.toUpper (builtins.substring 0 1 config.networking.hostName)}${builtins.substring 1 (builtins.stringLength config.networking.hostName) config.networking.hostName} Dashboard";
  };

  # ── Service Configuration ────────────────────────────────────────────────
  my.services.natShare = {
    enable = true;
    wanInterface = "wlp170s0";
    lanInterface = "enp0s13f0u2";
  };

  # ── Jupyter Template Projects ───────────────────────────────────────────
  # Created on every rebuild so they're always available.
  # Runs as primary user since dataDir lives in ~/Documents.
  my.services.jupyter = {
    user = flake.config.me.username;
    group = "users";
    passwordFile = config.age.secrets.jupyter-password.path;
    templates = [
      { name = "project_template"; packages = [ "ipykernel" ]; description = "Starter template"; }
    ];
  };

  # ═══════════════════════════════════════════════════════════════════════════
  #  Additional Programs
  # ═══════════════════════════════════════════════════════════════════════════

  # ── Additional Programs ────────────────────────────────────────────────
  my.programs.ventoy.enable = true;

  # mosh client — pair with server's my.services.mosh for lag-free sessions
  # over flaky links (UDP, survives relay flaps).
  environment.systemPackages = with pkgs; [ mosh ];

  # ── Backup Source ───────────────────────────────────────────────────────
  # Push /home/seanc to the server's restic repository over SFTP (tailnet
  # SSH port 22). Inert until the backup-repo-passphrase agenix secret exists.
  my.services.backup-source = {
    enable = true;
    jobs.home = {
      paths = [ "/home/seanc" ];
    };
  };

  # ── OpenCode Zen provider ────────────────────────────────────────────────
  # Uses the shared opencode-token (same as opencode-go). The old dedicated
  # laptop-opencode-key secret was deleted; swap back if a new one is added.
  my.homeManager.extraConfig.my.programs.opencode.opencode-zen.keyFile =
    config.age.secrets.opencode-token.path;
}
