# PoE2 Filter

Wraps the [poe2filters.com](https://poe2filters.com/) desktop app — the Tauri
tray app that installs Path of Exile 2 loot filters, keeps them updated, and
provides **Adaptive Filtering** (Beta): it reads the game's local
`logs/Client.txt`, follows character level, area and class, and writes one
adapted `.filter` file into the game's filter folder. You press Reload next to
the filter in *Options → Game → Item Filter*.

Runs natively on Linux alongside a Steam/Proton game — no Wine involvement.
On Linux the app auto-detects the Steam libraries from `libraryfolders.vdf`, the
game log (`steamapps/common/Path of Exile 2/logs/Client.txt`) and the Proton
filter folder (`steamapps/compatdata/2694490/pfx/drive_c/users/steamuser/Documents/My Games/Path of Exile 2`).
Its own settings/cache live in `~/.config/poe2-filter-updater/`.

## Options

| Option | Default | Description |
|--------|---------|-------------|
| `my.programs.poe2Filter.enable` | `false` | Install the app, launcher entry, and Hyprland session service |
| `my.programs.poe2Filter.package` | `self.packages.<system>.poe2-filter` | Package to install |
| `my.programs.poe2Filter.startWithHyprland` | `true` | Run `poe2-filter --background` via `hyprland-session.target` |

## Usage Example

```nix
my.homeManager.extraConfig.my.programs.poe2Filter = {
  enable = true;   # startWithHyprland defaults to true
};
```

## Commands

| Command | Description |
|---------|-------------|
| `poe2-filter` | Open the tray app window (filters, Adaptive Filtering panel) |
| `poe2-filter --background` | Run the background checker (what the unit runs) |
| `systemctl --user status poe2-filter.service` | Unit state / logs |
| `journalctl --user -u poe2-filter.service -f` | Follow the checker's output |

## Notes

- x86_64-linux only (AppImage). L0 assertion rejects enabling it elsewhere.
- **Startup is tied to the Hyprland session**, not XDG autostart: greetd starts
  Hyprland directly and only `hyprland-session.target` is started (by
  `core/config.nix`, which imports `WAYLAND_DISPLAY` into the user manager
  first), so `~/.config/autostart` entries are never processed on this desktop.
  `services.nix` declares `poe2-filter.service` with
  `wantedBy`/`partOf = [ "hyprland-session.target" ]` and
  `restartTriggers = [ cfg.package ]` (same shape as hypridle/waybar/pyprland).
- The app's own "Start when my computer starts" default is `true` and writes an
  autostart entry pointing at the extracted AppDir binary in `/nix/store`, which
  cannot run without the FHS wrapper. The activation script seeds
  `settings.json` with `start_at_login: false` when the file does not exist yet;
  keep that switch off in the app.
- The upstream self-updater cannot replace a Nix-store copy; it only notifies.
  Update by bumping `version` + `hash` in `packages/poe2-filter/default.nix`.
- The Adaptive engine is proprietary (upstream `src-tauri/adaptive/LICENSE`);
  the AppImage is unfree/binary-native-code. Cloud sync/PoE sign-in is optional
  and not required for Adaptive Filtering.
- Upstream: <https://github.com/mohamedmoheyeldin/poe2filters.com>
