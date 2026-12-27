{ config, lib, pkgs, ... }:
let
  cfg = config.my.services.future-agi;
in
{
  config = lib.mkIf cfg.enable {
    virtualisation.docker = lib.mkIf (cfg.backend == "docker") {
      enable = lib.mkDefault true;
      autoPrune.enable = lib.mkDefault cfg.autoPrune;
    };

    virtualisation.podman = lib.mkIf (cfg.backend == "podman") {
      enable = lib.mkDefault true;
      autoPrune.enable = lib.mkDefault cfg.autoPrune;
    };

    virtualisation.oci-containers.backend = cfg.backend;

    systemd.tmpfiles.rules = [
      "d ${cfg.dataDir} 0755 root root -"
      "d ${cfg.dataDir}/app 0700 root root -"
      "d ${cfg.dataDir}/postgres 0700 root root -"
      "d ${cfg.dataDir}/clickhouse 0700 root root -"
    ]
    ++ lib.optional (cfg.temporalDir != null) "d ${cfg.temporalDir} 0700 root root -";
  };
}
