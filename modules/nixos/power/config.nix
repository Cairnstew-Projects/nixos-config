{ config, lib, pkgs, ... }:
let
  cfg = config.my.system.power;
  collector = import ./collector.nix { inherit config lib pkgs; };
in
{
  config = lib.mkIf cfg.enable {
    # `sudo power-metrics` runs the same collector the timer uses and writes
    # cfg.metricsFile (useful for manual inspection / debugging).
    environment.systemPackages = [ collector ];
  };
}
