# Dashboard static page (F9c split): the embedded HTML/CSS/JS served at the
# proxy root. Extracted verbatim from the former config.nix monolith.
# Plain function file (same pattern as modules/home/opencode/providers.nix) —
# imported from config.nix, NOT a module, so it stays out of default.nix imports.
#
# No colour code lives here: the stylesheet and the colour names the inline
# JS/HTML interpolate come from ./theme.nix (`my.services.proxy.dashboard.theme`).
{ cfg, enabledUpstreams, lib, pkgs, theme, ... }:
let
  c = theme.colors;

  # Dashboard HTML page
  dashboardHtml = pkgs.writeText "dashboard.html" ''
    <!DOCTYPE html>
    <html lang="en">
    <head>
      <meta charset="UTF-8">
      <meta name="viewport" content="width=device-width, initial-scale=1.0">
      <title>${cfg.dashboard.title}</title>
      <style>
      ${theme.css}
      </style>
    </head>
    <body>
      <div class="container">
        <h1>${cfg.dashboard.title}</h1>
        <p class="subtitle">${cfg.dashboard.description}</p>
        <div class="grid">
          ${lib.concatStringsSep "\n" (lib.mapAttrsToList (name: u: let displayName = if u.displayName != null then u.displayName else name; in ''
          <a href="${u.path}" class="card">
            <h2>${displayName}</h2>
            <div class="path">${u.path}</div>
          </a>
          '') enabledUpstreams)}
        </div>

        ${lib.optionalString (cfg.dashboard.links != []) ''
        <h2 class="section-title">Direct</h2>
        <div class="grid">
          ${lib.concatStringsSep "\n" (map (l: ''
          <a href="${l.href}" class="card"${lib.optionalString (l.servePort != null) " data-serve-port=\"${toString l.servePort}\""}>
            <h2>${l.label}</h2>
            ${lib.optionalString (l.description != "") ''<div class="desc">${l.description}</div>''}
          </a>
          '') cfg.dashboard.links)}
        </div>
        <script>
        // Same host rule as the opencode section: a card published on the
        // tailnet links to https://<current-host>:<servePort>/, so one
        // dashboard works both from the box and from another tailnet machine.
        (function () {
          var host = window.location.hostname;
          var local = host === 'localhost' || host === '127.0.0.1' || host === '::1';
          if (local) return;
          document.querySelectorAll('a[data-serve-port]').forEach(function (a) {
            a.href = 'https://' + host + ':' + a.dataset.servePort + '/';
          });
        })();
        </script>
        ''}

        ${lib.optionalString cfg.systemMetrics.enable ''
        <h2 class="section-title">System</h2>
        <div class="metrics-grid">
          <div class="metric-card">
            <div class="metric-label">CPU</div>
            <div class="metric-bar-bg"><div id="cpu-bar" class="metric-bar-fill"></div></div>
            <div class="metric-value" id="cpu-value">--</div>
          </div>
          <div class="metric-card">
            <div class="metric-label">Memory</div>
            <div class="metric-bar-bg"><div id="mem-bar" class="metric-bar-fill" style="background:${c.memGradient}"></div></div>
            <div class="metric-value" id="mem-value">--</div>
          </div>
          <div class="metric-card">
            <div class="metric-label">Disk</div>
            <div class="metric-bar-bg"><div id="disk-bar" class="metric-bar-fill" style="background:${c.diskGradient}"></div></div>
            <div class="metric-value" id="disk-value">--</div>
          </div>
        </div>
        <div class="metrics-info" id="metrics-info">
          <span id="metrics-hostname">--</span>
          <span id="metrics-uptime">--</span>
          <span id="metrics-procs">--</span>
          <span id="metrics-load">--</span>
          <span id="metrics-network">--</span>
          <span id="metrics-temps"></span>
          <span id="metrics-latency">--</span>
          <span id="metrics-tailscale">--</span>
          <span id="metrics-ssh">--</span>
        </div>

        <h2 class="section-title">GPU</h2>
        <div class="metrics-grid" id="gpu-cards">
          <div class="oc-empty">Loading…</div>
        </div>

        <h2 class="section-title">Power</h2>
        <div class="metrics-grid" id="power-cards">
          <div class="oc-empty">Loading…</div>
        </div>

        <script>
        function fmtBytes(b) {
          if (b < 1024) return b.toFixed(0) + 'B';
          if (b < 1048576) return (b / 1024).toFixed(1) + 'KB';
          if (b < 1073741824) return (b / 1048576).toFixed(1) + 'MB';
          return (b / 1073741824).toFixed(1) + 'GB';
        }
        function fmtRate(bps) { return fmtBytes(bps) + '/s'; }

        // One poller for the whole page: each section registers a handler via
        // onMetrics() instead of opening its own fetch loop.
        var metricsSubs = [];
        function onMetrics(fn) { metricsSubs.push(fn); }
        function metricsPoll() {
          var t0 = performance.now();
          fetch('/api/metrics/metrics.json').then(function (r) { return r.json(); }).then(function (d) {
            document.getElementById('metrics-latency').textContent = (performance.now() - t0).toFixed(0) + 'ms';
            metricsSubs.forEach(function (fn) { try { fn(d); } catch (e) { console.error(e); } });
          }).catch(function (e) { console.error(e); });
        }

        var prevNet = null;
        function updateSystem(d) {
          var cpuPct = ((d.cpu.total - d.cpu.idle) / d.cpu.total * 100).toFixed(1);
          document.getElementById('cpu-bar').style.width = Math.min(cpuPct, 100) + '%';
          document.getElementById('cpu-value').textContent = cpuPct + '%';

          var memPct = ((d.memory.totalKb - d.memory.availKb) / d.memory.totalKb * 100).toFixed(1);
          document.getElementById('mem-bar').style.width = Math.min(memPct, 100) + '%';
          document.getElementById('mem-value').textContent = memPct + '%';

          var diskPct = (d.disk.used / d.disk.total * 100).toFixed(1);
          document.getElementById('disk-bar').style.width = Math.min(diskPct, 100) + '%';
          document.getElementById('disk-value').textContent = diskPct + '%';

          document.getElementById('metrics-hostname').textContent = d.hostname;
          var up = d.uptime;
          document.getElementById('metrics-uptime').textContent = 'Up ' + Math.floor(up / 86400) + 'd ' +
            Math.floor((up % 86400) / 3600) + 'h ' + Math.floor((up % 3600) / 60) + 'm';
          document.getElementById('metrics-procs').textContent = d.procs + ' procs';
          document.getElementById('metrics-load').textContent = 'Load: ' + d.load['1min'].toFixed(2);

          // Network throughput: per-second rate derived from consecutive
          // cumulative-counter samples (reset on reboot -> clamp at 0).
          var netEl = document.getElementById('metrics-network');
          if (prevNet && d.timestamp > prevNet.t) {
            var dt = d.timestamp - prevNet.t;
            netEl.textContent = 'RX ' + fmtRate(Math.max(0, d.network.rxBytes - prevNet.rx) / dt) +
              ' · TX ' + fmtRate(Math.max(0, d.network.txBytes - prevNet.tx) / dt);
          } else {
            netEl.textContent = 'RX ' + fmtBytes(d.network.rxBytes) + ' · TX ' + fmtBytes(d.network.txBytes);
          }
          prevNet = { t: d.timestamp, rx: d.network.rxBytes, tx: d.network.txBytes };

          // CPU / SSD temperatures from hwmon (max sensor per chip).
          var temps = d.temps || [];
          var findTemp = function (names) {
            for (var i = 0; i < temps.length; i++) {
              if (names.indexOf(temps[i].name) >= 0) return temps[i].tempC;
            }
            return null;
          };
          var parts = [];
          var cpuT = findTemp(['k10temp', 'coretemp', 'zenpower', 'cpu_thermal', 'acpitz']);
          var nvmeT = findTemp(['nvme']);
          if (cpuT != null) parts.push('CPU ' + cpuT + '°C');
          if (nvmeT != null) parts.push('NVMe ' + nvmeT + '°C');
          document.getElementById('metrics-temps').textContent = parts.join(' · ');

          var ts = d.tailscale || {};
          var tsUp = !!ts.up;
          var tsMtu = ts.mtu != null ? ts.mtu : 'n/a';
          var tsExpected = ts.expectedMtu != null ? ts.expectedMtu : null;
          var tsOk = tsExpected == null || ts.mtu === tsExpected;
          var tsEl = document.getElementById('metrics-tailscale');
          var tsInfo = 'TS MTU: ' + tsMtu + ' (' + (tsUp ? 'up' : 'down');
          if (tsExpected != null) { tsInfo += (tsOk ? ' ok' : ' !=' + tsExpected); }
          tsInfo += ')';
          tsEl.textContent = tsInfo;
          tsEl.style.color = tsUp && tsOk ? '${c.success}' : '${c.error}';

          var sshUp = d.ssh && d.ssh.listening;
          var sshEl = document.getElementById('metrics-ssh');
          sshEl.textContent = 'SSH: ' + (sshUp ? 'up' : 'down');
          sshEl.style.color = sshUp ? '${c.success}' : '${c.error}';
        }

        // GPU cards: built once per detected GPU set, then updated in place
        // so the CSS width transitions keep animating between polls.
        var gpuSig = "";
        function gpuCard(g, i) {
          return '<div class="metric-card">' +
            '<div class="metric-label">' + g.name + ' <span style="color:${c.faint}">' + (g.driver || "") + '</span></div>' +
            '<div class="metric-bar-bg"><div id="gpu-' + i + '-bar" class="metric-bar-fill" style="background:${c.gpuGradient}"></div></div>' +
            '<div class="metric-value" id="gpu-' + i + '-value">--</div>' +
            '<div class="metric-bar-bg" style="margin-top:6px"><div id="gpu-' + i + '-mem" class="metric-bar-fill" style="background:${c.gpuMemGradient};opacity:0"></div></div>' +
            '<div style="font-size:0.75rem;color:${c.subtle};margin-top:0.4rem" id="gpu-' + i + '-meta"></div>' +
            '</div>';
        }
        function updateGpus(gpus) {
          var box = document.getElementById('gpu-cards');
          if (!box) return;
          gpus = gpus || [];
          if (!gpus.length) {
            box.innerHTML = '<div class="oc-empty">No GPU detected</div>';
            gpuSig = "";
            return;
          }
          var sig = gpus.map(function (g) { return g.name + '|' + g.driver; }).join(';');
          if (sig !== gpuSig) {
            gpuSig = sig;
            box.innerHTML = gpus.map(gpuCard).join("");
          }
          gpus.forEach(function (g, i) {
            var util = g.utilization == null ? null : Number(g.utilization);
            var bar = document.getElementById('gpu-' + i + '-bar');
            var val = document.getElementById('gpu-' + i + '-value');
            var memBar = document.getElementById('gpu-' + i + '-mem');
            var meta = document.getElementById('gpu-' + i + '-meta');
            if (bar) bar.style.width = (util == null ? 0 : Math.min(util, 100)) + '%';
            if (val) val.textContent = util == null ? 'n/a' : util + '%';
            var pct = (g.memoryTotalMiB && g.memoryUsedMiB != null) ? (g.memoryUsedMiB / g.memoryTotalMiB * 100) : 0;
            if (memBar) {
              memBar.style.width = Math.min(pct, 100) + '%';
              memBar.style.opacity = pct ? '1' : '0';
            }
            var bits = [];
            if (g.memoryTotalMiB && g.memoryUsedMiB != null) bits.push(fmtBytes(g.memoryUsedMiB * 1048576) + ' / ' + fmtBytes(g.memoryTotalMiB * 1048576) + ' VRAM');
            if (g.temperatureC != null) bits.push(g.temperatureC + '°C');
            if (g.powerW != null) bits.push(g.powerW + 'W' + (g.powerLimitW != null ? ' / ' + g.powerLimitW + 'W' : ""));
            if (meta) meta.textContent = bits.join(' · ');
          });
        }

        // Power section: renders the `power` snapshot produced by my.system.power
        // (CPU RAPL, hwmon/GPU sensors, battery). Cards are rebuilt on each poll
        // since the set of sensors/domains varies per host.
        function escHtml(s) {
          return String(s).replace(/[&<>"']/g, function (ch) {
            return ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[ch];
          });
        }
        function fmtW(w) {
          if (w == null) return "n/a";
          var n = Number(w);
          if (isNaN(n)) return "n/a";
          return (n >= 100 ? n.toFixed(0) : n.toFixed(1)) + " W";
        }
        function fmtEnergyJ(j) {
          if (j == null) return "";
          var n = Number(j);
          if (isNaN(n)) return "";
          if (n >= 1000000) return (n / 1000000).toFixed(2) + " MJ";
          if (n >= 1000) return (n / 1000).toFixed(1) + " kJ";
          return n.toFixed(0) + " J";
        }
        function powerCard(title, value, meta) {
          return '<div class="metric-card">' +
            '<div class="metric-label">' + escHtml(title) + '</div>' +
            '<div class="metric-value">' + escHtml(value) + '</div>' +
            (meta ? '<div style="font-size:0.75rem;color:${c.subtle};margin-top:0.4rem">' + meta + '</div>' : "") +
            '</div>';
        }
        function updatePower(d) {
          var box = document.getElementById('power-cards');
          if (!box) return;
          var p = d.power;
          if (!p) {
            box.innerHTML = '<div class="oc-empty">No power telemetry</div>';
            return;
          }
          var cards = [];
          var rapl = p.rapl || [];
          if (p.cpuWatts != null) {
            var cpuMeta = rapl.map(function (r) {
              var s = r.name + " " + fmtW(r.watts);
              if (r.kind === "package" && r.energyJoules != null) {
                s += " (" + fmtEnergyJ(r.energyJoules) + " since boot)";
              }
              return escHtml(s);
            }).join(' · ');
            cards.push(powerCard('CPU package (RAPL)', fmtW(p.cpuWatts), cpuMeta));
          }
          var hw = p.hwmon || [];
          var gpuSensors = hw.filter(function (s) { return s.kind === "gpu"; });
          if (p.gpuWatts != null) {
            var gpuMeta = gpuSensors.map(function (s) {
              var s2 = s.chip + ": " + fmtW(s.watts);
              if (s.capWatts != null) s2 += " / " + fmtW(s.capWatts) + " cap";
              if (s.label) s2 += " (" + s.label + ")";
              return escHtml(s2);
            }).join(' · ');
            cards.push(powerCard('GPU', fmtW(p.gpuWatts), gpuMeta));
          }
          if (p.estimatedTotalWatts != null) {
            cards.push(powerCard('Estimated total', fmtW(p.estimatedTotalWatts), 'CPU + GPU only — no PSU/board sensor'));
          }
          hw.filter(function (s) { return s.kind !== "gpu"; }).forEach(function (s) {
            var smeta = s.capWatts != null ? "cap " + fmtW(s.capWatts) : "";
            if (s.label) smeta = (smeta ? smeta + ' · ' : "") + s.label;
            cards.push(powerCard(s.chip + " " + s.sensor, fmtW(s.watts), escHtml(smeta)));
          });
          (p.batteries || []).forEach(function (b) {
            var bits = [];
            if (b.status) bits.push(b.status);
            if (b.capacityPercent != null) bits.push(b.capacityPercent + "%");
            if (b.energyNowWh != null && b.energyFullWh != null) {
              bits.push(Number(b.energyNowWh).toFixed(1) + " / " + Number(b.energyFullWh).toFixed(1) + " Wh");
            }
            cards.push(powerCard('Battery ' + b.name, fmtW(b.powerW), escHtml(bits.join(' · '))));
          });
          if (!cards.length) {
            box.innerHTML = '<div class="oc-empty">No power sensors detected</div>';
            return;
          }
          box.innerHTML = cards.join("");
        }

        onMetrics(updateSystem);
        onMetrics(function (d) { updateGpus(d.gpus); });
        onMetrics(updatePower);
        metricsPoll();
        setInterval(metricsPoll, 10000);
        </script>
        ''}

        ${lib.optionalString (cfg.systemMetrics.enable && cfg.systemMetrics.opencodeGo.usageJsonFile != null) ''
        <h2 class="section-title">OpenCode Go</h2>
        <div class="metrics-grid">
          <div class="metric-card" style="grid-column: 1 / -1;">
            <div class="metric-label">Go usage</div>
            <div class="metric-bar-bg" style="height:10px"><div id="oc-hero-bar" class="metric-bar-fill"></div></div>
            <div style="display:flex;align-items:baseline;justify-content:space-between;gap:1rem;margin-top:0.4rem;flex-wrap:wrap">
              <div class="metric-value" id="oc-hero-value">--</div>
              <div style="font-size:0.85rem;color:${c.muted}" id="oc-hero-meta">--</div>
            </div>
            <div style="font-size:0.8rem;color:${c.subtle};margin-top:0.25rem" id="oc-hero-pace"></div>
          </div>
          ${lib.concatStringsSep "\n" (map (w: let
            label = if w == "rolling" then "Rolling (5h)" else if w == "weekly" then "Weekly" else "Monthly";
          in ''
          <div class="metric-card">
            <div class="metric-label">${label}</div>
            <div class="metric-bar-bg"><div id="oc-${w}-bar" class="metric-bar-fill"></div></div>
            <div class="metric-value" id="oc-${w}-value">--</div>
            <div style="font-size:0.75rem;color:${c.subtle};margin-top:0.3rem" id="oc-${w}-reset"></div>
          </div>
          '') [ "rolling" "weekly" "monthly" ])}
        </div>
        <script>
        function ocFmtReset(iso) {
          if (!iso) return "";
          var ms = new Date(iso) - Date.now();
          if (isNaN(ms)) return "";
          var mins = Math.max(0, Math.round(ms / 60000));
          var d = Math.floor(mins / 1440), h = Math.floor((mins % 1440) / 60), m = mins % 60;
          if (d > 0) return d + "d " + h + "h";
          return (h > 0 ? h + "h " : "") + m + "m";
        }
        function ocFmtDate(iso) {
          if (!iso) return "";
          var dt = new Date(iso);
          if (isNaN(dt)) return "";
          return dt.toLocaleDateString(undefined, { month: "short", day: "numeric" });
        }
        function ocBarColor(pct) {
          return pct >= 90 ? "${c.error}" : pct >= 70 ? "${c.warning}" : "${c.cpuGradient}";
        }
        function ocUsageUpdate(d) {
          var oc = d.opencodeGo;
          if (!oc) return;
          ["rolling", "weekly", "monthly"].forEach(function (w) {
            var win = oc[w];
            if (!win) return;
            var bar = document.getElementById("oc-" + w + "-bar");
            var val = document.getElementById("oc-" + w + "-value");
            var reset = document.getElementById("oc-" + w + "-reset");
            if (!bar || !val) return;
            var pct = Number(win.percent);
            if (isNaN(pct)) pct = 0;
            bar.style.width = Math.min(pct, 100) + "%";
            bar.style.background = ocBarColor(pct);
            val.textContent = pct + "% used";
            if (reset) {
              var bits = [];
              if (win.resetsAt) bits.push("Resets in " + ocFmtReset(win.resetsAt));
              if (win.status && win.status !== "ok") bits.push(win.status);
              reset.textContent = bits.join(" · ");
            }
          });
          var m = oc.monthly || {};
          var mp = Number(m.percent);
          if (isNaN(mp)) mp = 0;
          var hbar = document.getElementById("oc-hero-bar");
          var hval = document.getElementById("oc-hero-value");
          var hmeta = document.getElementById("oc-hero-meta");
          var hpace = document.getElementById("oc-hero-pace");
          if (hbar) { hbar.style.width = Math.min(mp, 100) + "%"; hbar.style.background = ocBarColor(mp); }
          if (hval) hval.textContent = mp + "% used";
          if (hmeta) {
            var meta = [];
            if (m.resetsAt) meta.push("Renews " + ocFmtDate(m.resetsAt) + " · resets in " + ocFmtReset(m.resetsAt));
            if (oc.fetchedAt) meta.push("Updated " + new Date(oc.fetchedAt).toLocaleTimeString());
            hmeta.textContent = meta.join("  ");
          }
          if (hpace) {
            // Rough pace hint only when monthly reset is known; avoids inventing history.
            if (m.resetsAt) {
              var remainMs = new Date(m.resetsAt) - Date.now();
              var remainDays = remainMs / 86400000;
              if (remainDays > 0 && mp > 0 && mp < 100) {
                var left = 100 - mp;
                hpace.textContent = left.toFixed(1) + "% headroom over ~" + remainDays.toFixed(1) + " days";
              } else if (mp >= 100) {
                hpace.textContent = "Monthly limit reached";
              } else {
                hpace.textContent = "";
              }
            } else {
              hpace.textContent = "";
            }
          }
        }
        // Register with the shared poller defined in the System section —
        // the whole page now makes one metrics.json request per interval.
        onMetrics(ocUsageUpdate);
        </script>
        ''}

        ${lib.optionalString (cfg.dashboard.opencode != []) ''
        <h2 class="section-title">OpenCode</h2>
        <div class="grid">
          ${lib.concatStringsSep "\n" (map (i: ''
          <div class="oc-instance" data-api="${i.apiPath}" data-href="${i.href}"${lib.optionalString (i.servePort != null) " data-serve-port=\"${toString i.servePort}\""} data-directory="${i.directory}">
            <a href="${i.href}" class="card">
              <h2>opencode · ${i.label}</h2>
              <div class="path">${i.directory}</div>
            </a>
            <div class="oc-sessions"><span class="oc-empty">Loading sessions…</span></div>
          </div>
          '') cfg.dashboard.opencode)}
        </div>
        <script>
        // Live opencode session list per instance. Sessions are fetched through a
        // same-origin Caddy handle (apiPath) so it works over both http/https;
        // each session deep-links into the web UI via the legacy
        // /<base64(directory)>/session/<id> route.
        //
        // UI links: when the instance is exposed on the tailnet (servePort set)
        // and the dashboard is viewed via the tailnet hostname, link to
        // https://<current-host>:<servePort>/; otherwise fall back to the direct
        // href (http://localhost:<backend port>/).
        function ocUiLink(inst) {
          var host = window.location.hostname;
          var local = host === 'localhost' || host === '127.0.0.1' || host === '::1';
          if (!local && inst.dataset.servePort) {
            return 'https://' + host + ':' + inst.dataset.servePort + '/';
          }
          return inst.dataset.href;
        }
        document.querySelectorAll('.oc-instance').forEach(function (inst) {
          var api = inst.dataset.api;
          var ui = ocUiLink(inst);
          var dirB64 = btoa(inst.dataset.directory);
          var box = inst.querySelector('.oc-sessions');
          var card = inst.querySelector('a.card');
          card.href = ui;
          fetch(api + '/session').then(function (r) {
            if (!r.ok) throw new Error('status ' + r.status);
            return r.json();
          }).then(function (d) {
            var list = Array.isArray(d) ? d : ((d && (d.sessions || d.data)) || []);
            if (!list.length) {
              box.innerHTML = '<span class="oc-empty">No sessions</span>';
              return;
            }
            box.innerHTML = list.slice(0, 10).map(function (s) {
              var title = s.title || s.id || '(untitled)';
              return '<a class="oc-session" href="' + ui + '/' + dirB64 + '/session/' + s.id + '">' + title + '</a>';
            }).join("");
          }).catch(function (e) {
            box.innerHTML = '<span class="oc-empty">Sessions unavailable (' + e.message + ')</span>';
          });
        });
        </script>
        ''}

        ${lib.optionalString cfg.dashboard.minecraft.enable ''
        <h2 class="section-title">Minecraft</h2>
        <div class="metrics-grid" id="minecraft-servers">
          <div class="oc-empty">Loading…</div>
        </div>
        <script>
        // Minecraft server management: live status + start/stop/restart toggles.
        // Backed by the minecraft-server module's management API (proxied at
        // dashboard.minecraft.apiPath), which reports per-server systemd state,
        // players, and uptime, and accepts start/stop/restart POSTs.
        var mcApi = '${cfg.dashboard.minecraft.apiPath}';
        function mcCard(s) {
          var ok = s.active;
          var state = ok ? 'online' : 'offline';
          var pill = '<span style="display:inline-block;width:10px;height:10px;border-radius:50%;background:' + (ok ? '${c.success}' : '${c.error}') + ';margin-right:6px"></span>';
          var btn = function (a, label) {
            return '<button data-mc-action="' + a + '" data-mc-name="' + s.name + '" style="padding:4px 12px;margin-right:6px;border-radius:6px;border:1px solid ${c.border};background:${c.surfaceSunken};color:${c.foreground};cursor:pointer">' + label + '</button>';
          };
          return '<div class="metric-card">' +
            '<div class="metric-label">' + pill + s.name + ' · ' + state + '</div>' +
            '<div class="metric-value">' + (s.players != null ? s.players + ' players' : '—') + '</div>' +
            '<div class="metrics-info">' + (s.uptime ? 'up ' + s.uptime : "") + '</div>' +
            '<div style="margin-top:10px">' +
              btn('start', 'Start') + btn('stop', 'Stop') + btn('restart', 'Restart') +
              (s.console ? '<a href="' + s.console + '" style="padding:4px 12px;border-radius:6px;border:1px solid ${c.border};background:${c.surfaceSunken};color:${c.accent};text-decoration:none">Console</a>' : "") +
            '</div></div>';
        }
        function mcRefresh() {
          fetch(mcApi + '/status').then(function (r) { return r.json(); }).then(function (d) {
            var servers = Array.isArray(d) ? d : (d && d.servers ? d.servers : []);
            var box = document.getElementById('minecraft-servers');
            if (!servers.length) { box.innerHTML = '<div class="oc-empty">No servers configured</div>'; return; }
            box.innerHTML = servers.map(mcCard).join("");
          }).catch(function (e) {
            document.getElementById('minecraft-servers').innerHTML = '<div class="oc-empty">Unavailable (' + e.message + ')</div>';
          });
        }
        document.addEventListener('click', function (ev) {
          var el = ev.target.closest('[data-mc-action]');
          if (!el) return;
          var name = el.dataset.mcName, action = el.dataset.mcAction;
          fetch(mcApi + '/' + name + '/' + action, { method: 'POST' }).then(function (r) {
            setTimeout(mcRefresh, 1500);
          }).catch(function (e) { console.error(e); });
        });
        mcRefresh();
        setInterval(mcRefresh, 10000);
        </script>
        ''}

        ${lib.optionalString cfg.dashboard.projectzomboid.enable ''
        <h2 class="section-title">Project Zomboid</h2>
        <div class="metrics-grid" id="pz-servers">
          <div class="oc-empty">Loading…</div>
        </div>
        <script>
        // Project Zomboid server management: live status + start/stop/restart,
        // plus a link to each server's ttyd console. Backed by the
        // projectzomboid-server module's management API (proxied at
        // dashboard.projectzomboid.apiPath), which reports per-server systemd
        // state, uptime and memory, and accepts start/stop/restart POSTs.
        //
        // No player count: PZ's dedicated server exposes none without RCON, and
        // the console link is the honest answer for "who is on".
        var pzApi = '${cfg.dashboard.projectzomboid.apiPath}';
        function pzDuration(sec) {
          if (sec == null) return "";
          var d = Math.floor(sec / 86400), h = Math.floor((sec % 86400) / 3600), m = Math.floor((sec % 3600) / 60);
          return d ? d + 'd ' + h + 'h' : h ? h + 'h ' + m + 'm' : m + 'm';
        }
        function pzBytes(b) {
          if (b == null) return '—';
          var g = b / 1073741824;
          return g >= 1 ? g.toFixed(1) + ' GiB' : (b / 1048576).toFixed(0) + ' MiB';
        }
        function pzCard(s) {
          var pill = '<span style="display:inline-block;width:10px;height:10px;border-radius:50%;background:' + (s.active ? '${c.success}' : '${c.error}') + ';margin-right:6px"></span>';
          var btn = function (a, label) {
            return '<button data-pz-action="' + a + '" data-pz-name="' + s.name + '" style="padding:4px 12px;margin-right:6px;border-radius:6px;border:1px solid ${c.border};background:${c.surfaceSunken};color:${c.foreground};cursor:pointer">' + label + '</button>';
          };
          return '<div class="metric-card">' +
            '<div class="metric-label">' + pill + s.name + ' · ' + s.state + '</div>' +
            '<div class="metric-value">' + pzBytes(s.memory) + '</div>' +
            '<div class="metrics-info">' + (s.uptime ? 'up ' + pzDuration(s.uptime) : "") + '</div>' +
            '<div style="margin-top:10px">' +
              btn('start', 'Start') + btn('stop', 'Stop') + btn('restart', 'Restart') +
              (s.console ? '<a href="' + s.console + '" style="padding:4px 12px;border-radius:6px;border:1px solid ${c.border};background:${c.surfaceSunken};color:${c.accent};text-decoration:none">Console</a>' : "") +
            '</div></div>';
        }
        function pzRefresh() {
          fetch(pzApi + '/status').then(function (r) { return r.json(); }).then(function (d) {
            var servers = Array.isArray(d) ? d : [];
            var box = document.getElementById('pz-servers');
            if (!servers.length) { box.innerHTML = '<div class="oc-empty">No servers configured</div>'; return; }
            box.innerHTML = servers.map(pzCard).join("");
          }).catch(function (e) {
            document.getElementById('pz-servers').innerHTML = '<div class="oc-empty">Unavailable (' + e.message + ')</div>';
          });
        }
        document.addEventListener('click', function (ev) {
          var el = ev.target.closest('[data-pz-action]');
          if (!el) return;
          fetch(pzApi + '/' + el.dataset.pzName + '/' + el.dataset.pzAction, { method: 'POST' })
            .then(function () { setTimeout(pzRefresh, 2000); }).catch(function (e) { console.error(e); });
        });
        pzRefresh();
        setInterval(pzRefresh, 10000);
        </script>
        ''}

        <p class="footer"><script>document.write(window.location.host)</script></p>
      </div>
    </body>
    </html>
  '';

  dashboardDir = pkgs.runCommand "dashboard" { } ''
    mkdir -p $out
    cp ${dashboardHtml} $out/index.html
  '';
in
{
  # Buildable dashboard directory (index.html) for the Caddyfile file_server.
  inherit dashboardDir;
}
