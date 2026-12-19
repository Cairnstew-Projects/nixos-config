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
| `my.programs.poe2Filter.enable` | `false` | Install the app, launcher entry, and (optionally) autostart |
| `my.programs.poe2Filter.package` | `self.packages.<system>.poe2-filter` | Package to install |
| `my.programs.poe2Filter.autostart` | `true` | Start `poe2-filter --background` on graphical login |

## Usage Example

```nix
my.homeManager.extraConfig.my.programs.poe2Filter = {
  enable = true;   # autostart defaults to true
};
```

## Commands

| Command | Description |
|---------|-------------|
| `poe2-filter` | Open the tray app window (filters, Adaptive Filtering panel) |
| `poe2-filter --background` | Start the background checker without a window |

## Notes

- x86_64-linux only (AppImage). L0 assertion rejects enabling it elsewhere.
- The upstream self-updater cannot replace a Nix-store copy; it only notifies.
  Update by bumping `version` + `hash` in `packages/poe2-filter/default.nix`.
- Leave the app's own "Start at login" toggle off — Home Manager writes
  `~/.config/autostart/PoE2 Filter.desktop` (the same file auto-launch uses, so
  the app reports it as enabled) with the clean `bin/poe2-filter` path. The
  app's own entry would point into the extracted AppDir in `/nix/store`.
- If `autostart = false` the app still defaults `start_at_login` to true on its
  first run and will write its own entry; turn it off in the app's settings.
- The Adaptive engine is proprietary (upstream `src-tauri/adaptive/LICENSE`);
  the AppImage is unfree/binary-native-code. Cloud sync/PoE sign-in is optional
  and not required for Adaptive Filtering.
- Upstream: <https://github.com/mohamedmoheyeldin/poe2filters.com>
