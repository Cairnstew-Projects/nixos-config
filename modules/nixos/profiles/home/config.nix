# modules/nixos/profiles/home/config.nix
# Enable-logic for home-level profiles.
# Extracted from default.nix so default.nix is a pure import manifest (F5).
# Logic is behavior-identical to the original; moved comments are retained.
{ config, flake, lib, pkgs, ... }:
let
  cfg = config.my.homeProfiles;
  inherit (flake.config.me) username;
in
{
  # Apply home profiles to the user's home-manager configuration
  # This only works when home-manager is enabled for the user
  config.home-manager.users.${username}.my.programs = lib.mkIf config.my.homeManager.enable (lib.mkMerge [
    # Common profile
    (lib.mkIf cfg.common.enable {
      bash.enable = lib.mkDefault true;
      zsh.enable = lib.mkDefault true;
      direnv.enable = lib.mkDefault true;
      gh.enable = lib.mkDefault true;
      ghostty.enable = lib.mkDefault true;
      just.enable = lib.mkDefault true;
      yazi.enable = lib.mkDefault true;
      superfile.enable = lib.mkDefault true;
    })

    # Desktop profile
    (lib.mkIf cfg.desktop.enable {
      discord.enable = lib.mkDefault true;
      spotify = {
        enable = lib.mkDefault true;
        player = {
          enable = lib.mkDefault true;
          upvote.enable = lib.mkDefault true;
          credentialsFile = lib.mkIf (config.age.secrets ? "spotify-cred")
            (lib.mkDefault config.age.secrets."spotify-cred".path);
        };
      };
      # Firefox is off by default everywhere: Helium (enabled by
      # my.profiles.workstation for every workstation host) is the browser in
      # use. Opt back in per host with
      # `my.homeManager.extraConfig.my.programs.firefox.enable = true;`.
      firefox = {
        enable = lib.mkDefault false;
        extensions = lib.mkDefault [ "ublock-origin" "1password" "ai-exporter" ];
      };
      # qutebrowser has no extension API; the module wires the 1Password CLI
      # userscript instead (plus the Google sign-in User-Agent fix).
      qutebrowser.enable = lib.mkDefault true;
      obsidian.enable = lib.mkDefault true;
      "obs-studio".enable = lib.mkDefault true;
      # Record → clip workflow: LosslessCut trims without re-encoding,
      # Shotcut handles the real edits (both Qt6/MLT, no KDE Frameworks).
      losslesscut.enable = lib.mkDefault true;
      shotcut.enable = lib.mkDefault true;
      thunderbird.enable = lib.mkDefault true;
      thunderbird.email = lib.mkDefault flake.config.me.email;
      thunderbird.username = lib.mkDefault username;
      vscode.enable = lib.mkDefault true;
      # Program trio consolidated from per-host extraConfig (recon D2/D3) —
      # was duplicated verbatim in desktop/default.nix + laptop/default.nix.
      localsend.enable = lib.mkDefault true;
      "whatsapp-electron".enable = lib.mkDefault true;
      "youtube-music".enable = lib.mkDefault true;
      # direnv spotify secretFiles consolidated from per-host extraConfig
      # (recon D2/D3); guarded on the secret existing on this host.
      direnv.secretFiles.spotify = lib.mkIf (config.age.secrets ? "spotify-cred") {
        paths = {
          SPOTIFY_CRED = lib.mkDefault config.age.secrets."spotify-cred".path;
        };
      };
    })

    # Development profile
    (lib.mkIf cfg.development.enable {
      cudatext.enable = lib.mkDefault true;
      # VS Code is the primary editor (Remote-SSH into the tailnet). Zed stays
      # available but off by default: opt back in per host with
      # `my.programs."zed-editor".enable = true`.
      vscode.enable = lib.mkDefault true;
      obsidian.enable = lib.mkDefault true;
      opencode.commands.godot-refine = ../../../home/opencode/commands/godot-refine.md;
    })

    # Server profile (minimal GUI)
    (lib.mkIf cfg.server.enable {
      # Minimal GUI apps for server
      firefox.enable = lib.mkDefault false;
      vscode.enable = lib.mkDefault true; # May want to edit configs
    })

    # Minimal profile
    (lib.mkIf cfg.minimal.enable {
      bash.enable = lib.mkDefault true;
      # Everything else disabled
    })

    # Balatro home-profile block removed — dead (the profile option was never
    # assigned; real enablement is my.programs.balatro) — G14
  ]);
}
