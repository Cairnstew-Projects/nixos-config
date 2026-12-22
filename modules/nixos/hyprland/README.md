# Hyprland

Hyprland Wayland compositor desktop environment. Organized as a modular set of submodules under `my.desktop.hyprland.*`.

## Quick Start

```nix
my.desktop.hyprland = {
  enable = true;
  user = "seanc";
};

my.monitors = [
  { name = "DP-1"; width = 2560; height = 1440; refreshRate = 144; x = 0; y = 0; primary = true; workspace = "1"; }
];
```

## Options

### Master Options (`my.desktop.hyprland.*`)

| Option | Type | Default | Description |
|--------|------|---------|-------------|
| `enable` | bool | `false` | Enable Hyprland and all default submodules |
| `user` | str | `me.username` | Primary user for the Hyprland session |
| — | — | — | `nvidia.enable` is set via submodule (see below) |
| `extraPackages` | list | `[]` | Additional system packages |
| `terminal` | pkg | `pkgs.ghostty` | Default terminal (SUPER+Return) |
| `useMonitors` | bool | `true` | Use `my.monitors` for display config |

### Submodule Options (`my.desktop.hyprland.<module>.*`)

Set `parent.enable = true` to enable all default submodules. Each can be overridden:

| Submodule | Option | Type | Default | Description |
|-----------|--------|------|---------|-------------|
| `core` | `enable` | bool | `true` | Compositor core: programs.hyprland, env vars, autostart, keybinds |
| | `workspaceStartup` | list | `[]` | Launch commands on specific workspaces `[{command, workspace, class?, title?, floating?, size?, position?, silent?}]` |
| | `extraExecOnce` | `[str]` | `[]` | Extra start commands not tied to a workspace |
| | `extraBinds` | `[str]` | `[]` | Extra Lua bind statements (see `settings.binds` for the typed form) |
| | `extraWindowRules` | `[str]` | `[]` | Extra Lua window-rule statements (see `settings.windowRules` for the typed form) |
| | `debug.trace` | bool | `false` | Set `HYPRLAND_TRACE`/`AQ_TRACE` for verbose logs |
| `settings` | — | — | — | **Full Hyprland configuration surface** — see [settings/README.md](./settings/README.md) |
| | `env` | attrs of str | XDG/GTK/cursor | Session environment (`hl.env`) |
| | `binds` | list | `[]` | Typed keybinds `{ keys, dispatcher, opts }` |
| | `windowRules` / `layerRules` | list | `[]` | Typed rules `{ match, rules, enabled?, name? }` |
| | `workspaceRules` | list | `[]` | Typed `{ workspace, rules }` rules |
| | `animations.curves` / `.entries` | list | `[]` | Bezier/spring curves and per-leaf animation entries |
| | `devices` / `gestures` / `permissions` | list | `[]` | Per-device config, gestures, app permissions |
| | `plugins` / `submaps` / `extraLua` | list | `[]` | Plugin loads, keybind submaps, raw Lua escape hatch |
| `bar` | `enable` | bool | `true` | Waybar status bar |
| | `style` | lines | `""` | Extra CSS for waybar |
| | `position` | enum | `"top"` | Waybar position (`top`/`bottom`) |
| | `height` | int | `30` | Waybar height in pixels |
| | `customModules` | attrs | `{}` | Custom waybar modules `{name = {exec, execIf?, interval?, format?, returnType?, position?}}` |
| `appearance` | `enable` | bool | `false` | Palette-derived border/shadow colour defaults in `settings` |
| | `overrides` | list | `[]` | Per-class opacity rules `{class, focused, unfocused}` |
| `launcher` | `enable` | bool | `true` | Wofi app launcher (SUPER+D) |
| | `package` | pkg | `pkgs.wofi` | Launcher package |
| | `args` | str | `"--show drun"` | Extra launcher args |
| `notifications` | `enable` | bool | `true` | Mako notification daemon |
| | `position` | enum | `"top-right"` | Popup position |
| | `defaultTimeout` | int | `5000` | Timeout in ms |
| | `width` | int | `380` | Popup width |
| `wallpapers` | `enable` | bool | `true` | Unified wallpaper management (hyprpaper/awww/mpvpaper/waypaper/swaybg) |
| | `backend` | enum | `"hyprpaper"` | Wallpaper daemon: `hyprpaper`, `awww`, `mpvpaper`, `waypaper`, or `swaybg` |
| | `followCaelestia` | bool | `false` | Apply the wallpaper selected in Caelestia’s picker to awww (regenerating span crops at runtime) |
| | `images` | list | `[]` | Wallpaper paths `[{path, output?}]` |
| | `span.enable` | bool | `false` | Span one image/video as one continuous canvas across all monitors |
| | `span.source` | path | — | Image/video to span (videos require `mpvpaper`) |
| | `span.fit` | enum | `"cover"` | `cover` / `contain` (black bars) / `stretch` |
| | `span.format` | enum | `"auto"` | `auto` (by extension), `image` (PNG), `video` (H.264 MP4) |
| | `span.segments` | list | `[]` | Manual per-output crops in canvas coordinates (default: derive from `my.monitors`) |
| | `span.package` | derivation / null | read-only | Generated per-output files (`<index>-<output>.png\|mp4`) |
| | `resolvedImages` | list | read-only | Images actually applied (span crops when enabled) |
| | `settings.awww.transitionType` | enum | `null` | awww transition effect |
| | `settings.awww.transitionStep` | int | `null` | awww transition smoothness |
| | `settings.awww.transitionFps` | int | `null` | awww transition frame rate |
| | `settings.awww.transitionAngle` | int | `null` | awww wipe angle |
| | `settings.awww.daemonArgs` | list | `[]` | Extra awww-daemon args |
| | `settings.mpvpaper.mpvOptions` | str | `"no-audio --loop-file=inf …"` | mpv options for mpvpaper |
| | `settings.mpvpaper.ipcSocket` | str | `null` | mpvpaper IPC socket path |
| | `settings.waypaper.backend` | enum | `"swaybg"` | Internal backend for Waypaper GUI |
| | `settings.waypaper.folder` | path | `null` | Wallpaper folder for Waypaper GUI |
| | `settings.waypaper.fillOption` | enum | `"cover"` | Fill mode (`cover`/`fill`/`fit`/`center`/`stretch`/`tile`) |
| `lockscreen` | `enable` | bool | `true` | Screen locker (SUPER+L) |
| | `package` | pkg | `pkgs.swaylock` | Lock screen package |
| | `useHyprlock` | bool | `false` | Use hyprlock instead of swaylock |
| | `useCaelestia` | bool | `false` | Delegate locking to the Caelestia shell (`my.programs.caelestia`); skips the standalone locker/theme files, dispatches `caelestia:lock` on SUPER+L, and makes hypridle lock/unlock commands no-ops |
| | `wallpaper.enable` | bool | `false` (profile: `true`) | Draw `wallpapers.resolvedImages` behind hyprlock |
| | `wallpaper.blurPasses` | int | `2` | hyprlock background blur passes (0 = off) |
| | `wallpaper.blurSize` | int | `8` | hyprlock background blur size |
| | `wallpaper.brightness` | float | `0.85` | hyprlock background brightness |
| `screenshot` | `enable` | bool | `true` | Grim+slurp (SHIFT+Print region→file+clipboard, Print full→file) |
| | `directory` | str | `"~/Pictures"` | Saved captures directory (both kinds) |
| `clipboard` | `enable` | bool | `true` | wl-clipboard + cliphist |
| | `history` | bool | `true` | Enable cliphist |
| `portal` | `enable` | bool | `true` | xdg-desktop-portal-hyprland |
| `displayManager` | `enable` | bool | `true` | Display manager (greetd or SDDM) |
| | `greeter` | enum | `"greetd"` | Display manager choice: `greetd` (TTY-based) or `sddm` (graphical) |
| | `greeterPackage` | pkg | `pkgs.tuigreet` | Greeter package for greetd (e.g. tuigreet, gtkgreet) |
| | `extraGreetdArgs` | `[str]` | `["--time" "--remember"]` | Extra CLI args for the greetd greeter command |
| | `sessionCommand` | str | `"start-hyprland"` | Session command passed to the greeter |
| `audio` | `enable` | bool | `true` | PipeWire + WirePlumber |
| `utilities` | `enable` | bool | `true` | polkit, thunar, gvfs, tumbler, nm-applet, fonts, brightnessctl, playerctl, imv, mpv, GTK theme |
| `nvidia` | `enable` | bool | `false` | Nvidia modesetting + kernel params + env vars (LIBVA_DRIVER_NAME, etc.) |

### Opt-in Submodules (disabled by default)

| Submodule | Option | Type | Default | Description |
|-----------|--------|------|---------|-------------|
| `idle` | `enable` | bool | `false` | Hypridle: auto-lock and suspend on inactivity |
| | `lockTimeout` | int | `300` | Seconds before lock (0=disable) |
| | `dpmsTimeout` | int | `600` | Seconds before DPMS off (0=disable) |
| | `suspendTimeout` | int | `900` | Seconds before suspend (0=disable) |
| | `nightWindow.enable` | bool | `false` | Only DPMS-off/suspend inside the window; day = lock only |
| | `nightWindow.start` | str | `"22:00"` | Local window open time (HH:MM, may cross midnight) |
| | `nightWindow.end` | str | `"07:00"` | Local window close time (HH:MM) |
| `colorpicker` | `enable` | bool | `false` | Hyprpicker color picker (SUPER+SHIFT+P) |
| `nightLight` | `enable` | bool | `false` | Hyprsunset blue-light filter (SUPER+SHIFT+N) |
| | `temperature` | int | `3500` | Color temperature in Kelvin |
| `pyprland` | `enable` | bool | `false` | Pyprland IPC plugins (scratchpads, expose, etc.) |
| | `plugins` | list | `[]` | Plugin names to enable |

<!-- awww + singular wallpaper submodule rows removed (recon M3/M4): standalone awww
     and legacy hyprpaper-daemon submodules were deleted; awww is configured via
     wallpapers.backend = "awww" and wallpapers owns all wallpaper backends. -->

## Full configuration surface

`my.desktop.hyprland.settings` declares **every** option Hyprland documents
(`hl.config()` surface: general, decoration, input, gestures, group, misc,
layers, binds, xwayland, opengl, render, cursor, ecosystem, debug, layouts,
experimental, input_capture, quirks) plus typed keyword options (`env`, `binds`,
`windowRules`, `layerRules`, `workspaceRules`, animations/curves, devices,
gestures, permissions, plugins, submaps). Each option carries a default and can
be overridden per host. The complete table lives in
[`settings/README.md`](./settings/README.md).

```nix
my.desktop.hyprland.settings = {
  general.gaps_out = 30;
  decoration.blur.enabled = true;
  input.touchpad.natural_scroll = false;
  misc.vrr = 1;
};
```

## Theming

Every UI submodule owns `my.desktop.hyprland.<module>.theme` (the shared
`mkAppTheme` shape: `enable`, `overrides`, read-only `palette`) and keeps all of
its colour code in `./<module>/theme.nix` — see `modules/AGENT.md` §2.2.

| Submodule | Generated artefact | Notes |
|---|---|---|
| `bar` | `/etc/xdg/waybar/style.css` | `backgroundOpacity`/`borderOpacity`/`hoverOpacity`/`popupOpacity`; `bar.style` is appended last |
| `notifications` | `/etc/xdg/mako/config` | `theme.settings` is the generated file |
| `lockscreen` | `~/.config/swaylock/config` or `/etc/xdg/hypr/hyprlock.conf` | one of the two, per `useHyprlock`; skipped when `useCaelestia` is enabled |
| `appearance` | — | sets `settings.general.col.active_border` / `inactive_border` / `settings.decoration.shadow.color` defaults from the palette |
| `utilities` | `/etc/xdg/gtk-3.0/settings.ini` | polarity + fonts + cursor; theme/icon names are omitted while stylix owns GTK |
| `displayManager` | SDDM theme package | Catppuccin flavour/accent follow the scheme |

Spotify's brand green (`#1db954`) in the bar stylesheet is deliberately fixed.

## Per-Monitor Configuration

Use the `my.monitors` option (defined in `modules/nixos/monitors/`) for display layout:

```nix
my.monitors = [
  { name = "DP-1"; width = 2560; height = 1440; refreshRate = 144;
    x = 0; y = 0; primary = true; workspace = "1"; }
  { name = "DP-2"; width = 1920; height = 1200; refreshRate = 60;
    x = 2560; y = 0; workspace = "2"; transform = 1; }
];
```

The `transform` field supports rotation: 0=normal, 1=90° (portrait), 2=180°, 3=270°.

## Enabling New Tools

All new tools are opt-in. Add to your host config:

```nix
my.desktop.hyprland = {
  idle.enable = true;
  colorpicker.enable = true;
  nightLight.enable = true;
  pyprland.enable = true;
  pyprland.plugins = [ "scratchpads" "expose" "monitors" ];
  wallpapers.backend = "awww";
  wallpapers.images = [
    { path = "/path/to/wallpaper.png"; }
    { path = "/path/to/other.png"; output = "DP-1"; }
  ];
  wallpapers.settings.awww.transitionType = "center";
};
```

## Related Modules

- **Imported by** [`modules/nixos/common.nix`](../common.nix) — enabled on all hosts via `my.*` options.
