# Caelestia MCP server & live custom-UI dev harness — plan

**Date:** 2026-12-24
**Status:** Proposal only — nothing implemented yet.

## 1. Purpose

Build an in-depth MCP server for the Caelestia shell (`my.programs.caelestia`)
that exposes the shell's UI, controls, config, services and runtime state to
agents.

**Immediate driver:** development and *live verification* of the
`spotify-playlist-manager` Caelestia dashboard tab (the agent repo at
`~/Projects/spotify-playlist-manager`, consumed here as the
`spotify-playlist-manager` flake input — `flake.nix:217-221`).

**Long-term driver:** every future custom Caelestia UI (dashboard tabs, bar
widgets, player/sound bars, panels) must be testable and cleanly verified
working live — without ad-hoc `/tmp` scripts and repeated full rebuilds.

## 2. Evidence from the existing development loop

Session `ses_d5ff74808ffe9wFVqKDqNkUhU2` ("Caelestia playlist-manager
integration", `/home/seanc/Projects/spotify-playlist-manager`, 2026-12-22 23:14
→ 2026-12-24 00:29) shows how the Spotify tab was built and verified:

- 1,015 messages, 1,586 tool calls — 1,093 `shell`, 370 `edit`, 68 `read`, 25
  `write`. Most-edited files: `ui.py` (58), `mpris.py` (35),
  `caelestia/spotify/Backend.qml` (25), `docs/desktop-client.md` (21),
  `nix/home-manager.nix` (19), `caelestia/spotify/{PlayerBar,SoundBar,Sidebar}.qml`.
- Shell-command matches across the session (approx.): `qml` (243),
  `soloist ctl` (45), `spotify ui` (34), `grim` (32), `hyprctl` (25),
  `nixos-rebuild` (17), `systemctl --user restart spotify*` (11),
  `systemctl --user restart caelestia` (9).
- The loop that emerged:
  1. Edit QML assets in `~/Projects/spotify-playlist-manager/caelestia/`.
  2. Commit/push upstream → bump `spotify-playlist-manager` in `flake.lock` →
     rebuild nixos-config (`nixos-rebuild`, because the shell package is patched
     at build time via `overrideAttrs`, `modules/home/caelestia/config.nix:26`)
     → restart `caelestia.service` (and the Spotify services).
  3. Open the dashboard and click the Spotify tab using an ad-hoc script
     `/tmp/opencode/click_abs.py` (wlrctl pointer move/click, coordinates
     hardcoded from `hyprctl monitors`).
  4. `grim /tmp/opencode/ui.png` → PIL crop/resize in a throwaway Python
     snippet → view the image.
  5. Grep `journalctl --user -u caelestia` for QML errors (`TypeError`,
     `ReferenceError`, `Cannot assign`, `is not a type`, `Binding loop`) and
     SPM logs / `soloist ctl` / `busctl` MPRIS metadata / `spotify ui ...`.
  6. Click more buttons, re-screenshot, repeat.

Also observed in the session and reusable:

- **Isolated Quickshell harnesses** — `/tmp/opencode/qs-probe/shell.qml` and
  `/tmp/opencode/qs-test/shell.qml` run with `quickshell -p <dir>` (store path
  `/nix/store/6hwxy…-quickshell-0.3.2/bin/quickshell`). `qs-test` symlinks the
  installed shell's `modules/components/services/utils` and instantiates the
  component under test with fake properties; `qs-probe` exercises a JS helper
  against live MPRIS. Great for unit-testing QML without touching the live shell.
- **Upstream shell checkout** — `/tmp/opencode/caelestia-shell/` (caelestia shell
  sources). Its `shell.qml` has `settings.watchFiles: true`; the nixpkgs-packaged
  shell has `settings.watchFiles: false` (`shell.qml:19`), i.e. no live reload.
- **Crash debugging** — Qt 6.12.0 HTTP/2 segfaults (`QHttp2ProtocolHandler`) when
  remote artwork URLs are loaded; fixed by caching art as `file://`. Crash
  evidence via `journalctl --user -u caelestia`, `coredumpctl`,
  `~/.cache/quickshell/crashes/`. See the 2026-12-23 `GOTCHAS.md` entries.
- **Tool availability** — `grim`, `slurp`, `hyprctl` are on system PATH;
  `wlrctl` was used directly from `/nix/store/w4j1j…-wlrctl-0.2.2/bin/wlrctl`;
  `PIL` is *not* available in system `python3`; `wtype`/`tesseract` are absent.
  The MCP server must bring its own explicit deps (packages passed in `mcp.nix`).

Pain points the new tooling removes: nix rebuild per QML edit; coordinate
clicking via `/tmp` scripts; manual screenshot crops; no direct way to open the
dashboard *on the Spotify tab* (`ScreenState.dashboardTab` is a plain int,
`components/ScreenState.qml:16`, reset per shell start); no state assertions
apart from reading logs; no reusable "verify live" pass.

## 3. What exists today (verified in this repo/host)

**Module** — `modules/home/caelestia/`

- Generates `~/.config/caelestia/{shell,config,cli}.json` from typed options
  (`options.nix`, `ui.nix`, `theme.nix`, `icons.nix`, `notifications.nix`,
  `apps.nix`, `spotify.nix`) via `settings.nix` + `config.nix`.
- Runs `caelestia-shell` as `caelestia.service` (systemd user; `PartOf=
  hyprland-session.target`; `X-Restart-Triggers` on JSON changes).
- Enabled for Hyprland hosts in `modules/nixos/profiles/system/config.nix:98`
  (desktop/laptop — not server/wsl). `caelestia.spotify.enable = true` on
  desktop (`configurations/nixos/desktop/default.nix:1368`).
- Shell patching already exists: `spotify.nix` sets `spotify.assets` to
  `…/share/spotify-playlist-manager/caelestia` (`modules/home/caelestia/spotify.nix:12`),
  and `config.nix:26` uses `overrideAttrs` + `patch_shell.py` to add the
  **Spotify** dashboard tab after **Media** (before **Performance**).

**Control surfaces**

| Surface | Detail |
|---|---|
| `caelestia` CLI (1.1.3) | `shell` (`-s` ipc show, `-l` log, `-r`, `-k`, message), `toggle`, `scheme`, `screenshot`, `record`, `clipboard`, `emoji`, `wallpaper`, `resizer`, `install`, `update` |
| Quickshell IPC (`caelestia-shell ipc show/call`; shell 2.5.0) | 13 targets — `drawers` (`toggle/isOpen/list`), `nexus`, `toaster`, `lock`, `picker`, `audio` (`cycleOutput`), `brightness`, `hypr`, `wallpaper`, `mpris`, `notifs`, `gameMode`, `idleInhibitor` |
| Drawers | `bar`, `osd`, `session`, `launcher`, `dashboard`, `utilities`, `sidebar`; `ScreenState.dashboardTab` (`components/ScreenState.qml:16`), `Modules/dashboard/Tabs.qml` binds `TabBar.currentIndex` to it |
| Config | `~/.config/caelestia/{shell,config,cli}.json` are **read-only store symlinks**; `templates/`, rendered `theme/` |
| State | `~/.local/state/caelestia/{scheme.json, wallpaper/{path.txt,thumbnail.jpg}, notifs.json, apps.sqlite, sequences.txt, theme/, lyrics/}` |
| Shell QML services | `Audio`, `Brightness`, `Colours`, `GameMode`, `Hypr`, `IdleInhibitor`, `Nmcli`, `NotifData`, `Notifs`, `Players`, `Recorder`, `Screens`, `ShellState`, `Time`, `VPN`, `Wallpapers`, `Weather` |
| Introspection hooks | `ShellState.forActive()` → screen state; `componentsFor(screen).find/findChildren`; `CUtils.findChild(ren)`. Only 17 `objectName:` uses ship today. |
| Hyprland | `hyprctl` 0.57.2 works (`clients/workspaces/monitors/activewindow -j`); global shortcuts `caelestia:launcher|showall|sidebar|dashboard|session|lock` bound at `modules/nixos/profiles/system/config.nix:68-72` |

**Spotify tab assets** (`~/Projects/spotify-playlist-manager/caelestia/`)

- `Spotify.qml` (root `Item`, `Backend {}`), `spotify/Backend.qml` (command
  injected from `"@SPOTIFY_UI@"`), `PlayerBar.qml`, `SoundBar.qml`,
  `Sidebar.qml`, `TrackList.qml`, `RatingBar.qml`, `RatingsList.qml`.
- `patch_shell.py <dashboard-dir> <backend-command>` — guarded string patch of
  `Content.qml` + backend command injection; exits non-zero if anchors missing.
- Backend JSON surface: `spotify-playlist-manager ui …` (`playlists`, `playlist`,
  `search`, `play`, `play-playlist`, `volume`, `shuffle`, `rate`, `rate-current`,
  `ratings`, `remove-rating`, `sync`, `now`, `artwork`) — the single source of
  truth for what the tab renders.

**MCP conventions in this repo**

- Module-owned servers register via `my.programs.opencode.mcp.<name>` (see
  `modules/home/goals/config.nix:17`, `modules/home/modpack/config.nix:18`);
  rendered to opencode.json by `modules/home/opencode/config.nix:334-343`.
- Stdlib-only Python JSON-RPC stdio servers (no SDK) are the in-repo pattern.
- Hard-won rules in `modules/home/opencode/skills/mcp-server-management.md`:
  absolute store paths (opencode service PATH has no `nix`/`npx`), `environment`
  key, pure stdout JSON-RPC, verify with a real handshake.
- Shared cross-editor registries: `programs.mcp.enable` (Home Manager) and
  `mcp-servers.settings.servers` (mcp-servers-nix) in
  `modules/nixos/homeManager/config.nix:75-...` — optional mirror targets.

## 4. Architecture

### Files

```
modules/home/caelestia/
  mcp.nix                     # my.programs.caelestia.mcp.* options + opencode wiring
  shell-patches.nix           # compose Spotify tab patch + automation patch (single overrideAttrs)
  mcp/
    server.py                 # MCP stdio JSON-RPC loop, tool registry, error shaping
    runtime.py                # path/env resolution, absolute subprocess helper
    ipc.py                    # `ipc show` parser + typed IPC calls
    cli.py                    # caelestia CLI wrappers
    state.py                  # state/config readers (read-only)
    config_index.py           # shell.json path ↔ my.programs.caelestia.* lookup
    hyprland.py               # hyprctl queries (+ gated dispatch)
    ui/
      screenshot.py           # grim full/region/monitor, inline image + saved path
      input.py                # wlrctl pointer move/click, optionally wtype keys
      snapshot.py             # composite "observe live" pass
    dev/
      overlay.py              # build writable shell overlay from installed tree + repo assets
      shell.py                # start/stop dev shell, log capture, readiness
      probe.py                # isolated `quickshell -p` harness runner
    safety.py                 # gates + tool annotations
    tools/                    # tool schemas/handlers grouped by domain
  assets/automation/          # Phase 2 shell patch
    Automation.qml            # IpcHandler target "automation"
    patch_shell.py            # idempotent injection, fails loudly on version drift
```

Wiring (`mcp.nix`), mirroring goals/modpack but with explicit binary args:

```nix
my.programs.opencode.mcp.caelestia = lib.mkIf (cfg.enable && cfg.mcp.enable) {
  enabled = true;
  type = "local";
  command = [
    "${pkgs.python3}/bin/python3" "${./mcp/server.py}"
    "--shell" "${cfg.package}/bin/caelestia-shell"
    "--cli" "${cfg.cli.package}/bin/caelestia"
    "--hyprctl" "${pkgs.hyprland}/bin/hyprctl"
    "--grim" "${pkgs.grim}/bin/grim"
    "--wlrctl" "${pkgs.wlrctl}/bin/wlrctl"
    "--quickshell" "${pkgs.quickshell}/bin/quickshell"
    "--spotify-ui" "${cfg.spotify.command}"
    "--config-dir" "${config.xdg.configHome}/caelestia"
    "--state-dir" "${config.xdg.stateHome}/caelestia"
    "--options-index" "${optionsIndexJson}"
  ] ++ lib.optionals cfg.mcp.allowInput [ "--allow-input" ] ...;
  timeout = 120000;
};
```

- **Python stdlib only**; images: `grim` writes PNG (crops via `grim -g`),
  server returns saved path *and* MCP `image` content (base64).
- **Runtime env resolution** (`runtime.py`): ensure `XDG_RUNTIME_DIR`; resolve
  `HYPRLAND_INSTANCE_SIGNATURE` from `/run/user/$UID/hypr` if the opencode
  service env lacks it. Never rely on `$PATH`.
- **Patch composition**: extract `shell-patches.nix` so the Spotify tab patch
  and the automation patch are applied in one `overrideAttrs` (avoid two
  independent overrideAttrs chains).

## 5. Tool catalog

### 5.1 Live UI observation & verification (first-class — Phase 1)

Replaces the `/tmp/opencode/click_abs.py` + `grim` + PIL crop + journal grep loop.

| Tool | Behaviour |
|---|---|
| `ui_monitors` | monitor names/geometry/focus/scale from `hyprctl monitors -j` (basis for safe coordinates) |
| `ui_screenshot` | `grim` full / monitor / `-g x,y WxH` crop; saves PNG under cache and returns path + inline image; optional `wait` seconds |
| `ui_click` | `wlrctl pointer move/click` (left/right/middle, double) at absolute or monitor-relative coords; verifies `hyprctl cursorpos`; `destructiveHint` |
| `ui_type` / `ui_key` | optional text/key input via `wtype` (for launcher/search testing) |
| `ui_wait_for` | poll until condition (IPC value, plugin state, journal regex, file exists/mtime, service active) or timeout; returns matched snapshot |
| `shell_logs` | journal tail for `caelestia` with QML error filtering (`TypeError`, `ReferenceError`, `Cannot assign`, `is not a type`, `Binding loop`, `Unable to assign`, `No such file`) + crash detection (`coredumpctl`, `~/.cache/quickshell/crashes/`) |
| `shell_restart` | `systemctl --user restart caelestia` → wait active + IPC responding → return status + error excerpt |
| `ui_snapshot` | **composite verify-live pass**: optional open dashboard/tab → wait → screenshot crop → IPC/automation/plugin state → journal errors since start → service/crash status; structured JSON + image. One call replaces the manual 10-command loop. |

### 5.1b Headless / pointer-isolated test modes (feasibility findings)

Verified on this host (2026-12-24):

- **Pointer-free programmatic tests (default)** — the automation patch sets
  `screenState.dashboard`/`dashboardTab` and invokes plugin/control handlers
  in-process; `grim` captures pixels without moving the pointer; QML probes call
  component functions with fake properties. Most live checks need **no cursor
  input at all**.
- **Offscreen component probes** — `QT_QPA_PLATFORM=offscreen quickshell -p <dir>`
  loads the config, runs timers/logs, and a hidden/offscreen `Window` +
  `Item.grabToImage()` writes a PNG. `Quickshell.screens` reports 1 synthetic
  screen. Wayland session services (layer-shell windows, MPRIS/Hyprland
  integration, `WlrLayershell`) do not work offscreen → use for single
  components/logic with mocked backends (e.g. `SoundBar`, `PlayerBar`,
  `Spotify.qml` with a fake `Backend`), not the full shell.
- **QtTest QML** — the `QtTest` module exists (qtdeclarative 6.12.0 QML path) and
  imports under Quickshell; however instantiating `TestCase` under `ShellRoot`
  made the probe exit immediately in a raw run. Either validate a
  `qmltestrunner` harness or stick to automation/registry calls for in-process
  actions.
- **Isolated real-pointer tests** — a **nested Hyprland** or headless
  sway/weston compositor with its own `WAYLAND_DISPLAY` and
  `HYPRLAND_INSTANCE_SIGNATURE`: `wlrctl`/`ydotool` input then goes to that
  compositor's virtual pointer (Hyprland 0.57 implements
  `zwlr_virtual_pointer_manager_v1` and `hyprctl output create headless`), leaving
  the user's pointer untouched. Caveat: a nested Hyprland still opens a nested
  window in the user's session; a pure headless Hyprland requires a DRM render
  node/allocator (aquamarine `Backend.cpp`), so prefer nested Hyprland or a
  headless sway/weston compositor as an MCP dependency (Phase 3 spike). User
  session services (D-Bus/MPRIS/Soloist) remain available to the dev shell so
  integration checks stay meaningful.
- `dev_start` should default to pointer-free verification; expose
  `--isolated` mode (own compositor) for click/key tests, and only fall back to
  real-session `wlrctl` clicks when explicitly requested (user idle).

### 5.2 Dashboard, tabs & custom-UI plugins (Phase 2)

Depends on `Automation.qml` (section 6) and the plugin convention for custom UI.

| Tool | Behaviour |
|---|---|
| `dashboard_tabs` | ordered tab list (names) from the shell's live `Content.qml` state |
| `dashboard_open` / `dashboard_close` | set `screenState.dashboard` via automation (precise; no click) |
| `dashboard_select_tab` | accepts name (e.g. `"spotify"`, declared by the patched tab entry) or index; sets `screenState.dashboardTab` |
| `ui_plugins_list` | registered custom-UI plugins (id, title, state schema keys) |
| `ui_plugin_state` | JSON state snapshot of a plugin (Spotify tab: loading flags, `errorMessage`, `infoMessage`, `selectedPlaylistId`, `playlistTrackCount`, `viewMode`, `shuffleMode`, counts, current track/rating) — assertions without pixels |
| `ui_plugin_action` | invoke a plugin action (e.g. spotify `refresh`, `selectPlaylist`, `play`, `rate`, `setVolume`, `setShuffle`) |
| `ui_controls_list` / `ui_control_invoke` | Phase 4 curated registry of buttons/toggles (utilities cards, quick toggles, sidebar, nexus nav, bar widgets) |

So every new custom tab/widget registers once (`Automation.register("id", { state, actions })`)
and immediately gets MCP state/action access + snapshot verification.

### 5.3 Live dev-shell overlay (Phase 3 — removes the rebuild per QML edit)

Current loop cost: edit QML → push upstream → bump flake lock → `nixos-rebuild`
→ restart service → verify. The overlay removes the first four steps for
iteration.

- `dev_overlay_sync` — build a writable overlay under
  `~/.cache/caelestia-dev/shell`: copy (or symlink) the installed shell tree,
  apply `patch_shell.py` with the checkout's `caelestia/` assets + `spotify`
  command, **symlink** `Spotify.qml` and `spotify/*` to
  `~/Projects/spotify-playlist-manager/caelestia/`, set
  `settings.watchFiles: true` in `shell.qml`, optionally patch
  `Automation.qml` in too. Returns what differs from the installed package.
- `dev_start` — stop `caelestia.service` (record it), launch the overlay via
  the quickshell/caelestia-shell wrapper with captured stdout/stderr + log
  file; wait for IPC/readiness. `dev_stop` kills the dev instance and restarts
  `caelestia.service`, waiting for active; also runs on error paths.
- `dev_status` / `dev_logs` — pid, ready state, reload count, log path;
  filtered error tail. `dev_reload` — touch QML / restart the dev instance.
  (Quickshell hot-reloads watched QML; verify reload, otherwise restart.)
- `dev_diff_installed` — diff repo assets vs installed package assets: catches
  the "is the running shell the new build?" confusion that caused repeated
  `/nix/store/...` greps this session.
- `dev_promote` — report only: `git status` of the agent repo, the flake-input
  bump command (`nix flake update spotify-playlist-manager`), and the rebuild
  command; never auto-commits.
- **QML probe harness** — `qml_probe`: write/accept a QML snippet and run
  `quickshell -p <tempdir>` (like `/tmp/opencode/qs-probe`, `/tmp/opencode/qs-test`),
  optionally symlinking `modules/components/services/utils` from the installed
  or overlay shell for `qs.*` imports; timeout, capture stdout/stderr (e.g.
  `console.log("PROBE …")`), return logs + exit status. Good for pure-logic
  checks (MPRIS track-id parsing, JSON parsing, SoundBar fake-backend test) and
  risky component instantiation (crash isolation).

Caveat: running two shells can stack bars/IPC; `dev_start` stops the service
first and restores it on `dev_stop`. Gate `allowDevShell` (stops user service).

### 5.4 Introspection, config & state (Phase 0–1)

| Tool | Behaviour |
|---|---|
| `caelestia_status` | service active?, shell instance PIDs, CLI/shell versions, IPC availability, config/state dirs, screens |
| `caelestia_ipc_list` / `caelestia_ipc_call` | parsed `ipc show` targets/functions/signatures; validated generic IPC call with arg coercion |
| `caelestia_config_read` | read `shell.json`/`config.json`/`cli.json` or a JSON pointer; report store source (read-only symlink) |
| `caelestia_config_list` / `caelestia_config_explain` | option tree, current vs unset; JSON path → `my.programs.caelestia.*` description/type/default/file (from generated option index) |
| `caelestia_config_suggest` | `{path: value}` → exact Nix snippet (typed option vs `settings`/`libSettings`) + note that rebuild + service restart are required |
| `caelestia_templates_status` | declared templates vs rendered `~/.local/state/caelestia/theme/*`, enabled theme targets |
| `theme_state` / `wallpaper_state` / `apps_recent` | scheme.json + palette, wallpaper path/thumbnail, launcher app db |
| `caelestia_diagnostics` | combined snapshot (status + errors + config + hypr) |

Config tools are **read/explain/suggest only**: the JSON files are store
symlinks and `settings.watchFiles: false` (`shell.qml:19`), so changes go
through the repo + rebuild + `shell_restart`.

### 5.5 Shell services & Hyprland

| Domain | Tools | Source |
|---|---|---|
| Audio | `audio_status`, `audio_set_volume`, `audio_mute`, `audio_set_default_sink`, `audio_cycle_output` | IPC `cycleOutput` first; rest via automation (Audio singleton) |
| Brightness | `brightness_get/get_for/set/set_for`, monitors | existing IPC |
| Wallpaper / scheme | `wallpaper_get/list/set/random`, `wallpaper_preview_scheme`, `scheme_list/get/set`, `palette_get` | IPC + CLI + state |
| Notifications | `notifs_dnd_*`, `notifs_clear`, `notifs_list`, `notify` (toaster) | IPC; list/send via automation |
| Media / MPRIS | `mpris_list/active/play/pause/playPause/next/previous/stop`, player metadata | IPC + automation |
| Gaming / idle | `game_mode_*`, `idle_inhibitor_*` | existing IPC |
| Network / VPN / BT | `network_status`, `wifi_list/toggle`, `vpn_status/toggle`, `bluetooth_*` | `Nmcli`, `VPN`, `Bluetooth` via automation; connect gated |
| Weather / screens | `weather_get`, `screens_list` | automation |
| Recording / screenshot CLI | `recorder_*`, `caelestia screenshot/record` wrappers | CLI |
| Hyprland | `hypr_state` (active window, workspaces, monitors, clients); `hypr_dispatch` gated | `hyprctl` |

## 6. Shell `Automation.qml` patch & plugin convention (Phase 2)

Follows the Spotify tab patch pattern but adds one standalone singleton.

- `assets/automation/Automation.qml` — `pragma Singleton` + `IpcHandler {
  target: "automation" }` returning JSON strings (Quickshell IPC only handles
  simple types; the shell's own `list()` handlers return strings).
- Injection: copy QML under `share/caelestia-shell/modules/automation/`, add
  `import "modules/automation"` + `Automation {}` to `shell.qml`; optionally
  patch a few `Content.qml`/component lines for tab-name registration.
- API surface (all JSON-string returns):
  - `uiState()` — per-screen drawer booleans, `dashboardTab`, focused screen;
  - `tabs()` / `selectTab(nameOrIndex)` — tab names come from a small patch in
    `modules/dashboard/Content.qml` passing the tab list to `Automation` (tab
    entries carry a stable id/text; e.g. `dashboard`, `media`, `spotify`,
    `performance`, `weather`);
  - `services()` — audio sinks/sources/streams/volume/mute, brightness monitors,
    network/VPN/bluetooth status, players, weather, notifications, screens;
  - typed action functions delegating to the same singletons (`setVolume`,
    `setSink`, `toggleWifi`, `dnd`, `notifsClear`, `gameMode`, `idleInhibitor`,
    `setWallpaper`, `vpnToggle`, …);
  - `plugins()` / `pluginState(id)` / `pluginAction(id, name, argsJson)` —
    registry-backed (below).
- **Plugin registry convention** — `Automation.register(id, { title, state:
  () => ({...}), actions: { name: args => result } })`. Stored in a JS map;
  serialisation guards against cycles/undefined and returns
  `{ok, state}`/`{ok, result}` envelopes.
  - Initial consumer: the Spotify tab registers `id = "spotify"` from
    `Spotify.qml` (upstream repo change). State: `viewMode`, search query,
    loading flags, `errorMessage`/`infoMessage`, `selectedPlaylistId`,
    playlist/track/rating counts, shuffle mode/availability, current track id
    and rating, artwork cache hits. Actions: `refresh`, `selectPlaylist`,
    `selectMode`, `search`, `playTrack`, `playPlaylist`, `rateCurrent`,
    `setVolume`, `setShuffle`.
  - Future custom UI adopts the same 5-line registration; the MCP tools are
    generic.
- `patch_shell.py` uses guarded anchor replacement and **fails the build** if
  anchors are missing for the pinned shell version (prevents crash-looping
  `caelestia.service` after a shell upgrade).
- When `mcp.enable` is off or the patch isn't applied, server tools that need
  `automation` fail with a clear `"automation target unavailable"` message;
  Phase 1 tools still work.

## 7. Spotify tab live verification checklist (target flow)

What a "cleanly verified working live" pass should assert after a Spotify tab
change (grounded in the failures the session already hit):

1. `dashboard_open("spotify")` → `dashboard_select_tab("spotify")`;
   `uiState` shows `dashboardTab` = Spotify index and dashboard open.
2. `ui_plugin_state("spotify")`: loading flags false, `errorMessage` empty (or
   expected quota banner case), `playlists` non-empty or cache/error expected.
3. `ui_snapshot("spotify")` returns image + state + log scan; check no QML errors
   in `shell_logs` since the start timestamp (`TypeError`, `ReferenceError`,
   `Cannot assign to non-existent default property`, `is not a type`,
   `Binding loop`; installed `Spotify.qml` root must be `Item` — a past crash
   cause, `GOTCHAS.md`).
4. Artwork loads from local `file://` cache (no remote `https://i.scdn.co` in
   QML/image paths) — avoids the Qt 6.12.0 HTTP/2 SIGSEGV; verify referenced
   file exists.
5. Rating/now-playing state matches MPRIS metadata: current-track rating shown
   and highlighted (`Backend.trackIdFromMetadata` handles wrapped
   `QVariant(QDBusObjectPath, …)`), i.e. plugin state + screenshot.
6. Playback/rate/sound-bar/shuffle actions: drive via `ui_plugin_action`
   (e.g. `setVolume(0.45)` → `soloist ctl now` shows ~45%) or `ui_click` on
   the real sliders; assert plugin state/backend JSON changed.
7. No crash loop: `caelestia` stays active, `coredumpctl list` unchanged,
   `shell_logs` clean; then `ui_snapshot` one final time.
8. For proxy/UI-only checks that needn't touch live audio/API: run `qml_probe`
   isolated harness first (`SoundBar` fake backend pattern from `/tmp/opencode/qs-test`).

Before promotion: `dev_diff_installed` confirms the installed shell contains the
tested QML; then commit upstream, `nix flake update spotify-playlist-manager`,
rebuild, `shell_restart`, and re-run the snapshot to verify the packaged build
matches the dev result.

## 8. Safety & gates (proposed defaults)

| Gate | Default | Covers |
|---|---|---|
| `mcp.enable` | `true` when caelestia enabled (set on Hyprland hosts) | registers the MCP server |
| `mcp.allowInput` | `true` | `ui_click`, `ui_type`, `ui_key`, `ui_screenshot` (screen content + pointer control; mutating hint) |
| `mcp.allowDevShell` | `false` | `dev_start`/`dev_stop` (stops `caelestia.service` and runs the overlay) |
| `mcp.allowUnlock` | `false` | `lock_unlock` (lock security boundary) |
| `mcp.allowPower` | `false` | session logout/reboot/shutdown/hibernate |
| `mcp.allowLauncherExec` | `false` | running configured launcher actions / arbitrary exec |
| `mcp.allowHyprDispatch` | `false` | window/workspace/global-shortcut dispatch |
| `mcp.allowNetworkConnect` | `false` | Wi-Fi/VPN connect (credentials) |
| service mutation (audio/volume/scheme/wallpaper/notifs toasts/drawers)` | `true` | reversible user-space state |

Denied groups are omitted from `tools/list` (enforced via baked CLI flags +
`safety.py`), not merely erroring at call time. Every mutating tool carries MCP
annotations (`readOnlyHint`/`destructiveHint`). Screenshots saved under
`~/.cache/caelestia-mcp/shots/` (or runtime dir), never committed.

## 9. Phases (each independently mergeable)

1. **Phase 0 — skeleton + introspection**: `mcp.nix` options/gates/wiring, Python
   server JSON-RPC framing, `caelestia_status`, `caelestia_ipc_list/call`,
   `shell_logs`, `caelestia_diagnostics`; tests + real handshake smoke check.
2. **Phase 1 — live UI observation & existing surface** (no shell patch):
   `ui_monitors`, `ui_screenshot`, `ui_click`, `ui_wait_for`, `shell_restart`,
   `ui_snapshot`; config read/list/explain/suggest + generated options index;
   state/theme readers; existing IPC wrappers (drawers, toaster, picker, lock,
   media, wallpaper, brightness, gameMode, idleInhibitor, hypr, nexus);
   `mpris`, `scheme` CLI, `hypr_state`. Immediately useful for the Spotify loop.
3. **Phase 2 — Automation patch + custom-UI plugins**: `shell-patches.nix`
   composition, `Automation.qml` (`uiState`, tabs/select, services JSON/actions),
   `dashboard_open/select_tab`, plugin registry + Spotify registration upstream;
   MCP `dashboard_*`, `ui_plugin_*`; state-based assertions.
4. **Phase 3 — dev-shell overlay + QML probe**: `dev_overlay_sync`,
   `dev_start/stop/status/logs/reload`, `dev_diff_installed`, `dev_promote`,
   `qml_probe` (offscreen `QT_QPA_PLATFORM=offscreen` mode + optional isolated
   compositor mode: nested Hyprland or headless sway/weston with its own display);
   publish a short "dev a custom Caelestia tab" doc to
   `~/Projects/spotify-playlist-manager/docs/desktop-client.md` + this repo's
   `modules/home/caelestia/README.md` and skill.
5. **Phase 4 — generic control registry + breadth**: `ui_controls_list/invoke`
   (curated buttons/quick toggles/sidebar/nexus/bar widgets); full service
   coverage (network/VPN/BT/weather/screens); docs/meta/tests; optional
   cross-editor registration (`programs.mcp.servers` / `mcp-servers` for
   VSCode/Zed).

## 10. Validation

- `modules/home/caelestia/tests.nix` assertions: gates/defaults, MCP server
  entry present only when enabled, shell patch only when enabled, option index
  generated; `nix eval` for the desktop host's rendered
  `mcp.servers.caelestia` (and absent on server).
- Python unit tests: `ipc show` parse, arg coercion, JSON pointer, gate
  filtering, screenshot geometry, overlay path resolution.
- Real JSON-RPC handshake with the exact config command under the opencode
  service env (copy PATH from `/proc/<service-pid>/environ`; assert
  `tools/list` includes expected tools and excludes gated ones; assert
  `caelestia_status`, `ui_monitors`, `shell_logs` succeed).
- Live checks on desktop:
  - `ui_screenshot` returns image + path; `ui_click` on a harmless point
    verifies via `hyprctl cursorpos`; `shell_restart` leaves service active.
  - Phase 2: `ipc show` lists `automation`; `dashboard_open("spotify")` shows
    dashboardTab at Spotify; `ui_plugin_state("spotify")` returns live values.
  - Phase 3: edit a QML label in the repo, `dev_overlay_sync` + `dev_start`,
    screenshot shows the change without `nixos-rebuild`; `dev_stop` restores
    `caelestia.service` active, single shell process, no leftover bar; a `qml_probe`
    of `SoundBar` with fake backend logs `SETVOL` and exits cleanly.
  - Crash/error recovery: kill the dev shell mid-run, verify status reports it
    and `dev_start` recovers; verify no core dumps from automation patch.
- Use GOTCHAS knowledge; note `shell.qml:19` `watchFiles: false` in packaged
  shell and the QML crash-cascade debugging pattern (`journalctl --user -u
  caelestia`).
- Follow the MCP skill's PATH/cwd verification; never rely on banner output.

## 11. Open decisions

1. **Shell patch**: OK to add `Automation.qml` + tab-name patch to the shell
   package (same `overrideAttrs` mechanism as the Spotify tab)? Required for
   precise dashboard/tab selection, rich service state, plugin registry and
   `ui_plugin_*` assertions.
2. **Upstream plugin registration**: OK to add `Automation.register("spotify",
   …)` (and stable tab id) to `~/Projects/spotify-playlist-manager/caelestia/`?
   For future custom UI, the same convention is documented once.
3. **Dev overlay design**: run the dev shell from a writable copy of the
   *installed* shell tree with repo QML symlinked (recommended for fidelity; stops
   `caelestia.service` while active), or from the upstream shell checkout
   (`/tmp/opencode/caelestia-shell`)? Confirm `allowDevShell` default (proposal:
   `false`, enabled explicitly on desktop).
4. **Gate defaults**: confirm `allowInput = true` (screenshots/pointer input),
   and `allowUnlock`/`allowPower`/`allowLauncherExec`/`allowHyprDispatch`/
   `allowNetworkConnect` all `false`.
5. **Config policy**: read/explain/suggest only (configs are store symlinks;
   edits go through repo + rebuild + restart) — confirm, or should MCP trigger
   `nixos-rebuild`/flake-lock bumps?
6. **MCP clients**: opencode only (`my.programs.opencode.mcp.caelestia`) or also
   the shared registries for VSCode/Zed (`programs.mcp`/`mcp-servers`)?
7. **Coordinates/OCR**: no OCR (`tesseract` not installed); rely on plugin state
   + screenshots. OK, or add an optional OCR step?
8. **Isolated input mode**: which compositor to add for pointer-driven tests —
   nested Hyprland instance (starts inside your session, isolated
   `WAYLAND_DISPLAY`/`HYPRLAND_INSTANCE_SIGNATURE` + virtual pointer) or a
   headless sway/weston compositor (no visible window, needs GPU render node)?
   Default tests stay pointer-free/offscreen regardless.

## 12. References (grounding)

- Session evidence: opencode DB `~/.local/share/opencode/opencode.db`,
  `session_v2` id `ses_d5ff74808ffe9wFVqKDqNkUhU2` (directory
  `/home/seanc/Projects/spotify-playlist-manager`); helper harnesses at
  `/tmp/opencode/{click_abs.py,qs-probe,qs-test}`; upstream checkout at
  `/tmp/opencode/caelestia-shell`.
- Repo: `modules/home/caelestia/{config.nix:26,spotify.nix:12,options.nix,tests.nix,README.md}`,
  `modules/nixos/profiles/system/config.nix:68-72,98`,
  `modules/home/opencode/config.nix:334-343`,
  `modules/nixos/homeManager/config.nix:75`, `flake.nix:217-221`.
- Shell/CLI sources: `share/caelestia-shell/{shell.qml:19,modules/dashboard/Content.qml,modules/dashboard/Tabs.qml:27-35,components/ScreenState.qml:16,services/*.qml}`,
  `caelestia-cli` subcommands (`shell.py:print_ipc/message`).
- Agent repo: `~/Projects/spotify-playlist-manager/{caelestia/,docs/desktop-client.md,README.md}`.

