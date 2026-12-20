# Power

Power consumption telemetry for the dashboard metrics and Prometheus/Grafana.
Unlike `battery` (laptop power management: auto-cpufreq, thermald, lid
switches), this module only reads sensors and works on desktops and laptops.

## What it collects

A root systemd timer runs `power-metrics` every `interval` seconds and writes
the JSON snapshot to `metricsFile` (`/run/power/power.json`):

| Source | Data |
|--------|------|
| **CPU RAPL** (`/sys/class/powercap/intel-rapl*`, also covers AMD Zen) | per-domain average watts + cumulative energy for `package-*`, `core`, `uncore`, `dram`, `psys`; sampled over `sampleSeconds` |
| **hwmon** (`/sys/class/hwmon/hwmon*`) | every `power*_average` / `power*_input` sensor with label and cap (e.g. amdgpu PPT watts/cap, board sensors) |
| **NVIDIA** (`nvidia-smi`, when present) | `power.draw` / `power.limit` per GPU |
| **Battery** (`/sys/class/power_supply/BAT*`, laptops only) | status, capacity, `power_now` (or `current_now * voltage_now`), Wh energy |

Derived fields: `cpuWatts` (sum of `package` domains), `gpuWatts` (sum of
`kind: "gpu"` sensors), `estimatedTotalWatts` (CPU + GPU — a lower bound; a
desktop has no PSU/board input-power sensor, so true wall watts need an
external meter such as a smart plug).

## Dashboard and Prometheus

- **Dashboard**: the proxy metrics collector merges `metricsFile` into
  `/run/metrics/metrics.json` as `power` when present; the Power section on
  the dashboard renders CPU package/core, GPU, other hwmon sensors, batteries
  and the estimated total.
- **Prometheus**: `energy_uj` is root-only, so node-exporter's `rapl` collector
  fails (`node_scrape_collector_success{collector="rapl"} 0`) unless the udev
  rule from `hardware.nix` makes it readable. `nodeExporterAccess = true`
  (default) adds that rule; after activation run
  `sudo udevadm trigger --subsystem-match=powercap` or reboot so the already
  present powercap devices pick up the permission, then check for
  `node_rapl_package_joules_total` on `:9100/metrics`.

## Options

| Option | Default | Description |
|--------|---------|-------------|
| `my.system.power.enable` | `false` | Enable power telemetry collection |
| `my.system.power.interval` | `10` | Collection interval in seconds |
| `my.system.power.sampleSeconds` | `0.5` | RAPL energy sampling window in seconds |
| `my.system.power.metricsFile` | `"/run/power/power.json"` | Runtime JSON snapshot path (must be under `/run/`) |
| `my.system.power.nodeExporterAccess` | `true` | udev rule making RAPL `energy_uj` readable by node-exporter |

## Usage

```nix
my.system.power.enable = true;
```

Manual run (reads the same sensors, writes `metricsFile`):

```bash
sudo power-metrics
jq . /run/power/power.json
```

## Notes

- The collector runs as root and can read `/sys/class/powercap/*/energy_uj`;
  with `nodeExporterAccess = false` only the root collector sees CPU watts.
- No battery is required — `batteries` is simply `[]` on desktops.
- `ProtectedSystem`/`ProtectHome` hardening follows the proxy metrics unit.

## Related Modules

- [`battery`](../battery/README.md) — laptop power management (different concern)
- `proxy` — dashboard metrics consumer (`modules/nixos/proxy/services.nix` merges `metricsFile` into `metrics.json` as `power`)
- `monitoring` — Prometheus/Grafana node-exporter
- Imported by [`modules/nixos/common.nix`](../common.nix)
