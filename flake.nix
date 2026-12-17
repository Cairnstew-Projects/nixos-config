{
  description = "Sean Cairns's NixOS / nix-darwin / Home Manager configuration";

  inputs = {
    flake-parts.url = "github:hercules-ci/flake-parts";

    # Principle inputs

    # RETARDED POLITICAL UPSTREAM BREAKS CACHE OFTEN
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";
    nixpkgs-stable.url = "github:NixOS/nixpkgs/nixos-25.11";


    home-manager.url = "github:nix-community/home-manager";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";
    stylix.url = "github:nix-community/stylix";
    stylix.inputs.nixpkgs.follows = "nixpkgs";
    nixos-unified.url = "github:srid/nixos-unified";
    disko.url = "github:nix-community/disko";
    disko.inputs.nixpkgs.follows = "nixpkgs";
    agenix.url = "github:ryantm/agenix";
    agenix.inputs.nixpkgs.follows = "nixpkgs"; # reduce nixpkgs duplication (M5)
    agenix-manager.url = "github:Cairnstew/agenix-manager";
    agenix-manager.inputs.nixpkgs.follows = "nixpkgs";
    agenix-manager.inputs.agenix.follows = "agenix";
    nuenv.url = "github:hallettj/nuenv/writeShellApplication";
    nuenv.inputs.nixpkgs.follows = "nixpkgs"; # reduce nixpkgs duplication (M5)
    nixos-wsl.url = "github:nix-community/NixOS-WSL/main";
    nixos-wsl.inputs.nixpkgs.follows = "nixpkgs";

    nixos-anywhere = {
      url = "github:nix-community/nixos-anywhere";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # M5: auto-cpufreq removed — unused flake input (services.auto-cpufreq uses nixpkgs package, not flake input)

    # Software inputs
    nixos-vscode-server.flake = false;
    nixos-vscode-server.url = "github:nix-community/nixos-vscode-server";

    # SideFX Houdini (fork of the nixpkgs package with newer version builds).
    # Requires a manually downloaded installer tarball in the store — see
    # modules/nixos/houdini/ and https://github.com/permahorse/houdini-nix
    houdini-nix = {
      url = "github:permahorse/houdini-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Helium browser — prebuilt Chromium (ungoogled-based) repackaged by a
    # community flake. That flake's CI bumps the upstream version + source hash
    # daily, so this repo never carries either: `nix run .#update` (and the
    # weekly update-flake workflow) only moves the pin. Listed in
    # modules/flake-parts/nixos-flake.nix primary-inputs for that reason.
    helium = {
      url = "github:oxcl/nix-flake-helium-browser";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # ISOS

    # Pre-built Windows ISOs from GitHub releases
    windows-iso-src = {
      url = "github:Cairnstew/uup-dump-build-and-get-windows-iso";
      flake = true;
    };

    gparted-iso = {
      url = "https://downloads.sourceforge.net/gparted/gparted-live-1.6.0-1-amd64.iso?sha256=18v0w9pcdyqx69w82paadgcniii2zcm52rn2h3fhasp7nr0pdims";
      flake = false;
    };

    # M5: GenerateAnswerFile removed — unused flake input (only referenced in a description string)

    # DSC v3 YAML configuration generation (Nix → Windows DSC)
    dscnix = {
      url = "github:Cairnstew/dscnix";
      inputs.nixpkgs.follows = "nixpkgs";
    };



    zig-overlay.url = "github:mitchellh/zig-overlay";

    # Terminal
    ghostty = {
      url = "github:ghostty-org/ghostty/v1.2.3";
      inputs = {
        nixpkgs.follows = "nixpkgs";
        zig.follows = "zig-overlay";
      };
    };

    # Tailscale auth key management via Terraform
    tailscale-manager = {
      url = "github:Cairnstew/tailscale-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Typed Python DSL + CLI wrapper around OpenTofu for GCP infrastructure.
    # Exposes `nixosModules.default` (services.python-tofu.*) and the Nix
    # stack-authoring option tree; wired into modules/nixos/python-tofu/.
    python-tofu = {
      url = "github:Cairnstew/python-tofu";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # MCP server framework — declarative server configs, multi-flavor output
    mcp-servers-nix = {
      url = "github:natsukium/mcp-servers-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Kernel-level mouse acceleration (Wayland-compatible)
    maccel.url = "github:Gnarus-G/maccel";

    # Moku — Tauri manga reader frontend for Suwayomi-Server
    moku = {
      url = "github:moku-project/Moku";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # SillyTavern LLM frontend — upstream module with declarative presets
    sillytavern = {
      url = "github:Cairnstew/SillyTavern";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # colibrì — MoE inference engine that streams expert weights from disk
    # (GLM, DeepSeek, Qwen, OLMoE, ...). Consumed only for its package; the
    # module wiring lives in modules/nixos/llm/. `follows` keeps it on our
    # nixpkgs instead of pulling a second copy: the build only needs gcc.
    colibri = {
      url = "github:JustVugg/colibri";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Pre-encoded Breeze TTS voices (one `<character>-voice` package per
    # packs/<character>/ directory, each a single `<Name>.breeze`). Consumed by
    # services.breeze-tts-nixos.voices on the host running the speech backend.
    # Audio is © Blizzard, personal/research use only — see the repo's packs
    # README before reusing a voice anywhere but a private instance.
    overwatch-voice-lines = {
      url = "github:Cairnstew/overwatch_voice_lines";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # M5: houdini-nix removed — unused flake input (zero references in modules/ or configurations/)

    # AI Image Generation — ComfyUI (+ SD WebUI Forge) packages & NixOS modules
    stable-diffusion-webui-nix = {
      url = "github:Janrupf/stable-diffusion-webui-nix/main";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Nixtest — Nix code test runner (unit, snapshot, script, VM)
    nixtest = {
      url = "gitlab:TECHNOFAB/nixtest";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Steam Link Arch Linux boot medium creator
    steamlink-archlinux = {
      url = "github:Cairnstew/steamlink-archlinux";
      flake = true;
    };

    # Native Hearthstone launcher — no Wine, no Battle.net
    hearthstone-linux-gui = {
      url = "github:DawnMagnet/hearthstone-linux-gui";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Declarative Minecraft server packages & NixOS module (vanilla/fabric/neoforge/paper/velocity)
    nix-minecraft = {
      url = "github:Infinidoge/nix-minecraft";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # packwiz CLI — create & edit packwiz modpacks (pack.toml / mods/*.pw.toml).
    # NOTE: the upstream package output is broken (empty nix/vendor-hash); we
    # build `packwiz` from pkgs (nixpkgs) instead. Input kept for parity/future.
    packwiz = {
      url = "github:packwiz/packwiz";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # packwiz → Nix fixed-output derivations: mkPackwizPackages + mkModLinks
    # (no own nixpkgs input; the lib takes an instance of nixpkgs as an argument)
    packwiz2nix = {
      url = "github:getchoo/packwiz2nix";
    };

    # Minecraft modpacks, build helpers, and opencode tooling (extracted from nixos-config)
    nixos-minecraft-modpacks = {
      url = "github:Cairnstew/nixos-minecraft-modpacks";
    };

    # ── CV / portfolio site (content-driven Zola site + thin MCP server) ──────
    # GitHub repo pushed at the Tier 1 gate (2026-08-29); Pages deployed from
    # its deploy.yml (org page: https://Cairnstew-Projects.github.io). The CV repo
    # carries its own flake.lock pinning the same nixpkgs rev as this flake.
    cv = {
      url = "github:Cairnstew-Projects/Cairnstew-Projects.github.io";
    };

    # Project Zomboid dedicated servers — NixOS module (services.project-zomboid-servers.*)
    # + a modpack catalogue exposed as plain data (`self.modpacks`). Options live
    # under the upstream namespace, not `my.*`; modules/nixos/projectzomboid-server/
    # is a thin wrapper (dataDir, group membership, proxy upstreams, servers/).
    project-zomboid-servers = {
      url = "github:Cairnstew/nixos-projectzomboid-servers";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Spotify playlist manager — Python wrapper + CLI + Waybar/Hyprland widgets.
    # Developed in its own checkout (~/Projects/spotify-playlist-manager); the
    # home spotify module installs its `spotify-playlist-manager` binary and points
    # the waybar custom modules at `waybar now/upvote --json`.
    spotify-playlist-manager = {
      url = "github:Cairnstew/spotify-playlist-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

  };

  # Wired using https://nixos-unified.org/autowiring.html
  #
  # `lib` is merged in after mkFlake because flake-parts only emits the output
  # keys it knows about (packages, apps, checks, formatter, ...) — a part
  # module cannot introduce an arbitrary `flake.<name>`. Exposing the pure
  # theming helpers this way lets scripts and external tooling resolve the
  # same palette the modules use, with no module system involved:
  #
  #   nix eval --impure --expr \
  #     '(builtins.getFlake (toString ./.)).lib.theming.mkColors { scheme = "nord"; }'
  outputs = inputs@{ self, ... }:
    let
      themingLib = import ./lib/theming.nix { lib = inputs.nixpkgs.lib; };
      themeLib = import ./lib/theme.nix { lib = inputs.nixpkgs.lib; };
    in
    inputs.flake-parts.lib.mkFlake { inherit inputs; }
      ({ config, lib, ... }: {
        systems = [ "x86_64-linux" "aarch64-linux" "aarch64-darwin" ];
        imports =
          let
            entries = builtins.readDir ./modules/flake-parts;
            names = builtins.attrNames entries;

            # All .nix files at the top level (existing behaviour)
            nixFiles = builtins.filter (fn: builtins.match ".*\\.nix" fn != null) names;
            flatImports = builtins.map (fn: ./modules/flake-parts/${fn}) nixFiles;

            # Subdirectories containing default.nix (like autowiring)
            dirs = builtins.filter (name: entries.${name} == "directory") names;
            dirImports = builtins.filter (p: p != null) (builtins.map
              (name:
                let p = ./modules/flake-parts/${name}/default.nix;
                in if builtins.pathExists p then p else null
              )
              dirs);
          in
          flatImports ++ dirImports;


        perSystem = { lib, system, ... }: {
          # Make our overlay available to the devShell
          # "Flake parts does not yet come with an endorsed module that initializes the pkgs argument.""
          # So we must do this manually; https://flake.parts/overlays#consuming-an-overlay
          _module.args.pkgs = import inputs.nixpkgs {
            inherit system;
            overlays = lib.attrValues self.overlays;
            config.allowUnfree = true;
          };
        };
      })
    // {
      lib = {
        color = themingLib.color;
        theming = themingLib;
        theme = themeLib;
      };
    };
}
 
