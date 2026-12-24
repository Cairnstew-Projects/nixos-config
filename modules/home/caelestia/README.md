# Caelestia Shell

Installs and configures the [Caelestia](https://github.com/caelestia-dots/shell)
Quickshell desktop shell: Material You bar, launcher, dashboard, notifications,
OSD and lock screen. Colours are derived dynamically from the current wallpaper.

The module is split into submodules so other modules/hosts can extend it
without touching the JSON assembly:

| File | Owns |
|------|------|
| `options.nix` | Core enable/package, raw `settings`/`libSettings` escape hatches, `wallpaper(sDir)`, `cli.*`, `systemd.*` |
| `apps.nix` | `my.programs.caelestia.apps` (`general.apps.*`) |
| `theme.nix` | `my.programs.caelestia.theme` (targets, icon themes, post-hook, custom templates, dynamic-theme pointer) |
| `notifications.nix` | `my.programs.caelestia.notifications` (`notifs.*`, toasts, battery warnings) |
| `icons.nix` | `my.programs.caelestia.icons` (icon theme package, GTK icon theme, window/workspace/tray icon rules) |
| `ui.nix` | `my.programs.caelestia.ui` (typed sections for appearance, bar, launcher, dashboard, lock, OSD, services, session, sidebar, utilities, paths, general, …) |
| `settings.nix` | Pure assembly of `shell.json` / `config.json` / `cli.json` from the submodules + raw overrides |
| `spotify.nix` | `my.programs.caelestia.spotify` (Spotify dashboard tab: enable, assets path, backend command) |
| `config.nix` | Writes the JSON files, seeds the dynamic scheme, runs the systemd service, applies `shell-patches.nix` |
| `shell-patches.nix` | Composes shell package patches (Spotify tab + optional Automation.qml) in one `overrideAttrs` |
| `mcp.nix` | `my.programs.caelestia.mcp` — registers the `caelestia` MCP server with opencode and passes gates |
| `mcp/` | Stdlib Python MCP server (shell IPC/CLI/state, live UI observation, dev-shell overlay, QML probes) |
| `assets/automation/` | `Automation.qml` IPC target + patch script (optional, `mcp.automation.enable`) |
| `tests.nix` | Assertions |

## Options

| Option | Type | Default | Description |
|--------|------|---------|-------------|
| `my.programs.caelestia.enable` | bool | `false` | Enable the Caelestia shell and systemd user service |
| `package` | package | `pkgs.caelestia-shell` | Caelestia shell package |
| `settings` | attrs | `{ }` | Raw shell overrides deep-merged last into `~/.config/caelestia/shell.json` |
| `libSettings` | attrs | `{ }` | Raw core/lib overrides deep-merged last into `~/.config/caelestia/config.json` |
| `wallpapersDir` | path or null | `null` | Directory Caelestia’s wallpaper picker scans (`paths.wallpapersDir` in `config.json`, and `CAELESTIA_WALLPAPERS_DIR` for the CLI) |
| `wallpaper` | path or null | `null` | Wallpaper registered with Caelestia on activation for the dynamic scheme |
| `systemd.enable` | bool | `true` | Run `caelestia-shell` as a systemd user service |
| `systemd.target` | str | `"hyprland-session.target"` | Target that starts (and owns) the service |
| `systemd.environment` | list of str | `[ ]` | Extra environment variables for the service |
| `cli.enable` | bool | `true` | Install the `caelestia` CLI and write `cli.json` |
| `cli.package` | package | `pkgs.caelestia-cli` | CLI package |
| `cli.settings` | attrs | `{ }` | Raw CLI settings deep-merged into `~/.config/caelestia/cli.json` |
| `spotify.enable` | bool | `false` | Patch the shell package with the Spotify dashboard tab (after Media, before Performance) |
| `spotify.assets` | str | `services.spotify-playlist-manager.package` `/share/spotify-playlist-manager/caelestia` | Upstream QML assets + `patch_shell.py` (inherited from the flake input) |
| `spotify.command` | str | `services.spotify-playlist-manager.customClient.package` `spotify` wrapper | Backend executable invoked as `<command> ui <subcommand>` by the tab |

### `apps`

`terminal` (defaults to `flake.config.preferences.terminal` or `ghostty`),
`explorer` (`thunar`), `audio` (`pavucontrol`), `playback` (`mpv`). Maps to
`general.apps.*`.

### `notifications`

Typed `notifs.*` settings (`expire`, `fullscreen`, `defaultExpireTimeout`,
`fullscreenExpireTimeout`, `clearThreshold`, `clearVelocity`,
`expandThreshold`, `actionOnClick`, `groupPreviewNum`, `openExpanded`).

- `notifications.toasts.*` maps to `utilities.toasts.*` (silence individual
  toasts by setting them to `false`).
- `notifications.battery.warnLevels.<label>` maps to
  `general.battery.warnLevels` and accepts `{ level, title, message, icon,
  critical }`; `notifications.battery.criticalLevel` maps to
  `general.battery.criticalLevel`. Keying by label lets modules add/override
  individual warning levels.

All nullable fields default to `null` and are omitted from JSON, so
unconfigured values continue to follow Caelestia’s upstream defaults.

### `icons`

- `package` (default `pkgs.papirus-icon-theme`) installs the icon theme
  Caelestia expects; `theme`, `light` (`Papirus-Light`), `dark`
  (`Papirus-Dark`) map to `theme.iconTheme*` in `config.json`.
- `gtk = true` sets the Home Manager GTK icon theme to `light`/`dark` following
  `my.theming.polarity`.
- `windowRules.<label>` maps to `bar.workspaces.windowIcons`; the defaults cover
  the common apps in this config (Steam, Ghostty, Helium, Firefox, Spotify,
  Discord, Obsidian, VS Code, Zed, Thunar, mpv, OBS, Jellyfin, PoE2-Filter,
  VNC, Project Zomboid, OpenCode, …).
- `workspaceRules.<label>` / `specialWorkspaceRules.<label>` map to
  `bar.workspaces.workspaceIcons` / `specialWorkspaceIcons`.
- `traySubs.<id>` / `hiddenTrayIcons` map to `bar.tray.iconSubs` /
  `bar.tray.hiddenIcons`.

### `ui`

`ui.<section>` exposes typed, nullable options for every Caelestia shell
section (`appearance`, `background`, `bar`, `border`, `dashboard`, `launcher`,
`lock`, `nexus`, `osd`, `services`, `session`, `sidebar`, `utilities`, `paths`,
`general`). Each section is a submodule with `freeformType = attrsOf anything`,
so new upstream keys can be set immediately without changing this module. All
typed options default to `null` and are omitted from JSON unless set.

Examples:

```nix
my.programs.caelestia.ui = {
  background.wallpaperEnabled = false;
  appearance.transparency.enabled = true;
  general.idle.timeouts = [ ]; # hypridle owns idle
  launcher.actions = [
    {
      name = "Reboot to Windows";
      icon = "restart_alt";
      command = [ "reboot" ];
      dangerous = true;
    }
  ];
  bar.statusIcons = [
    { id = "network"; enabled = true; }
    { id = "bluetooth"; enabled = true; }
    { id = "battery"; enabled = true; }
  ];
};
```

### `spotify` — dashboard tab

`my.programs.caelestia.spotify.enable = true` patches the configured Caelestia
shell package (via `overrideAttrs`) to install `Spotify.qml` + `spotify/`
helpers under `share/caelestia-shell/modules/dashboard/`, inserts a **Spotify**
dashboard tab after **Media** and before **Performance** in `Content.qml`, and
injects `spotify.command` into the tab backend. The QML assets and
`patch_shell.py` are inherited from the upstream `spotify-playlist-manager`
package output (`share/spotify-playlist-manager/caelestia`) rather than
vendored here. The tab browses playlists, searches tracks, selects playback,
sorts by rating and integrates the 1-10 rater; it talks to the backend through
the JSON `spotify-playlist-manager ui` CLI (no web service). Enable the upstream
`services.spotify-playlist-manager` Home Manager module (and MPRIS bridge) to
provide the `spotify` wrapper that `spotify.command` defaults to.

### `mcp` — live control, verification and UI development server

`my.programs.caelestia.mcp.enable` (default `true` when Caelestia is enabled)
registers `my.programs.opencode.mcp.caelestia` — a stdlib-only Python stdio
MCP server under `mcp/`. It exposes:

- **Shell control**: `caelestia_status`, `caelestia_ipc_list`/`caelestia_ipc_call`
  over the live `ipc show` interface, drawers, toaster, picker, lock, brightness,
  wallpaper, scheme, notifications, MPRIS, game mode, idle inhibitor, Hyprland
  state. `shell_logs` filters journal QML errors; `shell_restart` is gated.
- **Config/state (read-only)**: `caelestia_config_read/list/explain` (JSON path →
  `my.programs.caelestia.*` candidate), `caelestia_state`
  (scheme/palette, wallpaper, theme templates, notifications, launcher app db).
- **Live UI verification**: `ui_screenshot` (grim, returns inline image +
  path), `ui_click`/`ui_type` (wlrctl/wtype, gated by `allowInput`),
  `ui_monitors`, `ui_wait_for` (IPC/plugin/file/log conditions) and
  `ui_snapshot` (optional open dashboard/tab → wait → screenshot → plugin state
  → QML errors since start).
- **Dev-shell overlay** (`allowDevShell`, default off): `dev_overlay_sync`
  builds a writable copy of the installed shell tree with repo QML symlinked and
  `settings.watchFiles: true`; `dev_start` stops `caelestia.service` and runs the
  overlay; `dev_stop` restores the service; `dev_reload`, `dev_status`,
  `dev_logs`, `dev_diff_installed`, `dev_promote` (report only). `qml_probe`
  runs an isolated `quickshell -p` probe offscreen.
- **Custom-UI plugins**: with `mcp.automation.enable = true` the shell package is
  patched with `assets/automation/Automation.qml` (IPC target `automation`):
  `dashboard_tabs`/`dashboard_open`/`dashboard_select_tab`,
  `automation_ui_state`, `automation_services`, and the `Automation.register(id,
  { title, state, actions })` / `registerControl(id, { label, invoke })` registry
  consumed by `ui_plugins_list`/`ui_plugin_state`/`ui_plugin_action` and
  `ui_controls_list`/`ui_control_invoke`. This avoids pointer input entirely.
  Custom QML calls `Automation.register(...)` after `import
  qs.modules.automation`; default off until verified live after a rebuild.
- **Spotify backend helpers**: `spotify_ui` (read-only `spotify ui` subcommands
  by default; `allowBackendActions` for mutating ones) and `spotify_logs`
  (structured `spm.log` filter).

Gates (defaults): `allowInput = true`; `allowServiceRestart`,
`allowUnlock`, `allowPower`, `allowLauncherExec`, `allowHyprDispatch`,
`allowNetworkConnect`, `allowDevShell`, `allowBackendActions` all `false`.
Disabled tools are omitted from `tools/list` and refused at call time.
Config JSONs are read-only store symlinks; edit the repo, rebuild and restart
the service (`settings.watchFiles: false`).

### `theme` and the dynamic theme pointer

`my.programs.caelestia.theme` is the integration surface for custom software
that wants to follow Caelestia’s dynamic Material You palette:

- `targets` maps to both `theme.targets.*` in `config.json` (newer shell/lib)
  and the matching `theme.enable*` flags in `cli.json` (the nixpkgs 2.5.x shell
  delegates scheme/wallpaper applies to the Python CLI). All known targets are
  `false` by default so Caelestia never overwrites Nix-managed configs; enable
  individual targets if you want Caelestia to own them.
- `postHook` maps to `theme.postHook`; it runs after every scheme apply with
  `SCHEME_NAME`, `SCHEME_FLAVOUR`, `SCHEME_MODE` and `SCHEME_COLOURS` in its
  environment.
- `postHooks` is a list of additional commands appended after `postHook`
  (joined with newlines into both `config.json` and `cli.json`). Modules such
  as Helium use it to refresh their own consumers without clobbering a
  user-supplied `postHook`.
- `smart.mode` / `smart.flavour` map to `scheme.smart.*`.
- `templates.<name>` is an attrset of custom templates rendered by Caelestia:
  each entry takes `text` (inline template) or `source` (file path) plus
  `target` (path that should expose the rendered file, `~`/relative to `$HOME`
  allowed). The template file is installed at
  `~/.config/caelestia/templates/<name>`; the Caelestia CLI renders it to
  `~/.local/state/caelestia/theme/<name>` on every scheme/wallpaper change,
  and activation symlinks `target` there and re-applies the current scheme so
  the rendered file exists after a template change.
  - `contrastMode = true` post-processes the rendered JSON after Caelestia
    renders it, raising foreground colours below `contrastRatio` (default
    `7.0`, WCAG AAA) against the template's `background` colour. It preserves
    hue/saturation and only adjusts lightness (lightens on dark backgrounds,
    darkens on light), leaving background/border layer keys (`*background*`,
    `*Bg`, `border`, `borderSubtle`, `shadow`, `scrim`) untouched. A
    `caelestia-theme-contrast-apply` post-hook keeps the adjustment in place
    across scheme/wallpaper changes. OpenCode enables this for readability.
  - `contrastRatio` (1–21, default `7.0`) is the minimum WCAG contrast ratio
    used when `contrastMode` is enabled.
- `pointer = true` creates a stable symlink at `pointerFile` (default
  `~/.config/caelestia/theme/current.json`) pointing at Caelestia’s live
  `scheme.json`.
- Read-only path options and environment variables:
  - `theme.stateDir` / `theme.schemeFile` (`$XDG_STATE_HOME/caelestia/scheme.json`)
    — live palette JSON (`name`, `flavour`, `mode`, `colours`).
  - `theme.sequencesFile` — terminal ANSI sequences when the terminal target is
    enabled.
  - `theme.hyprSchemeFile` — Lua scheme file when `theme.targets.hypr = true`.
  - `theme.templatesDir` — directory the CLI scans for custom templates
    (`~/.config/caelestia/templates`).
  - `theme.renderedThemesDir` — directory the CLI writes rendered templates to
    (`~/.local/state/caelestia/theme`).
  - `CAELESTIA_SCHEME_FILE`, `CAELESTIA_THEME_FILE`, `CAELESTIA_SEQUENCES_FILE`,
    `CAELESTIA_THEMES_DIR` exported via `home.sessionVariables`.

Example — make a custom app follow the dynamic palette:

```nix
my.programs.caelestia.theme.templates.my-app = {
  text = ''
    {
      "background": "{{ surface.hex }}",
      "foreground": "{{ onSurface.hex }}",
      "accent": "{{ primary.hex }}",
      "mode": "{{ mode }}"
    }
  '';
  target = "~/.config/my-app/theme.json";
};
```

Template fields support `{{ <colour>.hex }}`, `.hexalpha`, `.rgb`, `.rgbalpha`,
`.red`, `.green`, `.blue`, `.hsl`, `.hue`, `.saturation`, `.lightness`, plus
`{{ mode }}`. `<colour>` is any Caelestia scheme colour (`primary`, `onPrimary`,
`surface`, `onSurface`, `background`, `outline`, `term0`…`term15`,
`rosewater`…`lavender`, …).

## Usage

```nix
my.programs.caelestia = {
  enable = true;
  wallpaper = config.my.desktop.hyprland.wallpapers.span.source;
  ui = {
    background.wallpaperEnabled = false; # keep the awww/span overlay visible
    appearance.transparency.enabled = true;
    general.idle.timeouts = [ ]; # hypridle owns idle
  };
};

# Delegate SUPER+L and hypridle lock commands to Caelestia's lock screen.
my.desktop.hyprland.lockscreen.useCaelestia = true;
```

Wire the shell's global shortcuts in Hyprland with
`hl.dsp.global("caelestia:<shortcut>")` (for example `launcher`, `lock`,
`showall`, `sidebar`, `dashboard`, `session`).

## Behaviour

- `shell.json` is assembled from the typed submodules and then deep-merged with
  `settings` (raw overrides win). `config.json` is assembled from `theme`/`icons`/
  `wallpapersDir` and then deep-merged with `libSettings`. `cli.json` disables
  every CLI theme writer by default.
- When `wallpaper` is set, Home Manager activation runs
  `caelestia wallpaper -f <path> --no-smart` and then
  `caelestia scheme set -n dynamic` if needed. This creates the wallpaper state,
  thumbnail and `scheme.json` state the shell uses for dynamic colours.
  `cli.enable` must be true when `wallpaper` is set.
- The service starts with `systemd.target`, restarts on failure, and is
  restarted when `shell.json` changes.
- `background.wallpaperEnabled = false` keeps the shell background transparent
  so an external wallpaper backend (awww/span) shows through.
- The Caelestia lock screen reacts to logind `Lock`/`Unlock` signals; set
  `my.desktop.hyprland.lockscreen.useCaelestia = true` so the standalone
  swaylock/hyprlock package and theme files are skipped and `SUPER+L` dispatches
  `caelestia:lock`. `hypridle` then uses no-op lock/unlock commands while still
  triggering `loginctl lock-session` on idle.

## Verification

```bash
systemctl --user status caelestia.service
journalctl --user -u caelestia.service -f
hyprctl layers
cat ~/.local/state/caelestia/scheme.json
cat ~/.config/caelestia/shell.json
cat ~/.config/caelestia/config.json
ls -l ~/.config/caelestia/theme/current.json
```
