{ config, lib, pkgs, ... }:
let
  cfg = config.my.desktop.hyprland;
  idleCfg = cfg.idle;
  nightCfg = idleCfg.nightWindow;

  # hypridle has no time conditions of its own: `timeout` is pure inactivity.
  # To make DPMS-off/suspend night-only, the listener's on-timeout command is
  # this gate, which exits 0 (no-op) outside the configured wall-clock window.
  # `date +%H%M` prints the same zero-padded HHMM shape that "HH:MM" reduces to
  # here, so both sides compare as plain integers.
  hhmm = t: lib.toIntBase10 (builtins.replaceStrings [ ":" ] [ "" ] t);

  nightGate = pkgs.writeShellApplication {
    name = "hypridle-night-gate";
    runtimeInputs = [ config.programs.hyprland.package pkgs.systemd pkgs.coreutils ];
    text = ''
      # Usage: hypridle-night-gate <dpms-off|suspend>
      # Runs the action only inside the night window (local time); silently
      # does nothing in the day, leaving the lock screen as the only idle effect.
      action="''${1:?usage: hypridle-night-gate <dpms-off|suspend>}"

      now=$((10#$(date +%H%M)))
      start=${toString (hhmm nightCfg.start)}
      end=${toString (hhmm nightCfg.end)}

      in_night=0
      if [ "$start" -le "$end" ]; then
        if [ "$now" -ge "$start" ] && [ "$now" -lt "$end" ]; then
          in_night=1
        fi
      else
        # Window crosses midnight: 22:00-07:00 means >= 22:00 OR < 07:00.
        if [ "$now" -ge "$start" ] || [ "$now" -lt "$end" ]; then
          in_night=1
        fi
      fi

      if [ "$in_night" -eq 0 ]; then
        exit 0
      fi

      case "$action" in
        dpms-off) ${dpmsAction "off"} ;;
        suspend) systemctl suspend ;;
        *)
          echo "hypridle-night-gate: unknown action '$action'" >&2
          exit 2
          ;;
      esac
    '';
  };

  # When gated, the night-only actions are routed through the gate. The
  # un-gated dpms-off string stays here so the default (nightWindow off)
  # behaviour is byte-identical to before.
  dpmsTimeoutCmd =
    if nightCfg.enable then "${nightGate}/bin/hypridle-night-gate dpms-off" else dpmsAction "off";
  suspendTimeoutCmd =
    if nightCfg.enable then "${nightGate}/bin/hypridle-night-gate suspend" else "systemctl suspend";

  # The locker is whichever `lockscreen.package` resolves to (hyprlock when
  # useHyprlock, swaylock otherwise). Use the store path, not a bare name, and
  # take the pidof/killall name from the package so the two never disagree.
  # With Caelestia owning the lock screen, hypridle must not launch a second
  # locker: Caelestia listens to logind Lock/Unlock signals itself, so the
  # lock/unlock commands become no-ops while `before_sleep_cmd`/listeners still
  # trigger `loginctl lock-session`.
  useCaelestia = cfg.lockscreen.useCaelestia;
  locker = cfg.lockscreen.package;
  lockerName = lib.getName locker;
  lockCmd = lib.getExe locker;
  hypridleLockCmd = if useCaelestia then "true" else "pidof ${lockerName} || ${lockCmd}";
  hypridleUnlockCmd = if useCaelestia then "true" else "pidof ${lockerName} && killall ${lockerName} || true";

  # Hyprland 0.57 parses the config as Lua, and `hyprctl dispatch` now parses its
  # whole argument as Lua as well — the legacy `hyprctl dispatch dpms off` fails
  # with "')' expected near 'off'" (GOTCHAS.md:2339). `hl.dsp.*` only *builds* a
  # dispatcher object, so it must be handed to `hl.dispatch()` to actually run:
  # `hyprctl eval 'hl.dsp.dpms("off")'` returns `ok` and does nothing.
  # The action must be a TABLE: the bare-string form `hl.dsp.dpms("off")` silently
  # toggles DPMS instead of setting it, so `off` flipped the screens back on
  # (verified 2026-11-13: string form alternated ON/OFF on every call, table form
  # set the requested state every time).
  luaDispatch = expr: "hyprctl eval \"hl.dispatch(${expr})\"";

  dpmsAction = action: luaDispatch "hl.dsp.dpms({ action = '${action}' })";

  listenerBlocks = lib.concatStringsSep "\n" (builtins.map
    (l: ''
      listener {
          timeout = ${toString l.timeout}
          on-timeout = ${l.on-timeout}
          ${lib.optionalString (l ? on-resume) "on-resume = ${l.on-resume}"}
      }
    '')
    (lib.filter (l: l ? timeout && l.timeout > 0) [
      (lib.optionalAttrs (idleCfg.lockTimeout > 0) {
        timeout = idleCfg.lockTimeout;
        on-timeout = "loginctl lock-session";
      })
      (lib.optionalAttrs (idleCfg.dpmsTimeout > 0) {
        timeout = idleCfg.dpmsTimeout;
        on-timeout = dpmsTimeoutCmd;
        on-resume = dpmsAction "on";
      })
      (lib.optionalAttrs (idleCfg.suspendTimeout > 0) {
        timeout = idleCfg.suspendTimeout;
        on-timeout = suspendTimeoutCmd;
      })
    ]));

  hypridleConf = ''
    general {
        lock_cmd = ${hypridleLockCmd}
        unlock_cmd = ${hypridleUnlockCmd}
        before_sleep_cmd = loginctl lock-session
        after_sleep_cmd = ${dpmsAction "on"}
    }

    ${listenerBlocks}
  '';
in
{
  config = lib.mkMerge [
    # `programs.hyprlock.enable` (what lockscreen.useHyprlock turns on) *also*
    # force-enables nixpkgs' `services.hypridle`, whose unit is
    # `wantedBy = graphical-session.target` and whose package brings its own
    # unit files. That is exactly the ordering that makes hypridle start before
    # WAYLAND_DISPLAY is imported and die in start-limit-hit (see below), so the
    # nixpkgs toggle is overridden and this module's unit stays authoritative.
    (lib.mkIf cfg.enable {
      services.hypridle.enable = lib.mkForce false;
    })

    (lib.mkIf (cfg.enable && idleCfg.enable) {
      environment.etc."hypr/hypridle.conf".text = hypridleConf;

      # hypridle 0.1.7 has a bug where --config is ignored and
      # getMainConfigPath() only searches standard paths.
      # Place the config in ~/.config/hypr/ so it's found automatically.
      home-manager.users.${cfg.user}.home.file.".config/hypr/hypridle.conf" = {
        text = hypridleConf;
        enable = true;
      };

      systemd.user.services.hypridle = {
        description = "Hyprland's idle daemon";
        documentation = [ "https://wiki.hyprland.org/Hypr-Ecosystem/hypridle" ];
        # Bound to hyprland-session.target (like waybar/pyprland/wallpapers), NOT
        # graphical-session.target: the exec-once that starts hyprland-session.target
        # is also what imports WAYLAND_DISPLAY into the systemd user environment
        # (core/config.nix). Ordering off graphical-session.target let hypridle start
        # before that import, fail wl_display_connect, and burn its 6 retries into
        # start-limit-hit — dead for the rest of the session.
        partOf = [ "hyprland-session.target" ];
        after = [ "hyprland-session.target" ];
        wantedBy = [ "hyprland-session.target" ];
        path =
          [
            config.programs.hyprland.package
            pkgs.procps
          ]
          ++ lib.optionals (!useCaelestia) [
            config.programs.hyprlock.package
            # `lock_cmd` below execs this exact binary (swaylock by default), and the
            # unit's PATH is *only* this list — it does not include
            # /run/current-system/sw/bin, so an uninstalled-from-here lock command
            # failed with "swaylock: command not found" (seen 2026-11-13).
            cfg.lockscreen.package
          ];

        # hypridle reads its listeners once at startup; without this a rebuild that
        # changes hypridle.conf leaves the daemon on the previous timers forever
        # (seen 2026-11-13: rebuilt at 17:52, daemon still on pre-rebuild rules).
        # The trigger is the content-addressed etc source, so it only fires when
        # the generated config actually changes.
        restartTriggers = [ config.environment.etc."hypr/hypridle.conf".source ];

        serviceConfig = {
          Type = "simple";
          ExecStart = "${pkgs.hypridle}/bin/hypridle";
          Restart = "on-failure";
          # `lock_cmd` runs the locker as a child of this unit, so it lives in
          # hypridle.service's cgroup. The default (control-group) stop SIGTERMs
          # every process there, i.e. it kills a running lock screen — which is
          # how the night-window `try-restart` left Hyprland locked with no
          # password prompt (2026-12-12, desktop). Kill only the daemon.
          KillMode = "process";
        };
      };
    })

    # hypridle only re-arms a listener when activity resumes: a session that
    # went idle in the afternoon, fired the gated dpms listener during the day
    # (no-op) and was then left untouched would never power the screens off that
    # night. Restarting hypridle at window start resets the idle timers, so a
    # still-idle session re-fires ~dpmsTimeout into the night window.
    (lib.mkIf
      (cfg.enable && idleCfg.enable && nightCfg.enable
        && (idleCfg.dpmsTimeout > 0 || idleCfg.suspendTimeout > 0))
      {
        systemd.user.services.hypridle-night-window = {
          description = "Re-arm hypridle at the start of the idle night window";
          serviceConfig = {
            Type = "oneshot";
            # try-restart: succeeds (and does nothing) when no Hyprland session
            # is logged in, so the timer never fails on a logged-out host.
            ExecStart = "${config.systemd.package}/bin/systemctl --user try-restart hypridle.service";
          };
        };

        systemd.user.timers.hypridle-night-window = {
          description = "Idle night window opens (${nightCfg.start}-${nightCfg.end})";
          wantedBy = [ "timers.target" ];
          timerConfig = {
            OnCalendar = "*-*-* ${nightCfg.start}:00";
            # Catch up after the host was off/suspended at the window start.
            Persistent = true;
          };
        };
      })
  ];
}
