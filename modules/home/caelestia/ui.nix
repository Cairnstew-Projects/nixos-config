{ lib, ... }:

let
  types = lib.types;

  nullable = type: description: lib.mkOption {
    type = types.nullOr type;
    default = null;
    inherit description;
  };

  mkSection = description: options: lib.mkOption {
    type = types.submodule {
      freeformType = types.attrsOf types.anything;
      inherit options;
    };
    default = { };
    inherit description;
  };

  entryType = types.submodule {
    options = {
      id = lib.mkOption { type = types.str; description = "Caelestia entry/toggle id."; };
      enabled = nullable types.bool "Whether the entry is enabled.";
    };
  };

  actionType = types.submodule {
    options = {
      name = lib.mkOption { type = types.str; description = "Action display name."; };
      icon = nullable types.str "Material Symbols icon name.";
      description = nullable types.str "Action description shown in the launcher.";
      command = lib.mkOption {
        type = types.listOf types.str;
        description = "Command Caelestia runs for the action.";
      };
      enabled = nullable types.bool "Whether the action is shown.";
      dangerous = nullable types.bool "Whether the action is treated as dangerous.";
    };
  };

  playerAliasType = types.submodule {
    options = {
      from = lib.mkOption { type = types.str; description = "MPRIS player identity to match."; };
      to = lib.mkOption { type = types.str; description = "Display name to show."; };
    };
  };

  transparencyType = types.submodule {
    freeformType = types.attrsOf types.anything;
    options = {
      enabled = nullable types.bool "Enable translucent surfaces.";
      base = nullable types.float "Base surface opacity (0-1).";
      layers = nullable types.float "Layer opacity (0-1).";
      blurEnabled = nullable types.bool "Enable blur behind transparent surfaces.";
    };
  };

  idleType = types.submodule {
    freeformType = types.attrsOf types.anything;
    options = {
      lockBeforeSleep = nullable types.bool "Lock before sleeping.";
      inhibitWhenAudio = nullable types.bool "Inhibit idle while audio plays.";
      inhibitWhenCharging = nullable types.bool "Inhibit idle while charging.";
      timeouts = nullable (types.listOf (types.attrsOf types.anything))
        "Idle timeouts (`timeout`, `idleAction`, `returnAction`, ...). Set to [] to disable Caelestia idle handling.";
    };
  };
in
{
  options.my.programs.caelestia.ui = {
    appearance = mkSection "Caelestia appearance tokens (`appearance` in shell.json)." {
      deformScale = nullable types.float "Global deformation scale.";
      rounding = nullable (types.attrsOf types.anything) "Rounding scale (`appearance.rounding`).";
      spacing = nullable (types.attrsOf types.anything) "Spacing scale (`appearance.spacing`).";
      padding = nullable (types.attrsOf types.anything) "Padding scale (`appearance.padding`).";
      font = nullable (types.attrsOf types.anything) "Font settings (`appearance.font`).";
      anim = nullable (types.attrsOf types.anything) "Animation duration scale (`appearance.anim`).";
      transparency = nullable transparencyType "Transparency settings (`appearance.transparency`).";
    };

    background = mkSection "Background layer, desktop clock and visualiser (`background`)." {
      enabled = nullable types.bool "Enable the background window.";
      wallpaperEnabled = nullable types.bool "Let Caelestia draw its own wallpaper layer.";
      wallpaperTransition = nullable types.str "Wallpaper transition name.";
      desktopClock = nullable (types.attrsOf types.anything) "Desktop clock settings.";
      visualiser = nullable (types.attrsOf types.anything) "Background audio visualiser settings.";
    };

    bar = mkSection "Bar layout and behaviour (`bar`)." {
      persistent = nullable types.bool "Always show the bar.";
      showOnHover = nullable types.bool "Reveal the bar when hovered.";
      dragThreshold = nullable types.int "Drag threshold in pixels.";
      scrollActions = nullable (types.attrsOf types.bool) "Scroll actions (`workspaces`, `volume`, `brightness`).";
      popouts = nullable (types.attrsOf types.bool) "Popout toggles (`activeWindow`, `tray`, `statusIcons`).";
      workspaces = nullable (types.attrsOf types.anything) "Workspace display settings.";
      activeWindow = nullable (types.attrsOf types.anything) "Active-window widget settings.";
      tray = nullable (types.attrsOf types.anything) "Tray widget settings.";
      clock = nullable (types.attrsOf types.anything) "Clock widget settings.";
      statusIcons = nullable (types.listOf entryType) "Status icon entries and their order.";
      entries = nullable (types.listOf entryType) "Bar entries and their order.";
      excludedScreens = nullable (types.listOf types.str) "Screen names where the bar is hidden.";
    };

    border = mkSection "Screen border effect (`border`)." {
      thickness = nullable types.int "Border thickness in pixels.";
      rounding = nullable types.int "Border rounding in pixels.";
      smoothing = nullable types.int "Border corner smoothing.";
      screenRounding = nullable types.int "Screen rounding in pixels.";
    };

    dashboard = mkSection "Dashboard panels (`dashboard`)." {
      enabled = nullable types.bool "Enable the dashboard.";
      showOnHover = nullable types.bool "Reveal the dashboard on hover.";
      showDashboard = nullable types.bool "Show the dashboard card.";
      showMedia = nullable types.bool "Show the media card.";
      showPerformance = nullable types.bool "Show the performance card.";
      showWeather = nullable types.bool "Show the weather card.";
      showClockSeconds = nullable types.bool "Show seconds in the dashboard clock.";
      mediaUpdateInterval = nullable types.int "Media update interval in ms.";
      resourceUpdateInterval = nullable types.int "Resource update interval in ms.";
      dragThreshold = nullable types.int "Drag threshold in pixels.";
      performance = nullable (types.attrsOf types.bool) "Performance card toggles.";
    };

    launcher = mkSection "Launcher behaviour, actions and app filters (`launcher`)." {
      enabled = nullable types.bool "Enable the launcher.";
      showOnHover = nullable types.bool "Reveal the launcher on hover.";
      maxShown = nullable types.int "Maximum results shown.";
      maxWallpapers = nullable types.int "Maximum wallpapers shown.";
      specialPrefix = nullable types.str "Prefix for special launcher commands.";
      actionPrefix = nullable types.str "Prefix for launcher actions.";
      enableDangerousActions = nullable types.bool "Allow dangerous actions.";
      dragThreshold = nullable types.int "Drag threshold in pixels.";
      vimKeybinds = nullable types.bool "Enable vim keybinds in the launcher.";
      favouriteApps = nullable (types.listOf types.str) "Pinned/favourite app desktop ids.";
      hiddenApps = nullable (types.listOf types.str) "App desktop ids hidden from the launcher.";
      useFuzzy = nullable (types.attrsOf types.bool) "Fuzzy matching toggles (`apps`, `actions`, `schemes`, `wallpapers`).";
      actions = nullable (types.listOf actionType) "Custom launcher actions (`>name`).";
    };

    lock = mkSection "Caelestia lock screen (`lock`)." {
      enabled = nullable types.bool "Enable the lock screen.";
      hidden = nullable types.bool "Hide the lock screen content.";
      useWallpaper = nullable types.bool "Use the wallpaper as the lock screen background.";
      recolourLogo = nullable types.bool "Recolour the logo to the palette.";
      enableFprint = nullable types.bool "Enable fingerprint authentication.";
      maxFprintTries = nullable types.int "Maximum fingerprint attempts.";
      enableFaceAuth = nullable types.bool "Enable face authentication.";
      faceAuthProvider = nullable (types.enum [ "Howdy" "Visage" ]) "Face authentication provider.";
      maxFaceAuthTries = nullable types.int "Maximum face authentication attempts.";
      triggerFaceAuthOnWake = nullable types.bool "Start face authentication when waking.";
      hideNotifs = nullable types.bool "Hide notifications on the lock screen.";
      enableSessionControls = nullable types.bool "Show session controls on the lock screen.";
    };

    nexus = mkSection "Nexus settings UI (`nexus`)." {
      wallpapersPerRow = nullable types.int "Wallpapers shown per row.";
      maxNetworksShown = nullable types.int "Maximum networks shown.";
      networkRescanInterval = nullable types.int "Network rescan interval in ms.";
    };

    osd = mkSection "On-screen display (`osd`)." {
      enabled = nullable types.bool "Enable the OSD.";
      hideDelay = nullable types.int "OSD hide delay in ms.";
      enableBrightness = nullable types.bool "Show the brightness OSD.";
      enableMicrophone = nullable types.bool "Show the microphone OSD.";
      showOnHover = nullable types.bool "Reveal the OSD on hover.";
    };

    services = mkSection "Shell services (`services`)." {
      weatherLocation = nullable types.str "Weather location.";
      weatherUnits = nullable (types.enum [ "Auto" "Celsius" "Fahrenheit" "Kelvin" ]) "Weather temperature unit.";
      sensorUnits = nullable (types.enum [ "Auto" "Celsius" "Fahrenheit" "Kelvin" ]) "Sensor temperature unit.";
      dataUnits = nullable (types.enum [ "Binary" "Decimal" ]) "Data size units.";
      clockFormat = nullable (types.enum [ "Auto" "TwelveHour" "TwentyFourHour" ]) "Clock format.";
      gpuType = nullable (types.enum [ "Auto" "Nvidia" "Generic" "None" ]) "GPU detection mode.";
      visualiserBars = nullable types.int "Number of audio visualiser bars.";
      audioIncrement = nullable types.float "Audio volume step (0-1).";
      brightnessIncrement = nullable types.float "Brightness step (0-1).";
      maxVolume = nullable types.float "Maximum volume multiplier.";
      defaultPlayer = nullable types.str "Preferred MPRIS player.";
      playerAliases = nullable (types.listOf playerAliasType) "MPRIS player name aliases.";
      lyricsBackend = nullable (types.enum [ "Auto" "Local" "LRCLIB" "NetEase" ]) "Lyrics backend.";
    };

    session = mkSection "Session menu (`session`)." {
      enabled = nullable types.bool "Enable the session menu.";
      dragThreshold = nullable types.int "Drag threshold in pixels.";
      vimKeybinds = nullable types.bool "Enable vim keybinds.";
      icons = nullable (types.attrsOf types.str) "Session action icons (`logout`, `shutdown`, `hibernate`, `reboot`).";
      commands = nullable (types.attrsOf (types.listOf types.str)) "Session action commands.";
    };

    sidebar = mkSection "Sidebar (`sidebar`)." {
      enabled = nullable types.bool "Enable the sidebar.";
      showOnHover = nullable types.bool "Reveal the sidebar on hover.";
      minHoverThreshold = nullable types.int "Minimum hover distance in px.";
      dragThreshold = nullable types.int "Drag threshold in px.";
    };

    utilities = mkSection "Utilities overlay, quick toggles and game mode (`utilities`)." {
      enabled = nullable types.bool "Enable the utilities overlay.";
      maxToasts = nullable types.int "Maximum simultaneous toasts.";
      showOnHover = nullable types.bool "Reveal utilities on hover.";
      cards = nullable (types.attrsOf types.bool) "Utility card toggles.";
      vpn = nullable (types.attrsOf types.anything) "VPN provider configuration.";
      gameMode = nullable (types.attrsOf types.anything) "Game mode Hyprland option overrides.";
      quickToggles = nullable (types.listOf entryType) "Quick toggle entries and their order.";
    };

    paths = mkSection "Shell asset paths (`paths`)." {
      lyricsDir = nullable types.str "Lyrics directory.";
      sessionGif = nullable types.str "Session menu GIF.";
      mediaGif = nullable types.str "Media GIF.";
      noNotifsPic = nullable types.str "Image shown when there are no notifications.";
      lockNoNotifsPic = nullable types.str "Lock screen no-notifications image.";
    };

    general = mkSection "General shell settings (`general`)." {
      logo = nullable types.str "Logo path/name.";
      language = nullable types.str "UI language.";
      showOverFullscreen = nullable types.bool "Show shell UI over fullscreen windows.";
      mediaGifSpeedAdjustment = nullable types.float "Media GIF speed adjustment.";
      sessionGifSpeed = nullable types.float "Session GIF speed.";
      idle = nullable idleType "Idle handling (Caelestia `general.idle`).";
    };
  };
}
