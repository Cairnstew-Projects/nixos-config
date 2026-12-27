{ config, lib, ... }:
let
  inherit (lib) mkEnableOption mkOption types;
in
{
  options.my.services.future-agi = {
    enable = mkEnableOption "Future AGI Standalone (app + Postgres + ClickHouse OCI containers)";

    image = mkOption {
      type = types.str;
      default = "futureagi/standalone";
      description = "App image repository (the version tag is appended from <option>version</option>).";
    };

    version = mkOption {
      type = types.str;
      default = "v1.68.2";
      description = "Future AGI release tag. Pinned deliberately; bump together with the files/ copies from the same upstream tag.";
    };

    postgresImage = mkOption {
      type = types.str;
      default = "postgres:16";
      description = "Postgres image. Must stay the Debian (glibc) image — Alpine (musl) collates text differently and corrupts indexes across image swaps.";
    };

    clickhouseImage = mkOption {
      type = types.str;
      default = "clickhouse/clickhouse-server:25.3-alpine";
      description = "ClickHouse image (25.3 is the floor for the v2 spans schema).";
    };

    port = mkOption {
      type = types.port;
      default = 3000;
      description = "Host loopback port for the UI (mapped to container port 3000).";
    };

    apiPort = mkOption {
      type = types.port;
      default = 8000;
      description = "Host loopback port for the API (mapped to container port 8000).";
    };

    gatewayPort = mkOption {
      type = types.port;
      default = 8090;
      description = "Host loopback port for the embedded LLM gateway (mapped to container port 8080).";
    };

    otlpPorts = {
      grpc = mkOption {
        type = types.port;
        default = 4317;
        description = "Host loopback port for OTLP/gRPC trace ingest (mapped to container port 4317).";
      };
      http = mkOption {
        type = types.port;
        default = 4318;
        description = "Host loopback port for OTLP/HTTP trace ingest (mapped to container port 4318).";
      };
    };

    minioPort = mkOption {
      type = types.port;
      default = 9005;
      description = "Host loopback port for bundled object storage (mapped to container port 9005).";
    };

    dataDir = mkOption {
      type = types.str;
      default = "/var/lib/future-agi";
      description = "Host data directory; per-container subdirectories app/, postgres/ and clickhouse/ are bind-mounted in place of the compose named volumes.";
    };

    temporalDir = mkOption {
      type = types.nullOr types.str;
      default = null;
      description = ''
        Optional host directory bind-mounted over /data/temporal (the embedded
        Temporal dev server's SQLite database). Null keeps it under
        <dataDir>/app/temporal. Point it at fast (NVMe) storage when dataDir is
        an HDD: Temporal fsyncs constantly and its persistence calls time out
        with "context deadline exceeded" when SQLite fsyncs take ~85 ms.
      '';
    };

    backend = mkOption {
      type = types.enum [ "docker" "podman" ];
      default = "docker";
      description = "OCI container backend to use.";
    };

    autoPrune = mkOption {
      type = types.bool;
      default = true;
      description = "Let the container runtime prune unused images/volumes.";
    };

    logDriver = mkOption {
      type = types.str;
      default = "journald";
      description = "Container log driver.";
    };

    telemetry = mkOption {
      type = types.bool;
      default = false;
      description = "Keep Future AGI deployment telemetry (defaults to off: sets FUTURE_AGI_TELEMETRY_DISABLED=true).";
    };

    adminEmail = mkOption {
      type = types.nullOr types.str;
      default = null;
      description = "Bootstrap admin account email. When set, a timer creates the first owner account once the API is healthy (idempotent).";
    };

    adminName = mkOption {
      type = types.str;
      default = "";
      description = "Bootstrap admin account full name (required when adminEmail is set).";
    };

    adminPasswordSecret = mkOption {
      type = types.str;
      default = "futureagi-admin-password";
      description = "age secret holding the bootstrap admin password.";
    };

    network = {
      name = mkOption {
        type = types.str;
        default = "future-agi-net";
        description = "Docker/Podman network shared by the three containers.";
      };
      alias = mkOption {
        type = types.str;
        default = "future-agi";
        description = "Network alias for the app container.";
      };
    };

    publicHost = mkOption {
      type = types.nullOr types.str;
      default = null;
      description = "Public tailnet host name (e.g. server.tail685690.ts.net) used in the URL env vars (APP_URL, BASE_URL, VITE_HOST_API, MINIO_URL, MCP_SERVER_BASE_URL). Null keeps localhost URLs.";
    };

    tailnet = {
      enable = mkOption {
        type = types.bool;
        default = true;
        description = "Expose the UI, API and object storage on the tailnet via tailscale serve on dedicated HTTPS ports. The UI is a BrowserRouter SPA with root-relative assets, so it cannot live behind a Caddy path prefix.";
      };
      uiPort = mkOption {
        type = types.port;
        default = 8450;
        description = "Tailnet HTTPS port for the UI.";
      };
      apiPort = mkOption {
        type = types.port;
        default = 8451;
        description = "Tailnet HTTPS port for the API (including /mcp).";
      };
      gatewayPort = mkOption {
        type = types.port;
        default = 8453;
        description = "Tailnet HTTPS port for the embedded LLM gateway (provider baseURL from other tailnet hosts, e.g. opencode).";
      };
      storagePort = mkOption {
        type = types.port;
        default = 8452;
        description = "Tailnet HTTPS port for bundled object storage (file links).";
      };
    };

    extraEnvironment = mkOption {
      type = types.attrsOf types.str;
      default = { };
      description = "Extra environment variables for the app container (merged last; overrides module-derived values).";
    };

    extraVolumes = mkOption {
      type = types.listOf types.str;
      default = [ ];
      description = "Extra volume mounts for the app container.";
    };

    restart = {
      policy = mkOption { type = types.str; default = "always"; };
      maxDelaySec = mkOption { type = types.str; default = "1m"; };
      delaySec = mkOption { type = types.str; default = "100ms"; };
      steps = mkOption { type = types.int; default = 9; };
    };
  };
}
