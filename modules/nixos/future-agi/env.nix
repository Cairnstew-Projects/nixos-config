# Non-secret environment for the app container, translated from
# docker-compose.yml (v1.68.2). Secret-derived values (passwords and the URLs
# that embed them) are written to /run/future-agi/app.env by services.nix.
{ cfg }:
let
  hasPublic = cfg.publicHost != null;

  uiUrl =
    if hasPublic
    then "https://${cfg.publicHost}:${toString cfg.tailnet.uiPort}"
    else "http://localhost:${toString cfg.port}";

  apiUrl =
    if hasPublic
    then "https://${cfg.publicHost}:${toString cfg.tailnet.apiPort}"
    else "http://localhost:${toString cfg.apiPort}";

  storageUrl =
    if hasPublic
    then "https://${cfg.publicHost}:${toString cfg.tailnet.storagePort}"
    else "http://localhost:${toString cfg.minioPort}";
in
{
  # ── Core ────────────────────────────────────────────────────────────────
  FI_REQUIRE_ID_TOKEN_SECRET = "false";
  ENV_TYPE = "local";
  DEBUG = "false";
  DJANGO_SETTINGS_MODULE = "tfc.settings.settings";
  NO_STARTUP_DB_MUTATIONS = "true";
  FI_SKIP_CH25_MIGRATION = "1";
  FI_CDC_MODE = "outbox";
  OTEL_ENABLED = "false";
  FUTURE_AGI_VERSION = cfg.version;
  FUTURE_AGI_DEPLOYMENT_TYPE = "docker";
  FUTURE_AGI_TELEMETRY_DISABLED = if cfg.telemetry then "false" else "true";
  FUTURE_AGI_TELEMETRY_JITTER_SECONDS = "1800";
  FUTURE_AGI_TELEMETRY_BUFFER_DIR = "/data/telemetry";
  FUTURE_AGI_TELEMETRY_URL = "https://api.futureagi.com";
  FUTURE_AGI_TELEMETRY_INTERVAL_HOURS = "6";
  FUTURE_AGI_TELEMETRY_TIMEOUT_SECONDS = "5";

  # ── Processes ───────────────────────────────────────────────────────────
  GRANIAN_THREADS = "2";
  ENABLE_GRPC = "false";
  EXACT_AGGREGATION_TASK_QUEUE = "exact_aggregation";
  TEMPORAL_EXCLUDED_QUEUES = "simulation_runner";
  TEMPORAL_MAX_CONCURRENT_ACTIVITIES = "8";
  TEMPORAL_MAX_CONCURRENT_WORKFLOW_TASKS = "8";
  TEMPORAL_GRACEFUL_SHUTDOWN_TIMEOUT = "30";
  REDIS_MAXMEMORY = "128mb";

  # ── In-container services ───────────────────────────────────────────────
  TEMPORAL_HOST = "127.0.0.1:7233";
  TEMPORAL_NAMESPACE = "default";
  REDIS_HOST = "127.0.0.1";
  REDIS_PORT = "6379";
  CHANNEL_LAYER_BACKEND = "redis";
  WEBSOCKET_ENDPOINT = "http://127.0.0.1:8000/call-websocket/";
  AGENTCC_INTERNAL_URL = "http://127.0.0.1:8080";
  AGENTCC_GATEWAY_INTERNAL_URL = "http://127.0.0.1:8080";
  AGENTCC_ADMIN_URL = "http://127.0.0.1:8081";
  AGENTCC_ADMIN_LISTEN_ADDR = "127.0.0.1:8081";
  ALK_RUNNER_API_URL = "http://127.0.0.1:8000";
  CODE_EXECUTOR_URL = "http://code-executor:8060";
  CODE_EXECUTOR_LOCAL_FALLBACK = "false";
  COMPOSE_PROFILES = "";
  MODEL_SERVING_URL = "http://serving:8080";

  # ── Collector / URLs ────────────────────────────────────────────────────
  FI_COLLECTOR_HOST = "127.0.0.1";
  FI_COLLECTOR_OTLP_PORT = "4317";
  FI_COLLECTOR_PUBLIC_URL = "http://localhost:${toString cfg.otlpPorts.http}";
  APP_URL = uiUrl;
  FRONTEND_URL = uiUrl;
  BASE_URL = apiUrl;
  VITE_HOST_API = apiUrl;
  MCP_SERVER_BASE_URL = apiUrl;
  FRONTEND_PORT = toString cfg.port;
  BACKEND_PORT = toString cfg.apiPort;
  AGENTCC_GATEWAY_PORT = toString cfg.gatewayPort;
  SPAN_LIST_PAGE_WALL_MS = "15000";
  TRACE_LIST_PAGE_WALL_MS = "15000";
  SESSION_LIST_PAGE_WALL_MS = "15000";

  # ── Object storage ─────────────────────────────────────────────────────
  STORAGE_BACKEND = "minio";
  S3_ENDPOINT_URL = "http://127.0.0.1:9005";
  STORAGE_BUNDLED = "true";
  MINIO_URL = storageUrl;
  MINIO_ROOT_USER = "futureagi";
  S3_ACCESS_KEY = "futureagi";
  S3_BUCKET = "futureagi";

  # ── Postgres / ClickHouse ──────────────────────────────────────────────
  PG_HOST = "postgres";
  PG_PORT = "5432";
  PG_USER = "futureagi";
  PG_DB = "futureagi";
  PGBOUNCER_HOST = "postgres";
  PGBOUNCER_PORT = "5432";
  CH_HOST = "clickhouse";
  CH_PORT = "9000";
  CH_HTTP_PORT = "8123";
  CH_USER = "default";
  CH_USERNAME = "default";
  CH_ENABLED = "true";
  CH_DATABASE = "default";
  CH25_DATABASE = "default";
  CH_USE_REPLICATED_ENGINES = "false";
  CH25_DROP_LEGACY_CDC_CHAIN = "true";
  CH25_EVAL_LOGGER_TABLE = "tracer_eval_logger";
  CH25_QUERY_TYPES_V2_ONLY = "span_list,trace_list,session_list,voice_call_list,dashboard,monitor_metrics,eval_metrics,filter_builder,trace_detail,annotation_labels";
  PROPERTY_CATALOG_DATABASE = "property_catalog";
  PROPERTY_CATALOG_CH_HOST = "clickhouse";
  PROPERTY_CATALOG_CH_PORT = "9000";
  PROPERTY_CATALOG_CH_USER = "observed_catalog_reader";
  FI_CH_URL = "http://clickhouse:8123";
  FI_CH_DATABASE = "default";
  FI_CH_USERNAME = "default";
  PGSSLMODE = "prefer";
  FI_AUTH_REDIS_ADDR = "127.0.0.1:6379";
  FI_AUTH_REDIS_DB = "0";
  USAGE_EVENTS_ENABLED = "false";
  AUTO_START_BILLING_CONSUMER = "true";
  RESTRICT_SIMULATE_TO_ENVIRONMENTS_CUTOFF = "2026-10-28T00:00:00Z";
  FI_GRPC_ADDR = ":4317";
  FI_HTTP_ADDR = ":4318";
  FI_ADMIN_ADDR = "127.0.0.1:9464";
  FI_DEAD_LETTER_FILE = "/data/collector/dead_letter.jsonl";
  FI_COLLECTOR_GOMEMLIMIT = "512MiB";
  FI_OBSERVED_CATALOG_MODE = "direct";
  FI_OBSERVED_CATALOG_CH_URL = "http://clickhouse:8123";
  FI_OBSERVED_CATALOG_CH_DATABASE = "property_catalog";
  FI_OBSERVED_CATALOG_CH_USERNAME = "observed_catalog_writer";
  FI_OBSERVED_CATALOG_SPOOL_DIR = "/data/collector/observed-catalog";
  FI_PROPERTY_CATALOG_MODE = "disabled";
  FI_ERROR_FEED_KAFKA_BROKERS = "";

  # ── Gateway / mail / captcha / providers ───────────────────────────────
  GATEWAY_POOL_STORE_PATH = "/tmp/account-pools.json";
  AGENTCC_CONTROL_PLANE_URL = "http://127.0.0.1:8000";
  FI_BASE_URL = "http://127.0.0.1:8000";
  AGENTCC_SYNC_ON_STARTUP = "true";
  AGENTCC_SYNC_INTERVAL = "60s";
  AGENTCC_ALLOW_PRIVATE_PROVIDER_URLS = "false";
  AGENTCC_GOMEMLIMIT = "768MiB";
  RECAPTCHA_ENABLED = "false";
  AWS_REGION = "us-east-1";
  FI_PROJECT_NAME = "agentcc-gateway";
  TEMPORAL_TEST_EXECUTION_ENABLED = "true";
  ERROR_LOCALIZER_BACKEND = "legacy";

  # ── Hosted harness defaults ─────────────────────────────────────────────
  HARNESS_PROVIDER = "daytona";
  HARNESS_MAX_ARTIFACT_BYTES = "5368709120";
  HOSTED_SANDBOX_PROVIDER = "daytona";
  ALK_HOSTED_EGRESS_UNRESTRICTED = "false";
  ALK_HOSTED_SANDBOX_MAX_CONCURRENT = "80";
  ALK_HOSTED_PROVIDER_UNREACHABLE_GRACE_SECONDS = "180";
  ALK_HOSTED_CHAT_TTL_SECONDS = "1800";
  ALK_HOSTED_AGENTCC_MODEL = "vertex_ai/gemini-3.7-flash";
  SIMULATOR_LLM_PROVIDER = "vertex";
  SIMULATOR_LLM_MODEL = "gemini-3.8-flash";
  HARNESS_CALLER_BARGE_IN_RATE = "0.4";
  ALK_E2B_TEMPLATE_CPU_UNITS = "4";
  ALK_E2B_TEMPLATE_MEMORY_MB = "8192";
  ALK_E2B_TEMPLATE_DISK_GB = "10";
  ALK_E2B_MAX_TTL_SECONDS = "0";
}
  // cfg.extraEnvironment
