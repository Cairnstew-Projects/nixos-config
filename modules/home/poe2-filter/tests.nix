{ config, lib, pkgs, ... }:

let
  cfg = config.my.programs.poe2Filter;
in
{
  # ── L0: Nix assertions ────────────────────────────────────────────────────
  assertions = [
    {
      assertion = cfg.enable -> pkgs.stdenv.hostPlatform.isLinux;
      message = ''
        my.programs.poe2Filter only ships an x86_64-linux AppImage; it cannot be
        enabled on ${pkgs.stdenv.hostPlatform.system}.
      '';
    }
  ];
}
