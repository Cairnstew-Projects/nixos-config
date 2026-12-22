{ lib, ... }:

let
  types = lib.types;

  nullable = type: description: lib.mkOption {
    type = types.nullOr type;
    default = null;
    inherit description;
  };

  toastOptions = {
    fullscreen = nullable (types.enum [ "off" "important" "all" ]) "Show toasts over fullscreen windows (`utilities.toasts.fullscreen`).";
    configLoaded = nullable types.bool "Toast when the config finishes loading.";
    chargingChanged = nullable types.bool "Toast when the charger is connected/disconnected.";
    gameModeChanged = nullable types.bool "Toast when game mode changes.";
    dndChanged = nullable types.bool "Toast when do-not-disturb changes.";
    audioOutputChanged = nullable types.bool "Toast when the default audio output changes.";
    audioInputChanged = nullable types.bool "Toast when the default audio input changes.";
    capsLockChanged = nullable types.bool "Toast when Caps Lock changes.";
    numLockChanged = nullable types.bool "Toast when Num Lock changes.";
    kbLayoutChanged = nullable types.bool "Toast when the keyboard layout changes.";
    kbLimit = nullable types.bool "Toast when a keyboard backlight limit is reached.";
    vpnChanged = nullable types.bool "Toast when VPN state changes.";
    nowPlaying = nullable types.bool "Toast when the now-playing track changes.";
  };

  warnLevelType = types.submodule {
    options = {
      level = lib.mkOption {
        type = types.int;
        description = "Battery percentage at or below which this warning fires.";
      };
      title = nullable types.str "Notification title.";
      message = nullable types.str "Notification body.";
      icon = nullable types.str "Material Symbols icon name.";
      critical = nullable types.bool "Render as an error toast instead of a warning.";
    };
  };
in
{
  options.my.programs.caelestia.notifications = {
    expire = nullable types.bool "Automatically expire notifications (`notifs.expire`).";
    fullscreen = nullable (types.enum [ "On" "Off" ]) "Show notifications over fullscreen windows (`notifs.fullscreen`).";
    defaultExpireTimeout = nullable types.int "Default notification timeout in ms.";
    fullscreenExpireTimeout = nullable types.int "Notification timeout while fullscreen, in ms.";
    clearThreshold = nullable types.float "Swipe distance threshold to dismiss a notification (0-1).";
    clearVelocity = nullable types.int "Swipe velocity threshold to dismiss a notification.";
    expandThreshold = nullable types.int "Vertical drag threshold to expand a notification group.";
    actionOnClick = nullable types.bool "Trigger the default notification action on click.";
    groupPreviewNum = nullable types.int "Number of notifications previewed in a collapsed group.";
    openExpanded = nullable types.bool "Open notification groups expanded by default.";

    toasts = lib.mkOption {
      type = types.submodule {
        freeformType = types.attrsOf types.anything;
        options = toastOptions;
      };
      default = { };
      description = ''
        Caelestia toast settings (`utilities.toasts.*`). Set individual toggles
        to false to silence them; unknown/new upstream keys can still be set
        directly through the freeform submodule.
      '';
    };

    battery = lib.mkOption {
      type = types.submodule {
        freeformType = types.attrsOf types.anything;
        options = {
          criticalLevel = nullable types.int "Battery percentage that triggers the hibernate warning.";

          warnLevels = lib.mkOption {
            type = types.nullOr (types.attrsOf warnLevelType);
            default = null;
            example = {
              low = {
                level = 20;
                title = "Low battery";
                message = "Plug in a charger";
                icon = "battery_android_frame_2";
              };
              critical = {
                level = 5;
                title = "Critical battery";
                message = "Plug in now";
                icon = "battery_android_alert";
                critical = true;
              };
            };
            description = ''
              Custom battery warning notifications (`general.battery.warnLevels`),
              keyed by a label so modules can add or override individual levels.
              When null, Caelestia's built-in warnings are used unchanged.
            '';
          };
        };
      };
      default = { };
      description = "Battery warning notifications (`general.battery`).";
    };
  };
}
