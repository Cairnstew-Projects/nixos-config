{ config, lib, ... }:
let
  cfg = config.my.system.power;
in
{
  assertions = [
    {
      assertion = !cfg.enable || cfg.interval >= 1;
      message = "my.system.power.interval must be at least 1 second.";
    }
    {
      assertion = !cfg.enable || (cfg.sampleSeconds > 0 && cfg.sampleSeconds < cfg.interval);
      message = "my.system.power.sampleSeconds must be greater than 0 and less than interval.";
    }
    {
      assertion = !cfg.enable || lib.hasPrefix "/run/" cfg.metricsFile;
      message = "my.system.power.metricsFile must be a runtime path under /run/ (never a Nix store path).";
    }
  ];
}
