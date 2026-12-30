---
name: helium-browser
description: "Use when inspecting, digesting or driving the live Helium browser — listing every open window/tab, summarising what is on screen, navigating, clicking, or opening new pages through the chrome-devtools MCP tools."
---

# Helium browser automation (CDP MCP)

> Skill for viewing and controlling the running Helium browser via the
> `chrome-devtools-mcp` server registered as `helium`.

## Availability

The `helium` MCP server is registered only when
`my.programs.helium.remoteDebugging.enable = true` (the workstation profile sets
it). It needs Helium to have been **started with the CDP flag**: the flag is
baked into the wrapper, so restart Helium after enabling it. The server wrapper
(`helium-cdp-mcp`) uses the fixed `remoteDebugging.port` (default `9222`); if
`port = 0` it falls back to the ephemeral port in
`~/.config/net.imput.helium/DevToolsActivePort` — avoid `0` for normal browsing
because it sets `navigator.webdriver=true` and breaks Cloudflare challenges.

If the tools are missing, the browser is either running from before the flag was
enabled or `my.programs.helium.remoteDebugging.enable` is off. Restart Helium and
reload the opencode session (the MCP process connects to the port at startup).

## Tools

opencode prefixes MCP tool names with the server: `helium_list_pages`,
`helium_take_snapshot`, … (the underlying names below).

| Need | Tool |
|---|---|
| What is open (every page/window, incl. ones you did not create) | `list_pages` |
| Switch to a page / bring its window forward | `select_page` (`pageId`, `bringToFront`) |
| Digest a page (preferred over screenshots) | `take_snapshot` (accessibility tree) |
| Screenshot (visual check) | `take_screenshot` |
| Console / network | `list_console_messages`, `list_network_requests`, `get_network_request` |
| Navigate | `navigate_page` (`url`, `back`, `forward`, `reload`) |
| Act | `click`, `fill`, `fill_form`, `press_key`, `hover`, `select_option`, uploads, dialogs |
| Arbitrary JS (JSON-serialisable result) | `evaluate_script` (keep payloads/chunks ≤1 MB to avoid the MCP request timeout) |
| New tab | `new_page` — opens a **tab in the current window**; its default navigation timeout is 10 s and a timeout leaves no tab, so open `about:blank` first on slow links |
| Close | `close_page` (the last page cannot be closed) |
| Performance / audits | `performance_start_trace`/`performance_stop_trace`, `lighthouse_audit` |
| Watch the window over time | `screencast_start` (`browserWindow: true` needs Chromium 159+) |

## Digest workflow

When asked "what's open / what am I looking at":

1. `list_pages` — page ids, titles, URLs, and which is selected.
2. For each page that matters: `select_page` then `take_snapshot`; add
   `list_console_messages` when the question is about errors.
3. Report a compact table: page id, title, URL, a one-line summary of the
   accessibility tree (main heading/landmarks), and console error count. Do not
   dump whole snapshots unless asked.

`take_snapshot` is cheaper and more reliable than a screenshot and is the
default for understanding. Use screenshots only when layout/appearance matters.

## Windows vs tabs

- `list_pages` enumerates pages across **all windows** (verified against Helium
  0.23.1.1 / Chromium 159).
- `new_page` opens a tab in the **existing** window, not a new OS window.
- There is no MCP tool for OS-window creation, bounds or focus. For a genuine
  new window use either:
  - `Target.createTarget {newWindow: true}` over CDP on the same port
    (the fixed `remoteDebugging.port`, default `9222`), or
  - launch `helium --new-window <url>` through the Nix wrapper (no target for
    headless probes — the wrapper injects a stray argv entry, see GOTCHAS).
- Window geometry (move/resize/focus) is CDP-only:
  `Browser.getWindowForTarget`, `Browser.setWindowBounds`, `Target.activateTarget`.

## Safety and limits

- This is the **live, signed-in profile**: the MCP can read cookies/session
  content and act on real accounts. Prefer read-only inspection unless the user
  asked for an action, and confirm before destructive or purchase/account
  actions.
- The debugging port is unauthenticated on `127.0.0.1`; any local process can
  control the browser while Helium runs. Do not widen the port or expose it.
- `chrome://` WebUIs (settings, policy, NTP internals) are partially restricted
  over CDP; use the `helium://` pages in the UI when a tool returns nothing.
- DRM/Widevine pages may block screenshots or DOM capture; audio/video playback
  is not scriptable beyond normal page actions.
- The server is pinned to `chrome-devtools-mcp@1.16.0` in
  `helium-cdp-mcp`; do not float `@latest` — tool names/schemas change between
  versions.

## RUN LOG

### 2026-12-14 — `pageId` is not stable across a session; re-check it before every write
- Lesson: the table above presents `list_pages` ids as durable ("switch to a
  page"), but they are positional and shift whenever a tab closes or opens. In
  this session the ZeroGPT tab was closed between two probe batches; `pageId 10`
  silently became a signed-in Spotify playlist, and the in-page helper would have
  typed into whatever tab owned the id at that moment. The failure is silent: the
  evaluate succeeds against the wrong page.
- Fix: cheap and mandatory — re-run `list_pages` immediately before any
  `fill`/`click`/`evaluate_script` that types, submits or navigates, and assert
  the URL (`location.href`) inside the same call before acting. Never carry a
  `pageId` across tool calls that a user could have closed a tab between; open a
  known-blank tab for repeat automation rather than reusing whatever is open.

### 2026-12-14 — `remoteDebugging.port = 0` is not equivalent to a fixed port: it sets `navigator.webdriver=true`
- Lesson: the Availability section framed the ephemeral `DevToolsActivePort`
  port as the default and a fixed port as optional, but on Helium 0.23.1.1 /
  Chromium 159 `--remote-debugging-port=0` makes `navigator.webdriver=true`
  (verified on `about:blank` via CDP). Cloudflare Turnstile then reports
  "Automated Browser Detected" and claude.ai loops on "Verify you are human";
  fixed port `9222` leaves `navigator.webdriver=false` and passes the challenge.
  `DevToolsActivePort` is written only for port `0`; the wrapper uses a fixed
  port directly when nonzero. The earlier brunhild/IPv6
  `--host-resolver-rules` workaround was a red herring and was removed.
- Grounded in `modules/home/helium/options.nix:78`,
  `GOTCHAS.md:3347`, and
  `modules/nixos/profiles/system/workstation.nix:103`.

### 2026-12-27 — the helium tools exist in the catalog even when no Helium is running; ECONNREFUSED → use Playwright
- Lesson: the Availability section only covers "if the tools are missing".
  When the desktop is at the SDDM greeter (no graphical session, no Helium
  process), the `helium` tools are still listed and every call fails with
  `Could not connect to Chrome … ECONNREFUSED 127.0.0.1:9222`. Launching
  `helium` from the mosh shell fails with "Missing X server or $DISPLAY", and a
  leftover `~/.config/net.imput.helium/DevToolsActivePort` (dated days earlier)
  looks valid but is stale. Playwright's headless Chromium drove the same
  tailnet URL and reproduced the web flow, so a browser bug can still be
  debugged without Helium.
- Fix: before using the helium tools check `pgrep -af helium` and
  `$DISPLAY`/`$WAYLAND_DISPLAY`; don't trust an old `DevToolsActivePort`; when
  there is no graphical session, fall back to Playwright instead of retrying.

### 2026-12-29 — `new_page` nav timeout is 10s and leaves no page; open `about:blank` first on a slow link
- Lesson: `new_page({url})` defaults to a 10s navigation timeout. On a slow
  connection (this run: ~0.5 Mbps / 1–2s TTFB) it failed with `Navigation timeout
  of 10000 ms exceeded` and `list_pages` was unchanged — no tab was created, so
  the next tool call silently had no target. A single `evaluate_script` doing a
  10MB fetch also hit the MCP request timeout; a 1MB fetch returned fine.
- Fix: create the tab with `new_page({url: "about:blank"})` (no network), then
  drive it with small `evaluate_script` chunks (≤1MB) instead of one big fetch,
  and re-check `list_pages` after any failed `new_page` before acting.

### 2026-12-29 — `list_network_requests` is empty on a pre-existing tab; re-navigate via MCP to get the real error
- Lesson: on the repo tab that was already open before this session,
  `list_network_requests` returned "No requests found" and
  `list_console_messages` was empty even though `performance.getEntriesByType
  ("resource")` held 157 entries. A fresh `navigate_page` through the MCP on a
  new tab recorded the actual failure (`Failed to load resource:
  net::ERR_NETWORK_CHANGED`) and populated the request log.
- Fix: when diagnosing why an existing tab is stuck, don't trust an empty
  request/console list — either reproduce with `navigate_page` on a new tab or
  read `performance` entries, `document.readyState` and `document.body.innerText`
  via `evaluate_script`.
