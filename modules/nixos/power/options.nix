{ lib, ... }:
let
  inherit (lib) mkEnableOption mkOption types;
in
{
  options.my.system.power = {
    enable = mkEnableOption "power telemetry collection (CPU RAPL, hwmon/GPU sensors, battery) for the dashboard metrics and Prometheus";

    interval = mkOption {
      type = types.int;
      default = 10;
      description = "Power telemetry collection interval in seconds.";
    };

    sampleSeconds = mkOption {
      type = types.float;
      default = 0.5;
      description = ''
        RAPL energy sampling window in seconds. Average watts are derived from
        the energy delta across this window; raise it for steadier readings at
        the cost of a slightly slower collection run.
      '';
    };

    metricsFile = mkOption {
      type = types.str;
      default = "/run/power/power.json";
      description = ''
        Runtime JSON snapshot written by the collector. The proxy dashboard's
        metrics collector merges this file into metrics.json as `power` when
        present. Must be a runtime path under /run (never a Nix store path).
      '';
    };

    nodeExporterAccess = mkOption {
      type = types.bool;
      default = true;
      description = ''
        Add a udev rule making the root-only RAPL `energy_uj` counters world
        readable, so node-exporter's `rapl` collector
        (`node_rapl_package_joules_total`) works for Prometheus/Grafana. Set
        false to keep RAPL root-only; the power-metrics collector runs as root
        and is unaffected.
      '';
    };
  };
}
