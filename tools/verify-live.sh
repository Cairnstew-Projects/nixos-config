#!/usr/bin/env bash
# verify-live.sh — one post-activate pass/fail table.
#
# The "did the switch actually do what the diff says?" loop (proposal
# 2026-10-27): units, TCP ports, HTTP endpoints, GPU memory and the persistent
# `tailscale serve` handlers the units do not own. Local by default, or one
# `ssh` round-trip for a remote host (all checks run in a single remote shell).
#
# Usage:
#   tools/verify-live.sh [--host local|<ssh-host>] [--unit NAME]... [--port N]...
#                        [--http URL]... [--gpu] [--tailscale] [--json]
#
# e.g. tools/verify-live.sh --unit tailscaled --port 22 --http http://127.0.0.1:8080/health
#      tools/verify-live.sh --host server --unit docker-ollama --port 11434 --gpu --tailscale
#
# Exit 1 if any unit/port/HTTP check fails. GPU and tailscale are informational.
set -euo pipefail

TARGET="local"
JSON=0
declare -a CHECKS=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    --host)
      TARGET="${2:?--host needs a value}"
      if [[ ! "$TARGET" =~ ^[A-Za-z0-9][A-Za-z0-9._@:-]*$ ]]; then
        echo "verify-live: invalid --host: $TARGET" >&2
        exit 2
      fi
      shift 2
      ;;
    --unit)
      unit="${2:?--unit needs a name}"
      if [[ ! "$unit" =~ ^[A-Za-z0-9@_][A-Za-z0-9@_.:-]*$ ]]; then
        echo "verify-live: invalid --unit: $unit" >&2
        exit 2
      fi
      CHECKS+=("u:$unit")
      shift 2
      ;;
    --port)
      port="${2:?--port needs a number}"
      if [[ ! "$port" =~ ^[0-9]+$ ]] || (( port < 1 || port > 65535 )); then
        echo "verify-live: invalid --port: $port" >&2
        exit 2
      fi
      CHECKS+=("p:$port")
      shift 2
      ;;
    --http)
      url="${2:?--http needs a URL}"
      if [[ ! "$url" =~ ^https?://[^[:space:]]+$ ]]; then
        echo "verify-live: invalid --http URL: $url" >&2
        exit 2
      fi
      CHECKS+=("h:$url")
      shift 2
      ;;
    --gpu) CHECKS+=("gpu"); shift ;;
    --tailscale) CHECKS+=("ts"); shift ;;
    --json) JSON=1; shift ;;
    -h|--help) sed -n '2,18p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "verify-live: unknown arg: $1" >&2; exit 2 ;;
  esac
done

if [[ ${#CHECKS[@]} -eq 0 ]]; then
  echo "verify-live: at least one --unit/--port/--http/--gpu/--tailscale is required" >&2
  exit 2
fi

remote_script() {
  cat <<'EOS'
set -uo pipefail
units=(); ports=(); urls=(); gpu=0; ts=0
for arg in "$@"; do
  case "$arg" in
    u:*) units+=("${arg#u:}") ;;
    p:*) ports+=("${arg#p:}") ;;
    h:*) urls+=("${arg#h:}") ;;
    gpu) gpu=1 ;;
    ts) ts=1 ;;
  esac
done
for unit in "${units[@]}"; do
  state=$(systemctl is-active "$unit" 2>/dev/null || true)
  printf 'unit\t%s\t%s\n' "$unit" "${state:-unknown}"
done
if [[ ${#ports[@]} -gt 0 ]]; then
  listening=$(ss -ltn 2>/dev/null | awk 'NR>1 {print $4}' || true)
  for port in "${ports[@]}"; do
    if printf '%s\n' "$listening" | grep -qE "[:.]${port}$"; then
      printf 'port\t%s\topen\n' "$port"
    else
      printf 'port\t%s\tclosed\n' "$port"
    fi
  done
fi
for url in "${urls[@]}"; do
  code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 "$url" 2>/dev/null || echo 000)
  printf 'http\t%s\t%s\n' "$url" "$code"
done
if [[ "$gpu" == 1 ]]; then
  if command -v nvidia-smi >/dev/null 2>&1; then
    printf 'gpu\tmemory\t%s\n' "$(nvidia-smi --query-gpu=memory.used,memory.total --format=csv,noheader 2>/dev/null | paste -sd ';' -)"
  else
    printf 'gpu\tstatus\tno-nvidia-smi\n'
  fi
fi
if [[ "$ts" == 1 ]]; then
  printf 'tailscale\tstatus\t%s\n' "$(tailscale serve status 2>/dev/null | paste -sd '|' - || echo unavailable)"
fi
EOS
}

if [[ "$TARGET" == "local" ]]; then
  OUT=$(bash -s -- "${CHECKS[@]}" <<< "$(remote_script)")
else
  printf -v quoted_checks ' %q' "${CHECKS[@]}"
  OUT=$(ssh "$TARGET" bash -s <<< "$(printf 'set --%s\n%s\n' "$quoted_checks" "$(remote_script)")")
fi

if [[ "$JSON" == 1 ]]; then
  printf '%s\n' "$OUT" | python3 -c '
import json, sys
rows = []
for line in sys.stdin:
    parts = line.rstrip("\n").split("\t")
    if len(parts) >= 3:
        rows.append({"kind": parts[0], "check": parts[1], "value": "\t".join(parts[2:])})
print(json.dumps(rows, indent=2))
'
  exit 0
fi

failed=0
printf '\n== verify-live (%s) ==\n' "$TARGET"
printf '%-6s %-8s %-45s %s\n' STATUS KIND CHECK VALUE
while IFS=$'\t' read -r kind check value; do
  [[ -n "${kind:-}" ]] || continue
  status=PASS
  case "$kind" in
    unit) [[ "$value" == "active" ]] || status=FAIL ;;
    port) [[ "$value" == "open" ]] || status=FAIL ;;
    http) [[ "$value" =~ ^[23] ]] || status=FAIL ;;
    gpu|tailscale) status=INFO ;;
  esac
  [[ "$status" == FAIL ]] && failed=1
  printf '%-6s %-8s %-45s %s\n' "$status" "$kind" "$check" "$value"
done <<< "$OUT"
if [[ "$failed" == 1 ]]; then
  printf '\nverify-live: FAILED\n'
  exit 1
fi
printf '\nverify-live: ok\n'
