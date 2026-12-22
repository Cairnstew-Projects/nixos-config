{ config, lib, pkgs, ... }:
let
  cfg = config.my.desktop.hyprland;
  inherit (lib) mkIf;

  decCfg = cfg.settings.decoration;
  opacityEnabled = decCfg.active_opacity != 1.0 || decCfg.inactive_opacity != 1.0;
  wpOverrides = cfg.appearance.overrides;

  monitors = config.my.monitors or [ ];

  mkBinaryCheck = name: path: ''
    if [ -x "${path}" ]; then
      echo "  PASS: ${name}"
    else
      echo "  FAIL: ${name} not at ${path}"
      FAILED=$((FAILED + 1))
    fi
  '';

  # Generate L0 assertions for per-class opacity overrides
  overrideAssertions = lib.imap1
    (i: o: {
      assertion = o.focused >= 0.0 && o.focused <= 1.0 && o.unfocused >= 0.0 && o.unfocused <= 1.0;
      message = lib.concatStrings [
        "my.desktop.hyprland.appearance.overrides[${toString i}]."
        (if o.focused < 0.0 || o.focused > 1.0 then
          "focused (${toString o.focused}) must be between 0.0 and 1.0."
        else
          "unfocused (${toString o.unfocused}) must be between 0.0 and 1.0.")
      ];
    })
    wpOverrides;

  btEnabled = config.my.system.bluetooth.enable or false;

  # Bare opacity windowrule detection: "opacity 0.93 0.80" without class/title target
  # is silently ignored by Hyprland. Use decoration:active_opacity/inactive_opacity instead.
  hasBareOpacityRule = lib.any
    (r:
      lib.hasPrefix "opacity " r && !lib.hasInfix ", " r
    )
    cfg.core.extraWindowRules;

  # Bare fullscreen windowrule detection: "fullscreen, class:^(...)$" instead of
  # "fullscreenstate 2, class:^(...)$". Hyprland 0.55+ requires a state value for fullscreen.
  hasBareFullscreenRule = lib.any
    (r:
      (lib.hasPrefix "fullscreen," r || lib.hasPrefix "fullscreen " r)
      && !lib.hasPrefix "fullscreenstate" r
    )
    cfg.core.extraWindowRules;

  # ── Theming (per-submodule theme.nix) ──────────────────────────────────
  # Each UI submodule owns `my.desktop.hyprland.<sub>.theme`; these assertions
  # check the palette resolved and that the generated artefact is non-empty, so
  # a broken generator fails evaluation instead of shipping an unthemed surface.
  hasPalette = t: t.palette ? background && t.palette ? accent;
  themeAssertions = [
    {
      assertion = hasPalette cfg.bar.theme;
      message = "hyprland bar theme: the resolved palette is missing background/accent.";
    }
    {
      assertion = !cfg.bar.enable || !cfg.bar.theme.enable || lib.hasInfix "window#waybar" cfg.bar.theme.style;
      message = "hyprland bar theme: the generated style.css has no window#waybar rule.";
    }
    {
      assertion = hasPalette cfg.notifications.theme;
      message = "hyprland notifications theme: the resolved palette is missing background/accent.";
    }
    {
      assertion = !cfg.notifications.enable || !cfg.notifications.theme.enable
        || lib.hasInfix "background-color=" cfg.notifications.theme.settings;
      message = "hyprland notifications theme: the generated mako config has no background-color.";
    }
    {
      assertion = hasPalette cfg.lockscreen.theme;
      message = "hyprland lockscreen theme: the resolved palette is missing background/accent.";
    }
    {
      assertion = !cfg.lockscreen.enable || !cfg.lockscreen.theme.enable
        || cfg.lockscreen.useCaelestia
        || (if cfg.lockscreen.useHyprlock
      then cfg.lockscreen.theme.hyprlockConfig != ""
      else cfg.lockscreen.theme.swaylockConfig != "");
      message = "hyprland lockscreen theme: the config for the selected locker is empty.";
    }
    {
      assertion = !cfg.appearance.enable || cfg.settings.decoration.shadow.color != null;
      message = "hyprland appearance: settings.decoration.shadow.color must not be null.";
    }
    {
      assertion = !cfg.utilities.enable || !cfg.utilities.theme.enable
        || lib.hasInfix "[Settings]" cfg.utilities.theme.settings;
      message = "hyprland utilities theme: the generated GTK settings.ini has no [Settings] section.";
    }
    {
      assertion = !cfg.displayManager.enable || cfg.displayManager.sddm.themeName != "";
      message = "hyprland display-manager: sddm.themeName must not be empty.";
    }
  ];

  mkBluetoothBinCheck = name: bin: lib.optionalString btEnabled ''
    if [ -x "${bin}" ]; then
      pass "${name} binary found"
    else
      fail "${name} not at ${bin}"
    fi
  '';
in
{
  # ── L0: Nix evaluation-time assertions ────────────────────────────────
  assertions = [
    {
      assertion = !cfg.enable || cfg.user != "";
      message = "my.desktop.hyprland.user must be set when hyprland is enabled.";
    }
    {
      assertion = !cfg.enable || !cfg.displayManager.enable
        || cfg.displayManager.greeter == "sddm"
        || config.services.greetd.enable or false;
      message = "greetd must be enabled when my.desktop.hyprland.displayManager is set to greetd.";
    }
    {
      assertion = !cfg.enable || !cfg.displayManager.enable
        || cfg.displayManager.greeter == "sddm"
        || (config.services.greetd.settings.default_session.command or "") != "";
      message = "greetd default_session.command must be set when displayManager is set to greetd.";
    }
    {
      assertion = !cfg.enable || !cfg.idle.enable || cfg.lockscreen.enable;
      message = "my.desktop.hyprland.lockscreen must be enabled for idle to lock the screen.";
    }
    {
      assertion = !cfg.enable || !cfg.idle.enable || !cfg.idle.nightWindow.enable
        || cfg.idle.nightWindow.start != cfg.idle.nightWindow.end;
      message = ''
        my.desktop.hyprland.idle.nightWindow.start and .end must differ: equal times
        make the window zero-length, so DPMS-off/suspend would never run at night.
      '';
    }
    # The standalone awww submodule was removed (recon M3) — it duplicated the
    # awww-daemon unit from ./wallpapers. awww is now configured exclusively via
    # wallpapers.backend = "awww"; the assertion that forbade enabling both is gone.
    {
      assertion = !cfg.enable || !opacityEnabled || (decCfg.active_opacity >= 0.0 && decCfg.active_opacity <= 1.0);
      message = "my.desktop.hyprland.settings.decoration.active_opacity (${toString decCfg.active_opacity}) must be between 0.0 and 1.0.";
    }
    {
      assertion = !cfg.enable || !opacityEnabled || (decCfg.inactive_opacity >= 0.0 && decCfg.inactive_opacity <= 1.0);
      message = "my.desktop.hyprland.settings.decoration.inactive_opacity (${toString decCfg.inactive_opacity}) must be between 0.0 and 1.0.";
    }
    {
      assertion = !cfg.enable || lib.all
        (a: (a.bezier == null) != (a.spring == null))
        cfg.settings.animations.entries;
      message = ''
        my.desktop.hyprland.settings.animations.entries: each entry needs exactly
        one of `bezier` or `spring` (Hyprland rejects an animation with neither).
      '';
    }
    {
      assertion = !cfg.enable || (cfg.settings.general.gaps_in >= 0 && cfg.settings.general.gaps_out >= 0);
      message = "my.desktop.hyprland.settings.general.gaps_in/gaps_out must be non-negative.";
    }
    {
      assertion = !cfg.enable || !btEnabled || config.services.blueman.enable or false;
      message = "services.blueman must be enabled when my.desktop.hyprland and my.system.bluetooth are both enabled.";
    }
    {
      assertion = !cfg.enable || !opacityEnabled || !hasBareOpacityRule;
      message = ''
        my.desktop.hyprland.core.extraWindowRules contains a bare 'opacity a b' rule
        without a class: or title: target. Such rules are silently ignored by Hyprland.
        Use settings.decoration.active_opacity and inactive_opacity for global window
        transparency, or add a class:^(ClassName)$ target for per-window overrides via
        appearance.overrides.
      '';
    }
    {
      assertion = !cfg.enable || !hasBareFullscreenRule;
      message = ''
        my.desktop.hyprland.core.extraWindowRules contains a bare 'fullscreen' rule.
        'fullscreen' and 'fullscreenstate' are NOT valid windowrule types in
        Hyprland 0.55+ — they are bind dispatchers, not window rules.
        Remove the rule entirely; the application's own fullscreen mechanism
        (e.g. gamescope -f) works natively with Hyprland.
      '';
    }
  ] ++ overrideAssertions ++ themeAssertions;

  # ── L1: Health check (manual trigger, also detectable by test-runner) ─
  systemd.services.hyprland-health-check = mkIf cfg.enable {
    description = "Health check for Hyprland compositor and desktop setup";

    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };

    script = ''
            set -euo pipefail
            PASSED=0
            FAILED=0
            TOTAL=0
            pass() { PASSED=$((PASSED + 1)); TOTAL=$((TOTAL + 1)); echo "  PASS: $*"; }
            fail() { FAILED=$((FAILED + 1)); TOTAL=$((TOTAL + 1)); echo "  FAIL: $*"; }
            warn() { echo "  WARN: $*"; }

            echo "=== Hyprland Health Check ==="
            echo ""

            # 1. Config file
            echo "--- [1/6] Config file ---"
            HYPR_CONF="/etc/xdg/hypr/hyprland.lua"
            if [ -f "$HYPR_CONF" ] && [ "$(stat -c%s "$HYPR_CONF")" -gt 100 ]; then
              pass "hyprland.lua exists ($(stat -c%s "$HYPR_CONF") bytes)"
            else
              fail "hyprland.lua missing or too small"
            fi

            # Opacity: verify decoration settings (not bare windowrule)
            if [ "${toString opacityEnabled}" = 1 ]; then
              if grep -q "active_opacity" "$HYPR_CONF" && grep -q "inactive_opacity" "$HYPR_CONF"; then
                pass "Opacity: decoration:active_opacity/inactive_opacity in config"
              else
                fail "Opacity: decoration:active_opacity/inactive_opacity missing from config"
              fi
            fi

            # 2. Core binaries
            echo "--- [2/6] Core binaries ---"
            for pair in \
              "Hyprland|${pkgs.hyprland}/bin/Hyprland" \
              "hyprctl|${pkgs.hyprland}/bin/hyprctl"; do
              name="''${pair%|*}"
              path="''${pair#*|}"
              if [ -x "$path" ]; then pass "$name"; else fail "$name"; fi
            done

            # 3. Submodule binaries
            echo "--- [3/6] Submodule binaries ---"
            ${lib.optionalString cfg.bar.enable (mkBinaryCheck "waybar" "${pkgs.waybar}/bin/waybar")}
            ${lib.optionalString cfg.launcher.enable (mkBinaryCheck "wofi" "${pkgs.wofi}/bin/wofi")}
            ${lib.optionalString cfg.notifications.enable (mkBinaryCheck "mako" "${pkgs.mako}/bin/mako")}
            ${lib.optionalString cfg.clipboard.enable (mkBinaryCheck "wl-copy" "${pkgs.wl-clipboard}/bin/wl-copy")}
            ${lib.optionalString cfg.screenshot.enable (mkBinaryCheck "grim" "${pkgs.grim}/bin/grim")}
            ${lib.optionalString cfg.screenshot.enable (mkBinaryCheck "slurp" "${pkgs.slurp}/bin/slurp")}
            ${lib.optionalString (cfg.lockscreen.enable && !cfg.lockscreen.useCaelestia && cfg.lockscreen.useHyprlock) (mkBinaryCheck "hyprlock" "${pkgs.hyprlock}/bin/hyprlock")}
            ${lib.optionalString (cfg.lockscreen.enable && !cfg.lockscreen.useCaelestia && !cfg.lockscreen.useHyprlock) (mkBinaryCheck "swaylock" "${pkgs.swaylock}/bin/swaylock")}
            ${lib.optionalString (cfg.wallpapers.enable && cfg.wallpapers.backend == "hyprpaper") (mkBinaryCheck "hyprpaper" "${pkgs.hyprpaper}/bin/hyprpaper")}
            ${lib.optionalString (cfg.wallpapers.enable && cfg.wallpapers.backend == "awww") (mkBinaryCheck "awww" "${pkgs.awww}/bin/awww")}
            ${lib.optionalString (cfg.wallpapers.enable && cfg.wallpapers.backend == "swaybg") (mkBinaryCheck "swaybg" "${pkgs.swaybg}/bin/swaybg")}
            ${lib.optionalString (cfg.wallpapers.enable && cfg.wallpapers.backend == "mpvpaper") (mkBinaryCheck "mpvpaper" "${pkgs.mpvpaper}/bin/mpvpaper")}
            ${lib.optionalString (cfg.wallpapers.enable && cfg.wallpapers.backend == "waypaper") (mkBinaryCheck "waypaper" "${pkgs.waypaper}/bin/waypaper")}
            # standalone cfg.awww.enable binary checks removed (recon M3) — awww
            # binaries are checked above via wallpapers.backend == "awww".

            # Bar config validation
            if [ "${toString cfg.bar.enable}" = 1 ]; then
              if [ -f "/etc/xdg/waybar/config" ]; then
                pass "waybar config file found"
                if python3 -c "import json; json.load(open('/etc/xdg/waybar/config'))" 2>/dev/null; then
                  pass "waybar config is valid JSON"
                  ETH=$(python3 -c "
      import json
      c = json.load(open(\"/etc/xdg/waybar/config\"))
      net = c.get(\"network\", {})
      ef = net.get(\"format-ethernet\", \"\")
      print(\"OK\" if ef.strip() else \"BAD\")
      " 2>/dev/null || echo "unknown")
                  if [ "$ETH" = "OK" ]; then
                    pass "waybar network.format-ethernet has meaningful content"
                  elif [ "$ETH" = "BAD" ]; then
                    fail "waybar network.format-ethernet is empty or whitespace — wired connections show nothing"
                  else
                    fail "could not check waybar network.format-ethernet"
                  fi
                  MODULES=$(python3 -c "
      import json
      c = json.load(open(\"/etc/xdg/waybar/config\"))
      mods = c.get(\"modules-left\", []) + c.get(\"modules-center\", []) + c.get(\"modules-right\", [])
      missing = [m for m in mods if m.startswith(\"custom/\") or m in c or \"/\" not in m]
      print(\"OK\" if not missing else \"MISSING: \" + \",\".join(missing))
      ")
                  if echo "$MODULES" | grep -q "^OK"; then
                    pass "waybar all module references have config entries"
                  else
                    fail "waybar modules missing config: $MODULES"
                  fi
                  # Regression guard: battery format args must be documented ones.
                  # An unknown arg (e.g. {timeToFull}) makes waybar throw in
                  # update() before the label renders, hiding the whole module.
                  BATTERY_ARGS=$(python3 -c "
      import json, re
      c = json.load(open(\"/etc/xdg/waybar/config\"))
      bat = c.get(\"battery\", {})
      allowed = {\"capacity\", \"power\", \"icon\", \"time\", \"timeTo\", \"cycles\", \"health\", \"H\", \"M\", \"m\"}
      found = set()
      for key, val in bat.items():
          if isinstance(val, str) and (\"format\" in key or \"tooltip\" in key):
              found.update(re.findall(r\"\{([a-zA-Z]+)\", val))
      bad = sorted(found - allowed)
      print(\"OK\" if not bad else \"BAD: \" + \",\".join(bad))
      " 2>/dev/null || echo "unknown")
                  if echo "$BATTERY_ARGS" | grep -q "^OK"; then
                    pass "waybar battery uses only documented format args"
                  elif [ "$BATTERY_ARGS" = "unknown" ]; then
                    fail "could not check waybar battery format args"
                  else
                    fail "waybar battery has invalid format args: $BATTERY_ARGS"
                  fi
                else
                  fail "waybar config is not valid JSON"
                fi
              else
                fail "waybar config file not found at /etc/xdg/waybar/config"
              fi
              if [ -f "/etc/xdg/waybar/style.css" ]; then
                pass "waybar style.css exists"
              else
                fail "waybar style.css not found"
              fi
            else
              pass "bar not enabled — skipping bar config checks"
            fi

            # 4. Hyprland process
            echo "--- [4/6] Process ---"
            if pgrep -u "${cfg.user}" Hyprland >/dev/null 2>&1; then
              pass "Hyprland process running (PID $(pgrep -u "${cfg.user}" Hyprland))"
            else
              warn "Hyprland not running (starts after login via greetd)"
            fi

            # 5. IPC + runtime checks
            echo "--- [5/6] IPC & runtime ---"
            RUNTIME_DIR="/run/user/$(id -u "${cfg.user}" 2>/dev/null || echo 1000)"
            INSTANCE_DIR=$(ls -d "$RUNTIME_DIR/hypr/"* 2>/dev/null || true)
            if [ -n "$INSTANCE_DIR" ] && [ -S "$INSTANCE_DIR/.socket.sock" ]; then
              pass "IPC socket at $INSTANCE_DIR"

              HCTL="${pkgs.hyprland}/bin/hyprctl"

              # Config errors
              ERRORS=$($HCTL configerrors 2>/dev/null || true)
              if [ -z "$ERRORS" ]; then
                pass "hyprctl configerrors: clean"
              else
                fail "hyprctl configerrors: $(echo "$ERRORS" | wc -l) error(s)"
                echo "  $ERRORS" | head -5
              fi

              # Monitor count
              MON_COUNT=$($HCTL monitors 2>/dev/null | grep -c "^Monitor" || true)
              if [ "$MON_COUNT" -eq ${builtins.toString (builtins.length monitors)} ]; then
                pass "Monitors: $MON_COUNT (matches config)"
              else
                warn "Monitors: $MON_COUNT runtime vs ${builtins.toString (builtins.length monitors)} in config"
              fi

              # Per-monitor details
              $HCTL monitors 2>/dev/null | grep "^Monitor" | while IFS= read -r line; do
                echo "    $line"
              done

              # Wallpaper daemon
              ${lib.optionalString (cfg.wallpapers.enable && cfg.wallpapers.backend == "swaybg") ''
              if pgrep -u "${cfg.user}" swaybg >/dev/null 2>&1; then
                pass "swaybg running"
              else
                warn "swaybg not running"
              fi
              ''}
              ${lib.optionalString (cfg.wallpapers.enable && cfg.wallpapers.backend == "hyprpaper") ''
              if pgrep -u "${cfg.user}" hyprpaper >/dev/null 2>&1; then
                pass "hyprpaper running"
              else
                warn "hyprpaper not running"
              fi
              ''}
              ${lib.optionalString (cfg.wallpapers.enable && cfg.wallpapers.backend == "awww") ''
              if pgrep -u "${cfg.user}" awww-daemon >/dev/null 2>&1; then
                pass "awww-daemon running"
              else
                warn "awww-daemon not running"
              fi
              ''}
              ${lib.optionalString (cfg.wallpapers.enable && cfg.wallpapers.backend == "mpvpaper") ''
              if pgrep -u "${cfg.user}" mpvpaper >/dev/null 2>&1; then
                pass "mpvpaper running"
              else
                warn "mpvpaper not running"
              fi
              ''}

              # Keybinds loaded
              BIND_COUNT=$($HCTL binds 2>/dev/null | grep -c "^bind " || true)
              if [ "$BIND_COUNT" -gt 0 ]; then
                pass "Keybinds: $BIND_COUNT loaded"
              else
                warn "No keybinds detected"
              fi

              # Opacity: runtime values via hyprctl
              if [ "${toString opacityEnabled}" = 1 ]; then
                ACTIVE_OPACITY=$($HCTL getoption decoration:active_opacity 2>/dev/null | head -1 | awk '{print $2}' || echo "unknown")
                INACTIVE_OPACITY=$($HCTL getoption decoration:inactive_opacity 2>/dev/null | head -1 | awk '{print $2}' || echo "unknown")
                if [ "$ACTIVE_OPACITY" = "${toString decCfg.active_opacity}" ]; then
                  pass "Opacity: decoration:active_opacity = $ACTIVE_OPACITY"
                else
                  fail "Opacity: decoration:active_opacity = $ACTIVE_OPACITY (expected ${toString decCfg.active_opacity})"
                fi
                if [ "$INACTIVE_OPACITY" = "${toString decCfg.inactive_opacity}" ]; then
                  pass "Opacity: decoration:inactive_opacity = $INACTIVE_OPACITY"
                else
                  fail "Opacity: decoration:inactive_opacity = $INACTIVE_OPACITY (expected ${toString decCfg.inactive_opacity})"
                fi
                # Window-level opacity via hyprctl clients -j
                CLIENTS_JSON=$($HCTL clients -j 2>/dev/null || echo "[]")
                OPACITY_COUNT=$(echo "$CLIENTS_JSON" | grep -c '"opacity"' || true)
                if [ "$OPACITY_COUNT" -gt 0 ]; then
                  pass "Opacity: $OPACITY_COUNT window(s) have opacity set"
                else
                  fail "Opacity: NO windows have opacity set (windowrule without target, or decoration settings not applying)"
                fi
              fi
            else
              warn "No Hyprland IPC socket — runtime checks require a running Hyprland session"
            fi

            # 6. Bluetooth
            ${lib.optionalString btEnabled ''
            echo "--- [6/6] Bluetooth ---"
            ${mkBluetoothBinCheck "blueman-applet" "${pkgs.blueman}/bin/blueman-applet"}
            ${mkBluetoothBinCheck "bluetoothctl" "${pkgs.bluez}/bin/bluetoothctl"}
            if grep -q 'hl.exec_cmd("blueman-applet")' "$HYPR_CONF" 2>/dev/null; then
              pass "hyprland.lua includes hl.exec_cmd blueman-applet"
            else
              fail "hyprland.lua missing hl.exec_cmd blueman-applet"
            fi
            if systemctl is-active bluetooth >/dev/null 2>&1; then
              pass "bluetooth service is active"
            else
              warn "bluetooth service not active (expected if no BT hardware)"
            fi
            if command -v blueman-applet >/dev/null 2>&1; then
              pass "blueman-applet in PATH"
            else
              warn "blueman-applet not in PATH (may need to login)"
            fi
            ''}

            echo ""
            echo "=== Result: $TOTAL total, $PASSED passed, $FAILED failed ==="
            [ "$FAILED" -eq 0 ] || exit 1
    '';
  };

  # ── L2: Smoke test (manual trigger) ───────────────────────────────────
  systemd.services.hyprland-smoke-test = mkIf cfg.enable {
    description = "Smoke test for Hyprland configuration and runtime";
    serviceConfig = {
      Type = "oneshot";
    };
    script = ''
            set -euo pipefail
            PASSED=0
            FAILED=0
            TOTAL=0
            pass() { PASSED=$((PASSED + 1)); TOTAL=$((TOTAL + 1)); echo "  PASS: $*"; }
            fail() { FAILED=$((FAILED + 1)); TOTAL=$((TOTAL + 1)); echo "  FAIL: $*"; }
            warn() { echo "  WARN: $*"; }

            echo "=== Hyprland Smoke Test ==="
            echo ""

            # ── 1. Config file ──
            echo "--- [1/9] Config ---"
            HYPR_CONF="/etc/xdg/hypr/hyprland.lua"
            if [ -f "$HYPR_CONF" ]; then
              SIZE=$(stat -c%s "$HYPR_CONF")
              if [ "$SIZE" -gt 100 ]; then
                pass "hyprland.lua is $SIZE bytes"
              else
                fail "hyprland.lua is only $SIZE bytes"
              fi
            else
              fail "hyprland.lua not found"
            fi

            # Opacity: verify decoration settings (not bare windowrule)
            if [ "${toString opacityEnabled}" = 1 ]; then
              if grep -q "active_opacity" "$HYPR_CONF" && grep -q "inactive_opacity" "$HYPR_CONF"; then
                pass "Opacity: decoration:active_opacity/inactive_opacity in config"
              else
                fail "Opacity: decoration:active_opacity/inactive_opacity missing from config"
              fi
            fi

            # ── 2. Required services/config ──
            echo "--- [2/9] Required config ---"
            if [ "${toString (cfg.displayManager.greeter == "greetd")}" = 1 ]; then
              GREETD_CMD="${config.services.greetd.settings.default_session.command or ""}"
              if echo "$GREETD_CMD" | grep -qi "Hyprland"; then
                pass "greetd launches Hyprland"
              else
                warn "greetd command may not reference Hyprland directly"
              fi
            else
              pass "using SDDM display manager"
            fi

            # ── 3. Core binaries ──
            echo "--- [3/9] Core binaries ---"
            for pair in \
              "Hyprland|${pkgs.hyprland}/bin/Hyprland" \
              "hyprctl|${pkgs.hyprland}/bin/hyprctl"; do
              name="''${pair%|*}"
              path="''${pair#*|}"
              if [ -x "$path" ]; then pass "$name"; else fail "$name"; fi
            done

            # ── 4. Submodule binaries ──
            echo "--- [4/9] Submodule binaries ---"
            ${lib.optionalString cfg.bar.enable (mkBinaryCheck "waybar" "${pkgs.waybar}/bin/waybar")}
            ${lib.optionalString cfg.launcher.enable (mkBinaryCheck "wofi" "${pkgs.wofi}/bin/wofi")}
            ${lib.optionalString cfg.notifications.enable (mkBinaryCheck "mako" "${pkgs.mako}/bin/mako")}
            ${lib.optionalString cfg.clipboard.enable (mkBinaryCheck "wl-copy" "${pkgs.wl-clipboard}/bin/wl-copy")}
            ${lib.optionalString cfg.screenshot.enable (mkBinaryCheck "grim" "${pkgs.grim}/bin/grim")}
            ${lib.optionalString cfg.screenshot.enable (mkBinaryCheck "slurp" "${pkgs.slurp}/bin/slurp")}
            ${lib.optionalString (cfg.lockscreen.enable && !cfg.lockscreen.useCaelestia && cfg.lockscreen.useHyprlock) (mkBinaryCheck "hyprlock" "${pkgs.hyprlock}/bin/hyprlock")}
            ${lib.optionalString (cfg.lockscreen.enable && !cfg.lockscreen.useCaelestia && !cfg.lockscreen.useHyprlock) (mkBinaryCheck "swaylock" "${pkgs.swaylock}/bin/swaylock")}
            ${lib.optionalString (cfg.wallpapers.enable && cfg.wallpapers.backend == "hyprpaper") (mkBinaryCheck "hyprpaper" "${pkgs.hyprpaper}/bin/hyprpaper")}
            ${lib.optionalString (cfg.wallpapers.enable && cfg.wallpapers.backend == "awww") (mkBinaryCheck "awww" "${pkgs.awww}/bin/awww")}
            ${lib.optionalString (cfg.wallpapers.enable && cfg.wallpapers.backend == "awww") (mkBinaryCheck "awww-daemon" "${pkgs.awww}/bin/awww-daemon")}
            ${lib.optionalString (cfg.wallpapers.enable && cfg.wallpapers.backend == "swaybg") (mkBinaryCheck "swaybg" "${pkgs.swaybg}/bin/swaybg")}
            ${lib.optionalString (cfg.wallpapers.enable && cfg.wallpapers.backend == "mpvpaper") (mkBinaryCheck "mpvpaper" "${pkgs.mpvpaper}/bin/mpvpaper")}
            ${lib.optionalString (cfg.wallpapers.enable && cfg.wallpapers.backend == "waypaper") (mkBinaryCheck "waypaper" "${pkgs.waypaper}/bin/waypaper")}
            # standalone cfg.awww.enable binary checks removed (recon M3) — awww
            # binaries are checked above via wallpapers.backend == "awww".

            # Bar config validation
            if [ "${toString cfg.bar.enable}" = 1 ]; then
              WAYBAR_CFG="/etc/xdg/waybar/config"
              if [ -f "$WAYBAR_CFG" ]; then
                pass "waybar config file found"
                if python3 -c "import json; json.load(open('$WAYBAR_CFG'))" 2>/dev/null; then
                  pass "waybar config is valid JSON"
                  ETH=$(python3 -c "
      import json
      c = json.load(open(\"$WAYBAR_CFG\"))
      net = c.get(\"network\", {})
      ef = net.get(\"format-ethernet\", \"\")
      print(\"OK\" if ef.strip() else \"BAD\")
      " 2>/dev/null || echo "unknown")
                  if [ "$ETH" = "OK" ]; then
                    pass "waybar network.format-ethernet has meaningful content"
                  elif [ "$ETH" = "BAD" ]; then
                    fail "waybar network.format-ethernet is empty or whitespace"
                  else
                    fail "could not check waybar network.format-ethernet"
                  fi
                  # Regression guard: battery format args must be documented
                  # ones — an unknown arg (e.g. {timeToFull}) hides the module.
                  BATTERY_ARGS=$(python3 -c "
      import json, re
      c = json.load(open(\"$WAYBAR_CFG\"))
      bat = c.get(\"battery\", {})
      allowed = {\"capacity\", \"power\", \"icon\", \"time\", \"timeTo\", \"cycles\", \"health\", \"H\", \"M\", \"m\"}
      found = set()
      for key, val in bat.items():
          if isinstance(val, str) and (\"format\" in key or \"tooltip\" in key):
              found.update(re.findall(r\"\{([a-zA-Z]+)\", val))
      bad = sorted(found - allowed)
      print(\"OK\" if not bad else \"BAD: \" + \",\".join(bad))
      " 2>/dev/null || echo "unknown")
                  if echo "$BATTERY_ARGS" | grep -q "^OK"; then
                    pass "waybar battery uses only documented format args"
                  elif [ "$BATTERY_ARGS" = "unknown" ]; then
                    fail "could not check waybar battery format args"
                  else
                    fail "waybar battery has invalid format args: $BATTERY_ARGS"
                  fi
                else
                  fail "waybar config is not valid JSON"
                fi
              else
                fail "waybar config not found at $WAYBAR_CFG"
              fi
              if [ -f "/etc/xdg/waybar/style.css" ]; then
                pass "waybar style.css exists"
              else
                fail "waybar style.css not found"
              fi
            else
              pass "bar not enabled — skipping bar config checks"
            fi

            # ── 5. Portals ──
            echo "--- [5/9] Portals ---"
            if command -v xdg-desktop-portal-hyprland >/dev/null 2>&1; then
              pass "xdg-desktop-portal-hyprland found"
            else
              warn "xdg-desktop-portal-hyprland not in PATH"
            fi

            # ── 6. Audio ──
            echo "--- [6/9] Audio ---"
            ${mkBinaryCheck "pipewire" "${pkgs.pipewire}/bin/pipewire"}
            ${mkBinaryCheck "wireplumber" "${pkgs.wireplumber}/bin/wireplumber"}

            # ── 7. Fonts ──
            echo "--- [7/9] Fonts ---"
            if command -v fc-list >/dev/null 2>&1; then
              JETBRAINS=$(fc-list | grep -i "JetBrainsMono" | head -1 || true)
              if [ -n "$JETBRAINS" ]; then
                pass "JetBrainsMono Nerd Font available"
              else
                warn "JetBrainsMono not found in font cache"
              fi
            else
              warn "fc-list not available"
            fi

            # ── 8. IPC + runtime ──
            echo "--- [8/9] IPC & runtime ---"
            USER="${cfg.user}"
            RUNTIME_DIR="/run/user/$(id -u "$USER" 2>/dev/null || echo 1000)"
            INSTANCE_DIR=$(ls -d "$RUNTIME_DIR/hypr/"* 2>/dev/null || true)
            if [ -n "$INSTANCE_DIR" ] && [ -S "$INSTANCE_DIR/.socket.sock" ]; then
              pass "IPC socket at $INSTANCE_DIR"

              HCTL="${pkgs.hyprland}/bin/hyprctl"

              # Config errors
              ERRORS=$($HCTL configerrors 2>/dev/null || true)
              if [ -z "$ERRORS" ]; then
                pass "hyprctl configerrors: clean"
              else
                fail "hyprctl configerrors has errors"
                echo "  $ERRORS"
              fi

              # Monitors
              MON_OUT=$($HCTL monitors 2>/dev/null || true)
              MON_COUNT=$(echo "$MON_OUT" | grep -c "^Monitor" || true)
              pass "hyprctl monitors: $MON_COUNT detected"
              echo "  $MON_OUT" | grep "^Monitor" | sed 's/^/    /'

              # Active window
              ACTIVE=$($HCTL activewindow 2>/dev/null | head -3 || true)
              if [ -n "$ACTIVE" ]; then
                pass "Active window query works"
                echo "  $ACTIVE" | head -1 | sed 's/^/    /'
              fi

              # Clients
              CLIENT_COUNT=$($HCTL clients 2>/dev/null | grep -c "Window " || true)
              pass "hyprctl clients: $CLIENT_COUNT window(s)"

              # Keybinds
              BIND_COUNT=$($HCTL binds 2>/dev/null | grep -c "^bind " || true)
              if [ "$BIND_COUNT" -gt 0 ]; then
                pass "Keybinds: $BIND_COUNT loaded"
              else
                warn "No keybinds detected"
              fi

              # Window rules
              ${lib.optionalString (opacityEnabled || cfg.core.extraWindowRules != [ ]) ''
              RULE_COUNT=$($HCTL getoption windowrule 2>/dev/null | grep -c "windowrule" || true)
              if [ "$RULE_COUNT" -gt 0 ]; then
                pass "Window rules: $RULE_COUNT configured"
              else
                warn "No window rules found (may be expected if none configured)"
              fi
              ''}

              # Opacity: runtime values via hyprctl
              if [ "${toString opacityEnabled}" = 1 ]; then
                ACTIVE_OPACITY=$($HCTL getoption decoration:active_opacity 2>/dev/null | head -1 | awk '{print $2}' || echo "unknown")
                INACTIVE_OPACITY=$($HCTL getoption decoration:inactive_opacity 2>/dev/null | head -1 | awk '{print $2}' || echo "unknown")
                if [ "$ACTIVE_OPACITY" = "${toString decCfg.active_opacity}" ]; then
                  pass "Opacity: decoration:active_opacity = $ACTIVE_OPACITY"
                else
                  fail "Opacity: decoration:active_opacity = $ACTIVE_OPACITY (expected ${toString decCfg.active_opacity})"
                fi
                if [ "$INACTIVE_OPACITY" = "${toString decCfg.inactive_opacity}" ]; then
                  pass "Opacity: decoration:inactive_opacity = $INACTIVE_OPACITY"
                else
                  fail "Opacity: decoration:inactive_opacity = $INACTIVE_OPACITY (expected ${toString decCfg.inactive_opacity})"
                fi
                CLIENTS_JSON=$($HCTL clients -j 2>/dev/null || echo "[]")
                OPACITY_COUNT=$(echo "$CLIENTS_JSON" | grep -c '"opacity"' || true)
                if [ "$OPACITY_COUNT" -gt 0 ]; then
                  pass "Opacity: $OPACITY_COUNT window(s) have opacity set"
                else
                  fail "Opacity: NO windows have opacity set (windowrule without target, or decoration settings not applying)"
                fi
              fi
            else
              warn "No Hyprland session — IPC checks require a running Hyprland session"
            fi

            # ── 9. Bluetooth ──
            ${lib.optionalString btEnabled ''
            echo "--- [9/9] Bluetooth ---"
            ${mkBluetoothBinCheck "blueman-applet" "${pkgs.blueman}/bin/blueman-applet"}
            ${mkBluetoothBinCheck "bluetoothctl" "${pkgs.bluez}/bin/bluetoothctl"}
            if grep -q 'hl.exec_cmd("blueman-applet")' "$HYPR_CONF" 2>/dev/null; then
              pass "hyprland.lua includes hl.exec_cmd blueman-applet"
            else
              fail "hyprland.lua missing hl.exec_cmd blueman-applet"
            fi
            if systemctl is-active bluetooth >/dev/null 2>&1; then
              pass "bluetooth service is active"
            else
              warn "bluetooth service not active (expected if no BT hardware)"
            fi
            ''}

            echo ""
            echo "=== Result: $TOTAL total, $PASSED passed, $FAILED failed ==="
            [ "$FAILED" -eq 0 ] || exit 1
    '';
  };
}
