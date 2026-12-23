{ config, lib, pkgs, ... }:

let
  cfg = config.my.services.spotify;

  # Spotify Soloist binds a random TCP port (its zeroconf pairing/HTTP endpoint)
  # on every start and advertises it via mDNS; Spotify's app then connects back
  # to that port for the one-time login handshake. Static allowedTCPPorts cannot
  # cover a port that changes per launch, so this tiny root service mirrors the
  # currently listening 0.0.0.0:<port> sockets owned by `soloist` into a
  # firewall chain. It re-syncs every few seconds and repairs itself after a
  # firewall reload (nixos-fw chain is flushed/rebuilt by firewall.service).
  soloistFirewall = pkgs.writeShellApplication {
    name = "spotify-soloist-firewall";
    runtimeInputs = [
      config.networking.firewall.package
      pkgs.iproute2
      pkgs.gawk
      pkgs.coreutils
    ];
    text = ''
      chain="SPOTIFY_SOLOIST"

      while true; do
        if iptables -w -S nixos-fw >/dev/null 2>&1; then
          iptables -w -N "$chain" 2>/dev/null || true
          if ! iptables -w -C nixos-fw -j "$chain" >/dev/null 2>&1; then
            iptables -w -I nixos-fw 1 -j "$chain"
          fi
          iptables -w -F "$chain"

          ports="$(ss -tlnpH 2>/dev/null \
            | awk '/"soloist"/ && $4 ~ /^(0\.0\.0\.0|\*|\[::\]):/ { n = split($4, a, ":"); print a[n] }' \
            | sort -u)"

          while IFS= read -r port; do
            [[ -n "$port" ]] || continue
            for source in 10.0.0.0/8 172.16.0.0/12 192.168.0.0/16 100.64.0.0/10; do
              iptables -w -A "$chain" -s "$source" -p tcp --dport "$port" \
                -m comment --comment "spotify-soloist pairing" -j nixos-fw-accept
            done
          done <<< "$ports"
        fi
        sleep 5
      done
    '';
  };
in
{
  # Renamed from my.programs.spotify (was: firewall shim) — my.services.spotify
  options.my.services.spotify = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Open firewall ports for Spotify local discovery and sync (package installed via home-manager)";
    };
  };

  config = lib.mkIf cfg.enable {
    # Local files sync
    networking.firewall.allowedTCPPorts = [
      57621
    ];

    # Spotify Connect / Google Cast discovery (mDNS)
    networking.firewall.allowedUDPPorts = [
      5353
    ];

    # Soloist's random pairing/HTTP port (see soloistFirewall above).
    systemd.services.spotify-soloist-firewall = lib.mkIf config.networking.firewall.enable {
      description = "Allow LAN access to Spotify Soloist's dynamic pairing port";
      after = [ "firewall.service" ];
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        ExecStart = "${soloistFirewall}/bin/spotify-soloist-firewall";
        Restart = "always";
        RestartSec = 5;
      };
    };
  };
}
