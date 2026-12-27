# Future AGI Standalone

Self-hosted Future AGI Standalone — three OCI containers (`app`, `postgres`,
`clickhouse`) providing tracing/collector, evals, simulations, the UI, bundled
Redis/MinIO and the LLM gateway.

Upstream: <https://github.com/future-agi/future-agi> (tag `v1.68.2`).
The module is a config wrapper; implementation changes belong upstream.
`files/` holds copies of the upstream mounts from that tag — re-copy them when
bumping `version`:

- `zz-default-password.xml`, `clickhouse-storage-policy.xml`,
  `zz-small-host-config.xml`, `zz-small-host-users.xml` → ClickHouse mounts
- `agentcc.yaml` ← `agentcc-gateway/config.example.yaml` → gateway config

## Options

| Option | Default | Description |
|--------|---------|-------------|
| `my.services.future-agi.enable` | `false` | Enable the service |
| `version` / `image` | `v1.68.2` / `futureagi/standalone` | App image pin |
| `port` / `apiPort` / `gatewayPort` | `3000` / `8000` / `8090` | Loopback host ports |
| `otlpPorts.grpc` / `.http` | `4317` / `4318` | Loopback OTLP ingest ports |
| `minioPort` | `9005` | Loopback object-storage port |
| `dataDir` | `/var/lib/future-agi` | Host data subdirs (app/postgres/clickhouse) |
| `temporalDir` | `null` | Separate fast-storage bind mount for `/data/temporal` (Temporal SQLite) |
| `backend` / `autoPrune` | `docker` / `true` | OCI backend |
| `telemetry` | `false` | Deployment telemetry (off ⇒ `FUTURE_AGI_TELEMETRY_DISABLED=true`) |
| `adminEmail` / `adminName` | `null` / `""` | Bootstrap owner account (created by timer once API is healthy) |
| `adminPasswordSecret` | `futureagi-admin-password` | agenix secret for the bootstrap password |
| `publicHost` | `null` | Tailnet host name used for public URL env vars |
| `tailnet.enable` | `true` | `tailscale serve` on `:8450` UI, `:8451` API, `:8452` storage, `:8453` gateway |
| `extraEnvironment` / `extraVolumes` | `{}` / `[]` | Escape hatches for the app container |

Secrets (agenix, scope `main`, hosted on `server`): `futureagi-secret-key`,
`futureagi-id-token-secret`, `futureagi-integration-encryption-key`,
`futureagi-redis-password`, `futureagi-pg-password`, `futureagi-ch-password`,
`futureagi-code-executor-token`, `futureagi-minio-root-password`,
`futureagi-property-catalog-password`,
`futureagi-property-catalog-consumer-password`, `futureagi-admin-password`.
Opencode client credentials (`hosts: null`, readable by the primary user):
`futureagi-gateway-api-key`, `futureagi-mcp-api-key`, `futureagi-mcp-secret-key`.

Secret-derived env vars (plus the Redis/Postgres DSNs that embed them) are
rendered at boot into `/run/future-agi/{app,postgres,clickhouse}.env` (0600)
and passed with `--env-file`, so no secret enters the Nix store or the
container command line.

## Usage

```nix
my.services.future-agi = {
  enable = true;
  publicHost = "server.tail685690.ts.net";
  adminEmail = "sean.cairnsst@gmail.com";
  adminName = "Sean Cairns";
};
```

UI/API/storage are tailnet-only on dedicated HTTPS ports (root-of-own-port,
same reasoning as SillyTavern: the UI's `BrowserRouter` and root-relative
assets break behind a Caddy path prefix). Add a dashboard card with
`servePort = 8450`.

## Notes

- **Opencode integration** (`modules/nixos/homeManager/config.nix`):
  - Provider `future-agi` → `https://server.tail685690.ts.net:8453/v1`
    (tailnet gateway), API key from `futureagi-gateway-api-key`.
  - Routing toggle: `my.programs.opencode.futureAgiRoute.enable` (defaults to
    true when the gateway secret exists) rewrites configured model ids through
    `modelMap` — default model, agent models, title model and fallback chains.
    The default `opencode-go/deepseek-v4.1-flash` becomes
    `future-agi/deepseek/deepseek-v4.1-flash-1214`. Set `enable = false` to
    restore direct provider calls (or override `modelMap` for other entries).
  - Remote MCP `future-agi` → `https://server.tail685690.ts.net:8451/mcp`
    with `X-Api-Key` / `X-Secret-Key` from the `futureagi-mcp-*` secrets.
  - The gateway key is created from the admin org via
    `POST /agentcc/api-keys/`; the MCP pair via
    `POST /accounts/key/generate_secret_key/`. Both are persisted in Postgres
    (`/mnt/data/future-agi/postgres`). The gateway upstream provider is an
    organization credential (`POST /agentcc/provider-credentials/`, currently
    `openrouter` with `deepseek/deepseek-v4.1-flash-1214` and
    `openai/gpt-4o-mini`), pushed to the gateway via the org config sync.
    Recreating the database requires recreating these keys and updating the
    agenix secrets.
- **First boot:** migrations take 10–30+ minutes; the UI shows a starting page
  and `/health/` answers 503 until ready (server measured 18m46s on 2026-12-26).
  The app image's healthcheck has a 3600 s start period.
- **Storage:** keep `temporalDir` on fast storage (NVMe). On `/mnt/data` (HDD,
  ~85 ms/fsync) Temporal's SQLite logged `context deadline exceeded` constantly
  and schedules failed; on NVMe (`/var/lib/future-agi-temporal` on server) the
  errors disappear. Postgres/ClickHouse stay under `dataDir`.
- **Standalone is permanent:** data cannot be migrated to Distributed/Helm.
- **Enterprise features** (Epoch, Error Feed, Insights, Turing/Protect, Falcon)
  need a license key; OSS includes tracing, evals, simulate, gateway, guardrails.
- `ml` (embedding server) and `sandbox` (nsjail code executor) profiles are not
  wired yet.
