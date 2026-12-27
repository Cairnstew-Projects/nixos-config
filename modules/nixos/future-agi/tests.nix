{ config, lib, pkgs, ... }:
let
  cfg = config.my.services.future-agi;

  requiredSecrets = [
    "futureagi-secret-key"
    "futureagi-id-token-secret"
    "futureagi-integration-encryption-key"
    "futureagi-redis-password"
    "futureagi-pg-password"
    "futureagi-ch-password"
    "futureagi-code-executor-token"
    "futureagi-minio-root-password"
    "futureagi-property-catalog-password"
    "futureagi-property-catalog-consumer-password"
  ];

  missingSecrets = builtins.filter (n: !(lib.hasAttr n config.age.secrets)) requiredSecrets;
in
{
  assertions = [
    {
      assertion = !cfg.enable || cfg.dataDir != "";
      message = "my.services.future-agi.dataDir must not be empty.";
    }
    {
      assertion = !cfg.enable || cfg.port > 0;
      message = "my.services.future-agi.port must be a valid port number.";
    }
    {
      assertion = !cfg.enable || cfg.apiPort > 0;
      message = "my.services.future-agi.apiPort must be a valid port number.";
    }
    {
      assertion = !cfg.enable || cfg.gatewayPort > 0;
      message = "my.services.future-agi.gatewayPort must be a valid port number.";
    }
    {
      assertion = !cfg.enable || cfg.version != "";
      message = "my.services.future-agi.version must not be empty.";
    }
    {
      assertion = !cfg.enable || cfg.image != "";
      message = "my.services.future-agi.image must not be empty.";
    }
    {
      assertion = !cfg.enable || cfg.network.name != "";
      message = "my.services.future-agi.network.name must not be empty.";
    }
    {
      assertion = !cfg.enable || cfg.adminEmail == null || cfg.adminName != "";
      message = "my.services.future-agi.adminName must be set when adminEmail is set.";
    }
    {
      assertion = !cfg.enable || cfg.adminEmail == null || lib.hasInfix "@" cfg.adminEmail;
      message = "my.services.future-agi.adminEmail must look like an email address (or be null).";
    }
    {
      assertion = !cfg.enable || cfg.adminEmail == null || lib.hasAttr cfg.adminPasswordSecret config.age.secrets;
      message = "my.services.future-agi.adminPasswordSecret '${cfg.adminPasswordSecret}' is not in the agenix secrets for this host.";
    }
    {
      assertion = !cfg.enable || missingSecrets == [ ];
      message = "my.services.future-agi requires agenix secrets on this host: ${lib.concatStringsSep ", " missingSecrets}";
    }
  ];

  # Manual smoke test: systemctl start future-agi-smoke-test
  systemd.services.future-agi-smoke-test = lib.mkIf cfg.enable {
    description = "Smoke test for Future AGI (API health + UI root)";
    serviceConfig.Type = "oneshot";
    script = ''
      set -euo pipefail
      ${pkgs.curl}/bin/curl -fsS "http://127.0.0.1:${toString cfg.apiPort}/health/" > /dev/null
      ${pkgs.curl}/bin/curl -fsS "http://127.0.0.1:${toString cfg.port}/" > /dev/null
      echo "Future AGI UI and API reachable."
    '';
  };
}
