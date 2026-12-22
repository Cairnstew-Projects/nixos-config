{ config, lib }:

let
  cfg = config.my.programs.caelestia;

  # Remove `_module` markers and unset (null) options recursively. Empty
  # attribute sets left behind by untouched submodules are dropped as well, so
  # generated JSON only contains the options actually configured.
  strip =
    v:
    if builtins.isAttrs v then
      let
        mapped = lib.mapAttrs (_: strip) (builtins.removeAttrs v [ "_module" ]);
        nonNull = lib.filterAttrs (_: x: x != null) mapped;
        nonEmpty = lib.filterAttrs (_: x: !(builtins.isAttrs x && x == { })) nonNull;
      in
      nonEmpty
    else if builtins.isList v then
      map strip v
    else
      v;

  iconRules = rules: map strip (builtins.attrValues rules);

  traySubs = lib.mapAttrsToList
    (id: sub: strip sub // { inherit id; })
    cfg.icons.traySubs;

  batteryWarnLevels =
    if cfg.notifications.battery.warnLevels == null then
      null
    else
      map strip (builtins.attrValues cfg.notifications.battery.warnLevels);

  barTyped = lib.recursiveUpdate (strip cfg.ui.bar) (strip {
    workspaces = {
      windowIcons = iconRules cfg.icons.windowRules;
      workspaceIcons =
        if cfg.icons.workspaceRules == { } then null else iconRules cfg.icons.workspaceRules;
      specialWorkspaceIcons =
        if cfg.icons.specialWorkspaceRules == { }
        then null
        else iconRules cfg.icons.specialWorkspaceRules;
    };
    tray = {
      iconSubs = if cfg.icons.traySubs == { } then null else traySubs;
      hiddenIcons = if cfg.icons.hiddenTrayIcons == [ ] then null else cfg.icons.hiddenTrayIcons;
    };
  });

  generalTyped = lib.recursiveUpdate (strip cfg.ui.general) (strip {
    apps = {
      inherit (cfg.apps) terminal explorer audio playback;
    };
    battery = {
      criticalLevel = cfg.notifications.battery.criticalLevel;
      warnLevels = batteryWarnLevels;
    };
  });

  utilitiesTyped = lib.recursiveUpdate (strip cfg.ui.utilities) (strip {
    toasts = cfg.notifications.toasts;
  });

  notifsTyped = strip {
    inherit (cfg.notifications)
      expire
      fullscreen
      defaultExpireTimeout
      fullscreenExpireTimeout
      clearThreshold
      clearVelocity
      expandThreshold
      actionOnClick
      groupPreviewNum
      openExpanded
      ;
  };

  shellTyped = strip {
    appearance = cfg.ui.appearance;
    background = cfg.ui.background;
    bar = barTyped;
    border = cfg.ui.border;
    dashboard = cfg.ui.dashboard;
    launcher = cfg.ui.launcher;
    lock = cfg.ui.lock;
    nexus = cfg.ui.nexus;
    notifs = notifsTyped;
    osd = cfg.ui.osd;
    services = cfg.ui.services;
    session = cfg.ui.session;
    sidebar = cfg.ui.sidebar;
    utilities = utilitiesTyped;
    paths = cfg.ui.paths;
    general = generalTyped;
  };

  libTyped = strip {
    theme = {
      targets = cfg.theme.targets;
      iconTheme = cfg.icons.theme;
      iconThemeLight = cfg.icons.light;
      iconThemeDark = cfg.icons.dark;
    }
    // lib.optionalAttrs (effectivePostHook != "") {
      postHook = effectivePostHook;
    };
    scheme = {
      smart = {
        mode = cfg.theme.smart.mode;
        flavour = cfg.theme.smart.flavour;
      };
    };
    paths = lib.optionalAttrs (cfg.wallpapersDir != null) {
      wallpapersDir = "${cfg.wallpapersDir}";
    };
  };

  effectivePostHook = lib.concatStringsSep "\n" (
    lib.filter (s: s != "") ([ cfg.theme.postHook ] ++ cfg.theme.postHooks)
  );

  # The nixpkgs 2.5.x shell delegates scheme/wallpaper applies to the Python
  # CLI, which reads `theme.enable<Target>` from cli.json (not config.json's
  # `theme.targets`). Keep both surfaces in sync from one `targets` option.
  cliTargetKey = {
    terminal = "enableTerm";
    hypr = "enableHypr";
    discord = "enableDiscord";
    spicetify = "enableSpicetify";
    pandora = "enablePandora";
    fuzzel = "enableFuzzel";
    btop = "enableBtop";
    nvtop = "enableNvtop";
    htop = "enableHtop";
    gtk = "enableGtk";
    qt = "enableQt";
    warp = "enableWarp";
    chromium = "enableChromium";
    zed = "enableZed";
    cava = "enableCava";
  };

  # Nix owns the rest of the repo's application configs, so the CLI must not
  # rewrite them when it applies a scheme. `targets` opts individual writers
  # back in; `postHooks` are registered here too because the CLI reads them
  # from cli.json.
  defaultCliSettings = {
    theme =
      lib.genAttrs (builtins.attrValues cliTargetKey) (_: false)
      // lib.listToAttrs (map
        (target: {
          name = cliTargetKey.${target};
          value = cfg.theme.targets.${target} or false;
        })
        (builtins.attrNames cliTargetKey))
      // lib.optionalAttrs (effectivePostHook != "") {
        postHook = effectivePostHook;
      };
  };
in
{
  shellSettings = lib.recursiveUpdate shellTyped cfg.settings;
  libSettings = lib.recursiveUpdate libTyped cfg.libSettings;
  cliSettings = lib.recursiveUpdate defaultCliSettings cfg.cli.settings;
}
