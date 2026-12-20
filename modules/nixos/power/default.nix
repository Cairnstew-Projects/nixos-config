{ lib, ... }:
{
  imports = [
    ./options.nix
    ./config.nix
    ./hardware.nix
    ./services.nix
    ./tests.nix
  ];
}
