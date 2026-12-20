{ config, lib, pkgs, ... }:
let
  cfg = config.my.system.power;
in
{
  config = lib.mkIf (cfg.enable && cfg.nodeExporterAccess) {
    # RAPL energy_uj files are root-only (0400), so node-exporter (user
    # node-exporter) fails its rapl collector with permission denied —
    # node_scrape_collector_success{collector="rapl"} 0. Make them readable
    # so node_rapl_package_joules_total reaches Prometheus/Grafana.
    # $devpath is the device's sysfs path (e.g.
    # /devices/virtual/powercap/intel-rapl/intel-rapl:0); the powercap
    # devices are virtual so they have no %k kernel name to key on.
    services.udev.extraRules = ''
      SUBSYSTEM=="powercap", ACTION=="add", RUN+="${pkgs.coreutils}/bin/chmod a+r /sys$devpath/energy_uj"
    '';
  };
}
