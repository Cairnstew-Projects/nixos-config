{ config, lib, pkgs, ... }:
let
  cfg = config.my.services.future-agi;

  backendBin =
    if cfg.backend == "docker"
    then "${pkgs.docker}/bin/docker"
    else "${pkgs.podman}/bin/podman";

  containerNames = {
    app = "future-agi-app";
    postgres = "future-agi-postgres";
    clickhouse = "future-agi-clickhouse";
  };

  containerUnits = [
    "${cfg.backend}-${containerNames.app}.service"
    "${cfg.backend}-${containerNames.postgres}.service"
    "${cfg.backend}-${containerNames.clickhouse}.service"
  ];

  secretPath =
    name:
    if lib.hasAttr name config.age.secrets
    then config.age.secrets.${name}.path
    else "/run/agenix/${name}";

  # Secret files consumed by the app's env file.
  secretFiles = {
    SECRET_KEY = secretPath "futureagi-secret-key";
    ID_TOKEN_SECRET = secretPath "futureagi-id-token-secret";
    INTEGRATION_ENCRYPTION_KEY = secretPath "futureagi-integration-encryption-key";
    REDIS_PASSWORD = secretPath "futureagi-redis-password";
    PG_PASSWORD = secretPath "futureagi-pg-password";
    CH_PASSWORD = secretPath "futureagi-ch-password";
    CODE_EXECUTOR_API_TOKEN = secretPath "futureagi-code-executor-token";
    MINIO_ROOT_PASSWORD = secretPath "futureagi-minio-root-password";
    PROPERTY_CATALOG_API_PASSWORD = secretPath "futureagi-property-catalog-password";
    PROPERTY_CATALOG_CONSUMER_PASSWORD = secretPath "futureagi-property-catalog-consumer-password";
  };

  envFileScript = pkgs.writeShellScript "future-agi-envfile" ''
    set -euo pipefail
    umask 077
    mkdir -p /run/future-agi
    chmod 0700 /run/future-agi

    read_secret() {
      local file="$1"
      if [ ! -r "$file" ]; then
        echo "[future-agi envfile] missing secret file: $file" >&2
        exit 1
      fi
      tr -d '\n' < "$file"
    }

    secret_key="$(read_secret ${lib.escapeShellArg secretFiles.SECRET_KEY})"
    id_token_secret="$(read_secret ${lib.escapeShellArg secretFiles.ID_TOKEN_SECRET})"
    integration_key="$(read_secret ${lib.escapeShellArg secretFiles.INTEGRATION_ENCRYPTION_KEY})"
    redis_pw="$(read_secret ${lib.escapeShellArg secretFiles.REDIS_PASSWORD})"
    pg_pw="$(read_secret ${lib.escapeShellArg secretFiles.PG_PASSWORD})"
    ch_pw="$(read_secret ${lib.escapeShellArg secretFiles.CH_PASSWORD})"
    executor_token="$(read_secret ${lib.escapeShellArg secretFiles.CODE_EXECUTOR_API_TOKEN})"
    minio_pw="$(read_secret ${lib.escapeShellArg secretFiles.MINIO_ROOT_PASSWORD})"
    property_reader_pw="$(read_secret ${lib.escapeShellArg secretFiles.PROPERTY_CATALOG_API_PASSWORD})"
    property_writer_pw="$(read_secret ${lib.escapeShellArg secretFiles.PROPERTY_CATALOG_CONSUMER_PASSWORD})"

    {
      printf 'SECRET_KEY=%s\n' "$secret_key"
      printf 'ID_TOKEN_SECRET=%s\n' "$id_token_secret"
      printf 'INTEGRATION_ENCRYPTION_KEY=%s\n' "$integration_key"
      printf 'REDIS_PASSWORD=%s\n' "$redis_pw"
      printf 'REDIS_URL=redis://:%s@127.0.0.1:6379/0\n' "$redis_pw"
      printf 'REDIS_CACHE_URL=redis://:%s@127.0.0.1:6379/1\n' "$redis_pw"
      printf 'REDIS_LOCK_URL=redis://:%s@127.0.0.1:6379/2\n' "$redis_pw"
      printf 'REDIS_STATE_URL=redis://:%s@127.0.0.1:6379/2\n' "$redis_pw"
      printf 'CHANNEL_REDIS_URL=redis://:%s@127.0.0.1:6379/3\n' "$redis_pw"
      printf 'FI_AUTH_REDIS_PASSWORD=%s\n' "$redis_pw"
      printf 'PG_PASSWORD=%s\n' "$pg_pw"
      printf 'FI_PG_WRITE=postgres://futureagi:%s@postgres:5432/futureagi?sslmode=disable\n' "$pg_pw"
      printf 'FI_PG_READ=postgres://futureagi:%s@postgres:5432/futureagi?sslmode=disable\n' "$pg_pw"
      printf 'CH_PASSWORD=%s\n' "$ch_pw"
      printf 'FI_CH_PASSWORD=%s\n' "$ch_pw"
      printf 'PROPERTY_CATALOG_CH_PASSWORD=%s\n' "$property_reader_pw"
      printf 'PROPERTY_CATALOG_CONSUMER_PASSWORD=%s\n' "$property_writer_pw"
      printf 'FI_OBSERVED_CATALOG_CH_PASSWORD=%s\n' "$property_writer_pw"
      printf 'MINIO_ROOT_PASSWORD=%s\n' "$minio_pw"
      printf 'S3_SECRET_KEY=%s\n' "$minio_pw"
      printf 'CODE_EXECUTOR_API_TOKEN=%s\n' "$executor_token"
    } > /run/future-agi/app.env
    chmod 0600 /run/future-agi/app.env

    printf 'POSTGRES_PASSWORD=%s\n' "$pg_pw" > /run/future-agi/postgres.env
    chmod 0600 /run/future-agi/postgres.env

    printf 'CLICKHOUSE_PASSWORD=%s\n' "$ch_pw" > /run/future-agi/clickhouse.env
    chmod 0600 /run/future-agi/clickhouse.env
  '';

  networkScript = pkgs.writeShellScript "future-agi-network" ''
    set -euo pipefail
    if ! ${backendBin} network inspect ${lib.escapeShellArg cfg.network.name} > /dev/null 2>&1; then
      echo "Creating network ${cfg.network.name}..."
      ${backendBin} network create ${lib.escapeShellArg cfg.network.name}
    fi
  '';

  postgresProbe = pkgs.writeShellScript "future-agi-postgres-probe" ''
    set -euo pipefail
    for i in $(${pkgs.coreutils}/bin/seq 1 60); do
      if ${backendBin} exec ${containerNames.postgres} pg_isready -U futureagi -d futureagi > /dev/null 2>&1; then
        echo "[future-agi probe] postgres ready (attempt $i)"
        exit 0
      fi
      ${pkgs.coreutils}/bin/sleep 2
    done
    echo "[future-agi probe] postgres not ready after 120s" >&2
    exit 1
  '';

  clickhouseProbe = pkgs.writeShellScript "future-agi-clickhouse-probe" ''
    set -euo pipefail
    for i in $(${pkgs.coreutils}/bin/seq 1 60); do
      if ${backendBin} exec ${containerNames.clickhouse} wget --spider -q http://127.0.0.1:8123/ping > /dev/null 2>&1; then
        echo "[future-agi probe] clickhouse ready (attempt $i)"
        exit 0
      fi
      ${pkgs.coreutils}/bin/sleep 2
    done
    echo "[future-agi probe] clickhouse not ready after 120s" >&2
    exit 1
  '';

  adminEnabled = cfg.adminEmail != null && lib.hasAttr cfg.adminPasswordSecret config.age.secrets;
  adminPasswordPath = secretPath cfg.adminPasswordSecret;

  adminBootstrap = pkgs.writeShellScript "future-agi-admin-bootstrap" ''
    set -euo pipefail
    marker=${lib.escapeShellArg "${cfg.dataDir}/.admin-bootstrapped"}
    if [ -e "$marker" ]; then
      exit 0
    fi
    if ! ${pkgs.curl}/bin/curl -fsS "http://127.0.0.1:${toString cfg.apiPort}/health/" > /dev/null 2>&1; then
      echo "[future-agi admin] API not ready yet; retrying on next timer tick"
      exit 0
    fi
    password="$(cat ${lib.escapeShellArg adminPasswordPath})"
    set +e
    out="$(printf '%s\n' "$password" | ${backendBin} exec -i ${containerNames.app} python manage.py create_user --email ${lib.escapeShellArg (if cfg.adminEmail != null then cfg.adminEmail else "")} --name ${lib.escapeShellArg cfg.adminName} 2>&1)"
    rc=$?
    set -e
    printf '%s\n' "$out"
    if [ "$rc" -eq 0 ] || printf '%s' "$out" | grep -qi "already exists"; then
      touch "$marker"
      exit 0
    fi
    echo "[future-agi admin] create_user failed (rc=$rc)" >&2
    exit 1
  '';

  tailscaleStart = pkgs.writeShellScript "future-agi-tailscale-serve-start" ''
    set -euo pipefail
    ts=${pkgs.tailscale}/bin/tailscale
    until "$ts" status > /dev/null 2>&1 && "$ts" status 2>/dev/null | grep -q .; do
      sleep 1
    done
    "$ts" serve --bg --https ${toString cfg.tailnet.uiPort} http://127.0.0.1:${toString cfg.port}
    "$ts" serve --bg --https ${toString cfg.tailnet.apiPort} http://127.0.0.1:${toString cfg.apiPort}
    "$ts" serve --bg --https ${toString cfg.tailnet.gatewayPort} http://127.0.0.1:${toString cfg.gatewayPort}
    "$ts" serve --bg --https ${toString cfg.tailnet.storagePort} http://127.0.0.1:${toString cfg.minioPort}
  '';

  tailscaleStop = pkgs.writeShellScript "future-agi-tailscale-serve-stop" ''
    ts=${pkgs.tailscale}/bin/tailscale
    "$ts" serve --https ${toString cfg.tailnet.uiPort} off || true
    "$ts" serve --https ${toString cfg.tailnet.apiPort} off || true
    "$ts" serve --https ${toString cfg.tailnet.gatewayPort} off || true
    "$ts" serve --https ${toString cfg.tailnet.storagePort} off || true
  '';
in
{
  config = lib.mkIf cfg.enable {
    systemd.services.future-agi-network = {
      description = "Create the Future AGI container network";
      before = containerUnits;
      requiredBy = containerUnits;
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = "${networkScript}";
      };
    };

    systemd.services.future-agi-envfile = {
      description = "Render Future AGI container env files from agenix secrets";
      before = containerUnits;
      requiredBy = containerUnits;
      path = [ pkgs.coreutils ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        RuntimeDirectory = "future-agi";
        RuntimeDirectoryMode = "0700";
        ExecStart = "${envFileScript}";
      };
    };

    systemd.services."${cfg.backend}-${containerNames.app}" = {
      after = [
        "future-agi-network.service"
        "future-agi-envfile.service"
        "${cfg.backend}-${containerNames.postgres}.service"
        "${cfg.backend}-${containerNames.clickhouse}.service"
      ];
      requires = [ "future-agi-network.service" "future-agi-envfile.service" ];
      serviceConfig = {
        Restart = lib.mkOverride 90 cfg.restart.policy;
        RestartMaxDelaySec = lib.mkOverride 90 cfg.restart.maxDelaySec;
        RestartSec = lib.mkOverride 90 cfg.restart.delaySec;
        RestartSteps = lib.mkOverride 90 cfg.restart.steps;
      };
    };

    systemd.services."${cfg.backend}-${containerNames.postgres}" = {
      after = [ "future-agi-network.service" "future-agi-envfile.service" ];
      requires = [ "future-agi-network.service" "future-agi-envfile.service" ];
      serviceConfig = {
        Restart = lib.mkOverride 90 cfg.restart.policy;
        RestartMaxDelaySec = lib.mkOverride 90 cfg.restart.maxDelaySec;
        RestartSec = lib.mkOverride 90 cfg.restart.delaySec;
        RestartSteps = lib.mkOverride 90 cfg.restart.steps;
        ExecStartPost = lib.mkOverride 90 "${postgresProbe}";
      };
    };

    systemd.services."${cfg.backend}-${containerNames.clickhouse}" = {
      after = [ "future-agi-network.service" "future-agi-envfile.service" ];
      requires = [ "future-agi-network.service" "future-agi-envfile.service" ];
      serviceConfig = {
        Restart = lib.mkOverride 90 cfg.restart.policy;
        RestartMaxDelaySec = lib.mkOverride 90 cfg.restart.maxDelaySec;
        RestartSec = lib.mkOverride 90 cfg.restart.delaySec;
        RestartSteps = lib.mkOverride 90 cfg.restart.steps;
        ExecStartPost = lib.mkOverride 90 "${clickhouseProbe}";
      };
    };

    systemd.services.future-agi-tailscale-serve = lib.mkIf cfg.tailnet.enable {
      description = "tailscale serve: Future AGI UI/API/gateway/storage on :${toString cfg.tailnet.uiPort} :${toString cfg.tailnet.apiPort} :${toString cfg.tailnet.gatewayPort} :${toString cfg.tailnet.storagePort}";
      wantedBy = [ "multi-user.target" ];
      wants = [ "tailscaled.service" ];
      after = [ "tailscaled.service" "future-agi-network.service" ];
      path = [ pkgs.coreutils pkgs.gnugrep ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        Restart = "on-failure";
        RestartSec = "5s";
        ExecStart = "${tailscaleStart}";
        ExecStop = "${tailscaleStop}";
      };
    };

    systemd.services.future-agi-admin-bootstrap = lib.mkIf adminEnabled {
      description = "Create the Future AGI bootstrap admin account";
      after = [ "${cfg.backend}-${containerNames.app}.service" "network-online.target" ];
      wants = [ "${cfg.backend}-${containerNames.app}.service" "network-online.target" ];
      path = [ pkgs.coreutils pkgs.gnugrep pkgs.curl ];
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${adminBootstrap}";
      };
    };

    systemd.timers.future-agi-admin-bootstrap = lib.mkIf adminEnabled {
      description = "Retry Future AGI bootstrap admin creation until the API is ready";
      wantedBy = [ "timers.target" ];
      timerConfig = {
        # OnActiveSec (relative to timer start), not OnBootSec: on the first
        # activation of an already-booted host OnBootSec has long elapsed, so
        # the timer fires immediately during switch-to-configuration and a
        # failed service aborts the rebuild.
        OnActiveSec = "2min";
        OnUnitActiveSec = "5min";
        Unit = "future-agi-admin-bootstrap.service";
      };
    };
  };
}
