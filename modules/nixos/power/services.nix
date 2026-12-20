{ config, lib, pkgs, ... }:
let
  cfg = config.my.system.power;
  collector = import ./collector.nix { inherit config lib pkgs; };
in
{
  config = lib.mkIf cfg.enable {
    systemd.services.power-metrics = {
      description = "Collect power telemetry (CPU RAPL, hwmon/GPU, battery) for the dashboard";
      after = [ "local-fs.target" ];
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${collector}/bin/power-metrics";
        Nice = 19;
        IOSchedulingClass = "idle";
        # /run/power holds the snapshot; keep it across runs (oneshot stops).
        RuntimeDirectory = "power";
        RuntimeDirectoryPreserve = "yes";
        PrivateTmp = true;
        ProtectSystem = "strict";
        ProtectHome = true;
        ReadWritePaths = [ "/run/power" ];
      };
    };

    systemd.timers.power-metrics = {
      description = "Periodic power telemetry collection";
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnBootSec = "20s";
        OnUnitActiveSec = "${toString cfg.interval}s";
        Unit = "power-metrics.service";
      };
    };
  };
}
