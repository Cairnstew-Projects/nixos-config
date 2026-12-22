# Helium — system defaults

Chrome Enterprise policies, extension installation and the managed bookmark
folder for the Helium browser. Companion to `modules/home/helium` (which
installs the browser and owns `enable` / `package` / `flags` /
`defaultBrowser` / the per-user profile seed).

**Why the split:** Helium only reads policies from `/etc/chromium/policies/…`
(verified with `strace`: it opens `managed/` and `recommended/` and never any
path under `$XDG_CONFIG_HOME`), so policy configuration has to be a NixOS
module. `/etc/chromium` is Chromium's own compiled-in policy directory, so
these files also apply to any other Chromium-family browser on the host.

## Dynamic browser chrome theme (Caelestia integration)

Helium’s toolbar/tab chrome follows Chromium’s `BrowserThemeColor` and
`BrowserColorScheme` managed policies. `modules/nixos/helium/theme.nix` installs
`helium-caelestia-policy`, a root helper that validates
`<rrggbb> <dark|light>` and atomically writes
`/etc/chromium/policies/managed/caelestia.json`, plus a NOPASSWD sudoers rule
for the desktop user that allows **only** that helper.

The home-side `helium-theme-sync` script (`modules/home/helium/theme.nix`)
reads Caelestia’s live `scheme.json` and invokes the helper on every activation
and Caelestia `postHooks` run. On hosts where Stylix’s Chromium target is also
enabled, Stylix writes `extra.json` with a static `BrowserThemeColor`;
`modules/nixos/stylix/config.nix` disables that target on workstation hosts so
the two managed policy files do not conflict.

## Options

| Option | Default | Description |
|--------|---------|-------------|
| `my.programs.helium.policies` | `{}` | Locked policies → `/etc/chromium/policies/managed/helium.json` |
| `my.programs.helium.recommendedPolicies` | `{}` | Overridable defaults → `…/recommended/helium.json` |
| `my.programs.helium.extensions` | `[]` | Chrome Web Store IDs force-installed via `ExtensionSettings` — **does not install in Helium**, see below |
| `my.programs.helium.pinnedExtensions` | `[]` | CRX packages (`id`/`version` passthru) force-installed from the Nix store — the channel that works |
| `my.programs.helium.homepage` | `null` | `HomepageLocation` + `HomepageIsNewTabPage = false` + `ShowHomeButton` (recommended) |
| `my.programs.helium.defaultSearch` | `null` | `duckduckgo`/`startpage`/`brave`/`kagi`/`google`/`ecosia`/`qwant` |
| `my.programs.helium.bookmarksBar` | `null` | `BookmarkBarEnabled` (recommended) |
| `my.programs.helium.bookmarks` | `[]` | Bookmarks pinned into a read-only `ManagedBookmarks` folder |
| `my.programs.helium.bookmarksFolder` | `"Managed bookmarks"` | Folder title (`toplevel_name`) for `bookmarks` |

## Usage

Both GUI hosts (desktop, laptop) inherit this block from
`my.profiles.workstation` (`modules/nixos/profiles/system/workstation.nix`) —
that profile is the single owner of the Helium defaults; a host only sets its
own `my.programs.helium` entry to override them.

```nix
my.programs.helium = {
  defaultSearch = "duckduckgo";
  bookmarksBar = false;
  policies."BrowserSignin" = 0;

  bookmarks = [
    { name = "NixOS"; url = "https://nixos.org/"; }
    {
      name = "Docs";
      children = [
        { name = "Nixpkgs"; url = "https://github.com/NixOS/nixpkgs"; }
        { name = "NixOS manual"; url = "https://nixos.org/manual/nixos/stable/"; }
      ];
    }
  ];
};
```

Every bookmark entry is either a URL leaf (`url`) or a folder (`children`) —
exactly one, asserted by `tests.nix`. Folders nest arbitrarily.

## Extensions: the Web Store channel is broken, pinned CRXs are not

Helium's extension updater requests the Web Store update manifest **without a
`prodversion`**, and the store answers `<updatecheck status="noupdate"/>` — so a
Web Store `force_installed` policy (`my.programs.helium.extensions`) silently
installs nothing, on fresh *and* existing profiles. Confirmed with
`--vmodule=*extension_downloader*=2` against Helium 0.22.7.1 / Chromium 158; the
same URL with `prodversion` added returns a real `codebase`.

Use {option}`my.programs.helium.pinnedExtensions` instead: a CRX pinned in the
store (`packages/onepassword-extension.nix`), force-installed through a generated
`/etc/chromium/policies/managed/extension-<id>-update.xml` manifest with a
`file://` `update_url`. Chromium accepts `file://` for force-installed
extensions, installs into `<profile>/Default/Extensions/<id>/<version>_0/`, and
**keeps the Web Store extension ID** — which is what allow-lists such as
1Password's native messaging host are keyed on. Bumping the pin (hash +
`version`) updates the extension on the next launch.

```nix
my.programs.helium.pinnedExtensions = [ self.packages.${system}.onepassword-extension ];
```

The workstation profile already does this for 1Password, so both GUI hosts get
it without a host-level entry.

## Two bookmark channels

Helium has exactly two ways to get bookmarks from Nix; pick by ownership:

| Channel | Option | Scope | Editable | Reaches an existing profile |
|---|---|---|---|---|
| Managed policy | `my.programs.helium.bookmarks` (here) | system (`/etc`, all users) | no — `"unmodifiable": "managed"` | **yes** |
| Profile seed | `my.programs.helium.initialBookmarks` (`modules/home/helium`) | one user | yes | no — fresh profiles only |

Use the policy channel for reference links that must always be there; use the
seed channel for the user's own starting set. Both accept the same shape
(`modules/nixos/helium/bookmarks.nix` renders both, and the home module imports
that file).

## Checking it took effect

- `helium://policy` in the browser lists loaded policies and their source
  (`Platform policy` = these files). `helium://version` shows the profile path.
- The loader runs early: a `RestoreOnStartup`/`RestoreOnStartupURLs` policy
  changed the tabs of a fresh profile in testing, so startup-time policies are
  picked up before navigation.
- Without the UI, drive the **unwrapped** binary (`…/opt/helium/helium`, see
  GOTCHAS on the wrapper's literal flag argument) with `--ozone-platform=headless
  --remote-debugging-port=…` and read the bookmark model from a throwaway
  unpacked extension (`chrome.bookmarks.getTree()`). Managed entries report
  `"unmodifiable": "managed"`; verified against Helium 0.22.7.1 / Chromium 158.
  For live automation the home module's
  `my.programs.helium.remoteDebugging.enable` adds the port to every launch and
  registers the `helium` MCP server; see `modules/home/helium/README.md`.

## What is *not* configurable here

- **Helium's own UI settings** (`helium.browser.layout` = 0 classic / 1 compact
  / 2 vertical / 3 dynamic, `zen_mode`, `ui_density`, `centered_location_bar`, …) are normal
  profile prefs, not policies. Helium does not read
  `/etc/chromium/initial_preferences` (verified with `strace`), so they cannot be
  seeded system-wide — the home module's `initialPrefs` writes them straight into
  a fresh profile instead, once.
- **Password manager** is patched out upstream
  (`patches/helium/core/disable-password-manager.patch`); use the 1Password
  extension.
- **`URLBlocklist`** was not enforced in a DevTools-driven test — don't rely on
  it without checking in the UI.
