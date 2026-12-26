{ config, lib, pkgs, ... }:
let
  cfg = config.my.services.future-agi;
  appEnv = import ./env.nix { inherit cfg; };
in
{
  config = lib.mkIf cfg.enable {
    virtualisation.oci-containers.containers = {
      "future-agi-app" = {
        image = "${cfg.image}:${cfg.version}";
        volumes = [
          "${cfg.dataDir}/app:/data:rw"
        ]
        ++ lib.optional (cfg.temporalDir != null) "${cfg.temporalDir}:/data/temporal:rw"
        ++ [
          "${./files/agentcc.yaml}:/etc/futureagi/secrets/agentcc.yaml:ro"
        ]
        ++ cfg.extraVolumes;
        environment = appEnv;
        environmentFiles = [ "/run/future-agi/app.env" ];
        ports = [
          "127.0.0.1:${toString cfg.port}:3000/tcp"
          "127.0.0.1:${toString cfg.apiPort}:8000/tcp"
          "127.0.0.1:${toString cfg.gatewayPort}:8080/tcp"
          "127.0.0.1:${toString cfg.otlpPorts.grpc}:4317/tcp"
          "127.0.0.1:${toString cfg.otlpPorts.http}:4318/tcp"
          "127.0.0.1:${toString cfg.minioPort}:9005/tcp"
        ];
        capabilities = {
          ALL = false;
          CHOWN = true;
          DAC_OVERRIDE = true;
          FOWNER = true;
          SETGID = true;
          SETUID = true;
        };
        extraOptions = [
          "--network=${cfg.network.name}"
          "--network-alias=${cfg.network.alias}"
          "--add-host=code-executor:127.0.0.1"
          "--security-opt=no-new-privileges:true"
          "--pids-limit=4096"
          "--stop-timeout=60"
        ];
        dependsOn = [ "future-agi-postgres" "future-agi-clickhouse" ];
        log-driver = cfg.logDriver;
      };

      "future-agi-postgres" = {
        image = cfg.postgresImage;
        cmd = [
          "postgres"
          "-c"
          "max_connections=200"
          "-c"
          "shared_buffers=64MB"
          "-c"
          "effective_cache_size=256MB"
          "-c"
          "work_mem=4MB"
          "-c"
          "maintenance_work_mem=32MB"
          "-c"
          "wal_buffers=4MB"
          "-c"
          "max_wal_size=512MB"
          "-c"
          "min_wal_size=64MB"
          "-c"
          "wal_level=logical"
          "-c"
          "max_replication_slots=25"
        ];
        volumes = [ "${cfg.dataDir}/postgres:/var/lib/postgresql/data:rw" ];
        environment = {
          POSTGRES_USER = "futureagi";
          POSTGRES_DB = "futureagi";
        };
        environmentFiles = [ "/run/future-agi/postgres.env" ];
        extraOptions = [
          "--network=${cfg.network.name}"
          "--network-alias=postgres"
          "--health-cmd=pg_isready -U futureagi -d futureagi"
          "--health-interval=10s"
          "--health-timeout=5s"
          "--health-retries=10"
        ];
        log-driver = cfg.logDriver;
      };

      "future-agi-clickhouse" = {
        image = cfg.clickhouseImage;
        volumes = [
          "${cfg.dataDir}/clickhouse:/var/lib/clickhouse:rw"
          "${./files/zz-default-password.xml}:/etc/clickhouse-server/users.d/zz-default-password.xml:ro"
          "${./files/clickhouse-storage-policy.xml}:/etc/clickhouse-server/config.d/storage-policy.xml:ro"
          "${./files/zz-small-host-config.xml}:/etc/clickhouse-server/config.d/zz-small-host.xml:ro"
          "${./files/zz-small-host-users.xml}:/etc/clickhouse-server/users.d/zz-small-host.xml:ro"
        ];
        environment = {
          CLICKHOUSE_SKIP_USER_SETUP = "1";
          CLICKHOUSE_DB = "default";
        };
        environmentFiles = [ "/run/future-agi/clickhouse.env" ];
        extraOptions = [
          "--network=${cfg.network.name}"
          "--network-alias=clickhouse"
          "--ulimit=nofile=262144:262144"
          "--health-cmd=wget --spider -q http://127.0.0.1:8123/ping"
          "--health-interval=10s"
          "--health-timeout=5s"
          "--health-retries=10"
        ];
        log-driver = cfg.logDriver;
      };
    };
  };
}
