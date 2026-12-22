{ lib, config, flake, ... }:
let
  cfg = config.my.profiles;
  inherit (flake.config.me) username;
in
{
  config = lib.mkMerge [
    # Desktop choice (convenience toggle — sets both the profile flag and the
    # module enable; the hyprland/gnome profile blocks below provide the full
    # attrset bodies)
    (lib.mkIf (cfg.desktop.choice == "hyprland") {
      my.profiles.desktop.hyprland.enable = lib.mkDefault true;
      my.desktop.hyprland.enable = true;
    })
    (lib.mkIf (cfg.desktop.choice == "gnome") {
      my.profiles.desktop.gnome.enable = lib.mkDefault true;
      my.desktop.gnome.enable = true;
    })

    # Hyprland profile
    (lib.mkIf cfg.desktop.hyprland.enable {
      # NetworkManager: wireless + wired networking (mirrors GNOME's
      # networking.networkmanager.enable in gnome/config.nix).
      networking.networkmanager.enable = true;

      my.desktop.hyprland = {
        enable = true;

        # ── Appearance ──────────────────────────────────────────────────────
        appearance.enable = true;

        # ── Desktop utilities ───────────────────────────────────────────────
        # nm-applet (tray network manager), thunar, polkit, fonts, brightnessctl, etc.
        utilities.enable = true;

        # ── Idle / power management ─────────────────────────────────────────
        idle = {
          enable = true;
          # 15 minutes: displays power off (DPMS off) after a quarter hour idle.
          dpmsTimeout = 900;
          # mkDefault so a host can enable auto-suspend with a plain assignment.
          suspendTimeout = lib.mkDefault 0;
        };

        # ── Screen locker ───────────────────────────────────────────────────
        # hyprlock (Hyprland's own locker) instead of swaylock: it is the
        # upstream-maintained Wayland locker, uses Hyprland's session-lock
        # protocol, and — unlike swaylock — does read its theme from
        # /etc/xdg/hypr/hyprlock.conf (see lockscreen/theme.nix). mkDefault so
        # a host can still opt back into swaylock.
        lockscreen.useHyprlock = lib.mkDefault true;
        # Draw the configured wallpapers (span crops included) behind hyprlock;
        # falls back to the palette colour when no images exist.
        lockscreen.wallpaper.enable = lib.mkDefault true;

        # ── Caelestia shell ─────────────────────────────────────────────────
        # Replaces Waybar/wofi/mako and hyprlock on Hyprland hosts. Hosts can
        # override bar/launcher/notifications back on with a normal definition.
        bar.enable = lib.mkOverride 900 false;
        launcher.enable = lib.mkOverride 900 false;
        notifications.enable = lib.mkOverride 900 false;
        lockscreen.useCaelestia = lib.mkDefault true;
        wallpapers.followCaelestia = lib.mkDefault true;

        # Caelestia global shortcuts. `SUPER+L` is emitted by core/config.nix
        # when lockscreen.useCaelestia is enabled.
        core.extraBinds = [
          ''hl.bind(mainMod .. " + D", hl.dsp.global("caelestia:launcher"))''
          ''hl.bind(mainMod .. " + K", hl.dsp.global("caelestia:showall"))''
          ''hl.bind(mainMod .. " + N", hl.dsp.global("caelestia:sidebar"))''
          ''hl.bind(mainMod .. " + Tab", hl.dsp.global("caelestia:dashboard"))''
          ''hl.bind("CTRL + ALT + Delete", hl.dsp.global("caelestia:session"))''
        ];

        # ── Visual features ─────────────────────────────────────────────────
        colorpicker.enable = true;
        nightLight.enable = true;

        # ── Plugins ─────────────────────────────────────────────────────────
        pyprland.enable = true;
        pyprland.plugins = [ "scratchpads" "expose" "toggle_dpms" ];

        # ── Wallpapers ──────────────────────────────────────────────────────
        wallpapers = {
          backend = "awww";
          settings.awww = {
            transitionType = "simple";
            transitionStep = 2;
            transitionFps = 30;
          };
        };
      };

      # Caelestia Home Manager side for every Hyprland host (desktop/laptop),
      # not server/headless. The dynamic scheme follows the span source; the
      # shell background stays transparent so the awww/span overlay remains
      # visible and Caelestia's picker syncs into it.
      home-manager.users.${username}.my.programs.caelestia = {
        enable = lib.mkDefault true;
        wallpapersDir = lib.mkDefault config.my.desktop.hyprland.wallpapers.wallpaperDir;
        wallpaper = lib.mkDefault (
          if config.my.desktop.hyprland.wallpapers.span.enable
          then config.my.desktop.hyprland.wallpapers.span.source
          else if config.my.desktop.hyprland.wallpapers.images != [ ]
          then (builtins.head config.my.desktop.hyprland.wallpapers.images).path
          else null
        );
        ui = {
          background.wallpaperEnabled = false;
          appearance.transparency.enabled = true;
          general.idle.timeouts = [ ];
        };
      };
    })
    # GNOME desktop profile
    (lib.mkIf cfg.desktop.gnome.enable {
      my.desktop.gnome.enable = true;
    })

    # NVIDIA GPU profile (full desktop)
    (lib.mkIf cfg.gpu.nvidia.enable {
      my.hardware.gpu.nvidia.enable = true;
      my.hardware.gpu.nvidia.headless = false;
    })

    # NVIDIA GPU profile (headless/CUDA)
    (lib.mkIf cfg.gpu.nvidia-headless.enable {
      my.hardware.gpu.nvidia.enable = true;
      my.hardware.gpu.nvidia.headless = true;
      my.hardware.gpu.nvidia.cuda = true;
    })

    # Mesa GPU profile
    (lib.mkIf cfg.gpu.mesa.enable {
      my.hardware.gpu.mesa.enable = true;
    })

    # Battery/power management profile
    (lib.mkIf cfg.battery.enable {
      my.system.battery.enable = true;
    })

    # ── Power: Desktop profile (always plugged in) ────────────────────────
    (lib.mkIf (cfg.desktop.gnome.enable && cfg.power.desktop.enable) {
      home-manager.users.${username}.my.desktop.gnome = {
        screenBlankTimeout = lib.mkDefault 900;
        sleepInactiveACTimeout = lib.mkDefault 7200;
        sleepInactiveACType = lib.mkDefault "nothing";
        sleepInactiveBatteryTimeout = lib.mkDefault 7200;
        sleepInactiveBatteryType = lib.mkDefault "nothing";
        powerButtonAction = lib.mkDefault "nothing";
        lockEnabled = lib.mkDefault false;
      };
    })

    # Location profile (timezone, geoclue)
    (lib.mkIf cfg.location.enable {
      my.system.location.enable = true;
    })

    # Testing profile
    (lib.mkIf cfg.testing.enable {
      my.testing.enable = true;
    })

    # ── Theming: Stylix ─────────────────────────────────────────────────────
    (lib.mkIf cfg.theming.stylix.enable {
      my.theming.stylix.enable = true;
    })

    # ── Power: Laptop profile (battery-aware) ──────────────────────────────
    (lib.mkIf (cfg.desktop.gnome.enable && cfg.power.laptop.enable) {
      home-manager.users.${username}.my.desktop.gnome = {
        screenBlankTimeout = lib.mkDefault 300;
        sleepInactiveACTimeout = lib.mkDefault 3600;
        sleepInactiveACType = lib.mkDefault "nothing";
        sleepInactiveBatteryTimeout = lib.mkDefault 1800;
        sleepInactiveBatteryType = lib.mkDefault "nothing";
        powerButtonAction = lib.mkDefault "nothing";
        idleBrightness = lib.mkDefault 20;
        lockEnabled = lib.mkDefault true;
        lockDelay = lib.mkDefault 0;
      };
      my.profiles.battery.enable = lib.mkDefault true;
    })

    # Assertions to prevent conflicting profiles
    # NOTE: mesa+nvidia exclusivity assertion lives only in profiles/tests.nix
    {
      assertions = [
        {
          assertion = !(cfg.power.desktop.enable && cfg.power.laptop.enable);
          message = "Cannot enable both desktop and laptop power profiles.";
        }
        {
          assertion = (cfg.power.desktop.enable || cfg.power.laptop.enable) -> cfg.desktop.gnome.enable;
          message = "Power profiles require my.profiles.desktop.gnome.enable.";
        }
      ];
    }
  ];
}
