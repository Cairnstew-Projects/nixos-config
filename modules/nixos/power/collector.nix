{ config, lib, pkgs }:
let
  cfg = config.my.system.power;
  jq = lib.getExe pkgs.jq;
in
pkgs.writeShellApplication {
  name = "power-metrics";
  runtimeInputs = with pkgs; [ coreutils gawk jq ];
  text = ''
    set -euo pipefail

    output=${lib.escapeShellArg cfg.metricsFile}
    sample_seconds=${lib.escapeShellArg (toString cfg.sampleSeconds)}

    mkdir -p "$(dirname "$output")"
    workdir="$(mktemp -d)"
    trap 'rm -rf "$workdir"' EXIT
    rapl_jsonl="$workdir/rapl.jsonl"
    hwmon_jsonl="$workdir/hwmon.jsonl"
    battery_jsonl="$workdir/battery.jsonl"
    : > "$rapl_jsonl"
    : > "$hwmon_jsonl"
    : > "$battery_jsonl"

    num_or_null() {
      case "$1" in
        ""|*[!0-9.eE+-]*) printf 'null' ;;
        *) printf '%s' "$1" ;;
      esac
    }

    # ── CPU RAPL (powercap) ────────────────────────────────────────────────
    # Intel and AMD Zen expose package/core energy counters through the
    # kernel's intel-rapl powercap class (microjoules). Sample every domain
    # over sample_seconds and derive average watts from the energy delta.
    rapl_dirs=()
    rapl_before=()
    t0=$(date +%s%N)
    for f in /sys/class/powercap/intel-rapl*/energy_uj /sys/class/powercap/amd-rapl*/energy_uj; do
      if [ ! -r "$f" ]; then continue; fi
      v=$(cat "$f" 2>/dev/null || true)
      case "$v" in
        ""|*[!0-9]*) continue ;;
      esac
      rapl_dirs+=("$(dirname "$f")")
      rapl_before+=("$v")
    done
    if [ "''${#rapl_dirs[@]}" -gt 0 ]; then
      sleep "$sample_seconds"
    fi
    t1=$(date +%s%N)
    for i in "''${!rapl_dirs[@]}"; do
      d="''${rapl_dirs[$i]}"
      after=$(cat "$d/energy_uj" 2>/dev/null || true)
      case "$after" in
        ""|*[!0-9]*) continue ;;
      esac
      max_range=$(cat "$d/max_energy_range_uj" 2>/dev/null || true)
      case "$max_range" in
        ""|*[!0-9]*) max_range=0 ;;
      esac
      before="''${rapl_before[$i]}"
      delta=$(( after - before ))
      if [ "$delta" -lt 0 ] && [ "$max_range" -gt 0 ]; then
        delta=$(( max_range - before + after ))
      fi
      if [ "$delta" -lt 0 ]; then delta=0; fi
      name=$(cat "$d/name" 2>/dev/null || basename "$d")
      kind=domain
      case "$name" in
        package*) kind=package ;;
        core*) kind=core ;;
        uncore*) kind=uncore ;;
        dram*) kind=dram ;;
        psys*) kind=psys ;;
      esac
      watts=$(awk -v d="$delta" -v ns="$((t1 - t0))" 'BEGIN { dt = ns / 1e9; if (dt <= 0) dt = 1; printf "%.2f", (d / 1000000) / dt }')
      energy_j=$(awk -v u="$after" 'BEGIN { printf "%.3f", u / 1000000 }')
      if [ "$max_range" -gt 0 ]; then
        max_j="$(awk -v u="$max_range" 'BEGIN { printf "%.3f", u / 1000000 }')"
      else
        max_j=null
      fi
      "${jq}" -n \
        --arg domain "$(basename "$d")" \
        --arg name "$name" \
        --arg kind "$kind" \
        --argjson watts "$watts" \
        --argjson energyJoules "$energy_j" \
        --argjson maxEnergyJoules "$max_j" \
        '{ domain: $domain, name: $name, kind: $kind, watts: $watts,
           energyJoules: $energyJoules, maxEnergyJoules: $maxEnergyJoules }' \
        >> "$rapl_jsonl"
    done

    # ── hwmon power sensors ────────────────────────────────────────────────
    # Every hwmon chip exposing power*_average / power*_input (µW per the
    # hwmon ABI). GPUs (amdgpu/nvidia/nouveau/i915/xe) are tagged kind=gpu;
    # other chips are reported as kind=other. Prefer *_average over *_input.
    emit_hwmon() {
      local chip="$1" kind="$2" file="$3" suffix="$4"
      local base sensor raw cap cap_json label watts cap_w
      base="''${file%_"$suffix"}"
      sensor=$(basename "$base")
      raw=$(cat "$file" 2>/dev/null || true)
      case "$raw" in
        ""|*[!0-9]*) return 0 ;;
      esac
      cap=$(cat "''${base}_cap" 2>/dev/null || true)
      cap_json="$(num_or_null "$cap")"
      label=$(cat "''${base}_label" 2>/dev/null || true)
      watts=$(awk -v u="$raw" 'BEGIN { printf "%.2f", u / 1000000 }')
      if [ "$cap_json" = null ]; then
        cap_w=null
      else
        cap_w="$(awk -v u="$cap_json" 'BEGIN { printf "%.2f", u / 1000000 }')"
      fi
      "${jq}" -n \
        --arg chip "$chip" --arg sensor "$sensor" --arg kind "$kind" --arg label "$label" \
        --argjson watts "$watts" --argjson capWatts "$cap_w" \
        '{ chip: $chip, sensor: $sensor, kind: $kind, label: $label,
           watts: $watts, capWatts: $capWatts }' \
        >> "$hwmon_jsonl"
    }


    for hw in /sys/class/hwmon/hwmon*; do
      if [ ! -r "$hw/name" ]; then continue; fi
      chip=$(cat "$hw/name" 2>/dev/null || true)
      if [ -z "$chip" ]; then continue; fi
      kind=other
      case "$chip" in
        amdgpu|nvidia*|nouveau|i915|xe) kind=gpu ;;
      esac
      for f in "$hw"/power*_average; do
        if [ ! -r "$f" ]; then continue; fi
        emit_hwmon "$chip" "$kind" "$f" average
      done
      for f in "$hw"/power*_input; do
        if [ ! -r "$f" ]; then continue; fi
        base="''${f%_input}"
        if [ -r "''${base}_average" ]; then continue; fi
        emit_hwmon "$chip" "$kind" "$f" input
      done
    done

    # NVIDIA GPUs report power only through nvidia-smi (no hwmon node).
    nv_smi=/run/current-system/sw/bin/nvidia-smi
    if [ -x "$nv_smi" ]; then
      nv_out=$(timeout 5 "$nv_smi" --query-gpu=index,name,power.draw,power.limit --format=csv,noheader,nounits 2>/dev/null || true)
      while IFS= read -r line; do
        if [ -z "$line" ]; then continue; fi
        IFS=',' read -r nv_idx nv_name nv_power nv_limit _ <<< "$line"
        nv_name=$(printf '%s' "$nv_name" | awk '{$1=$1};1')
        nv_idx=$(printf '%s' "$nv_idx" | tr -d ' ')
        nv_w=$(num_or_null "$(printf '%s' "$nv_power" | tr -d ' ')")
        nv_cap=$(num_or_null "$(printf '%s' "$nv_limit" | tr -d ' ')")
        "${jq}" -n \
          --arg chip "nvidia" --arg sensor "gpu$nv_idx" --arg kind "gpu" \
          --arg label "$nv_name" --argjson watts "$nv_w" --argjson capWatts "$nv_cap" \
          '{ chip: $chip, sensor: $sensor, kind: $kind, label: $label,
             watts: $watts, capWatts: $capWatts }' \
          >> "$hwmon_jsonl"
      done <<< "$nv_out"
    fi

    # ── Battery (laptops; no BAT* nodes on desktops) ───────────────────────
    for bat in /sys/class/power_supply/BAT*; do
      if [ ! -d "$bat" ] || [ ! -r "$bat/status" ]; then continue; fi
      bname=$(basename "$bat")
      bstatus=$(cat "$bat/status" 2>/dev/null || true)
      bcap=$(num_or_null "$(cat "$bat/capacity" 2>/dev/null || true)")
      bpower=$(cat "$bat/power_now" 2>/dev/null || true)
      case "$bpower" in
        ""|*[!0-9]*) bpower="" ;;
      esac
      if [ -z "$bpower" ]; then
        bcur=$(cat "$bat/current_now" 2>/dev/null || true)
        bvolt=$(cat "$bat/voltage_now" 2>/dev/null || true)
        case "$bcur" in ""|*[!0-9]*) bcur="" ;; esac
        case "$bvolt" in ""|*[!0-9]*) bvolt="" ;; esac
        if [ -n "$bcur" ] && [ -n "$bvolt" ]; then
          # µA × µV = pW, scaled to µW to match power_now.
          bpower=$(awk -v i="$bcur" -v u="$bvolt" 'BEGIN { printf "%.0f", (i / 1000000) * (u / 1000000) * 1000000 }')
        fi
      fi
      if [ -n "$bpower" ]; then
        bwatts=$(awk -v u="$bpower" 'BEGIN { printf "%.2f", u / 1000000 }')
      else
        bwatts=null
      fi
      enow=$(cat "$bat/energy_now" 2>/dev/null || true)
      efull=$(cat "$bat/energy_full" 2>/dev/null || true)
      case "$enow" in ""|*[!0-9]*) enow="" ;; esac
      case "$efull" in ""|*[!0-9]*) efull="" ;; esac
      if [ -n "$enow" ] && [ -n "$efull" ]; then
        enow_wh=$(awk -v u="$enow" 'BEGIN { printf "%.3f", u / 1000000 }')
        efull_wh=$(awk -v u="$efull" 'BEGIN { printf "%.3f", u / 1000000 }')
      else
        enow_wh=null
        efull_wh=null
      fi
      "${jq}" -n \
        --arg name "$bname" --arg status "$bstatus" \
        --argjson capacityPercent "$bcap" --argjson powerW "$bwatts" \
        --argjson energyNowWh "$enow_wh" --argjson energyFullWh "$efull_wh" \
        '{ name: $name, status: $status, capacityPercent: $capacityPercent,
           powerW: $powerW, energyNowWh: $energyNowWh, energyFullWh: $energyFullWh }' \
        >> "$battery_jsonl"
    done

    # ── Assemble snapshot ──────────────────────────────────────────────────
    # cpuWatts = sum of RAPL package domains; gpuWatts = sum of gpu-tagged
    # hwmon/NVIDIA entries; estimatedTotalWatts = CPU + GPU only (desktops
    # have no PSU/board input-power sensor, so it is a lower bound).
    ts=$(date +%s)
    "${jq}" -n \
      --argjson ts "$ts" \
      --slurpfile rapl "$rapl_jsonl" \
      --slurpfile hwmon "$hwmon_jsonl" \
      --slurpfile batteries "$battery_jsonl" \
      '
        ($rapl | map(select(.kind == "package") | .watts) | add) as $cpuW |
        ($hwmon | map(select(.kind == "gpu") | .watts) | add) as $gpuW |
        {
          timestamp: $ts,
          rapl: $rapl,
          hwmon: $hwmon,
          batteries: $batteries,
          cpuWatts: $cpuW,
          gpuWatts: $gpuW,
          estimatedTotalWatts: (
            if ($cpuW != null) or ($gpuW != null)
            then (($cpuW // 0) + ($gpuW // 0))
            else null
            end
          )
        }
      ' > "$output.tmp"
    mv "$output.tmp" "$output"
  '';
}
