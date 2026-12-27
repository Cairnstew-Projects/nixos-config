{ config, lib, pkgs, flake, ... }:
let
  inherit (flake) inputs;
  inherit (inputs) self;
  inherit (flake.config.me) username;
  cfg = config.my.homeManager;
  mcpServersPkgs = inputs.mcp-servers-nix.packages.${pkgs.system};

  # Future AGI Standalone is deployed on `server`; its gateway and MCP are
  # tailnet-only HTTPS endpoints (see modules/nixos/future-agi).
  futureAgiGatewayUrl = "https://server.tail685690.ts.net:8453/v1";
  futureAgiMcpUrl = "https://server.tail685690.ts.net:8451/mcp";
  # Route direct model ids through the gateway when the gateway key exists.
  # Set my.programs.opencode.futureAgiRoute.enable = false to call the direct
  # provider instead (the model definitions themselves stay unchanged).
  futureAgiRouteEnabled = config.age.secrets ? "futureagi-gateway-api-key";
  futureAgiModelMap = {
    "opencode-go/deepseek-v4.1-flash" = "future-agi/deepseek/deepseek-v4.1-flash-1214";
  };

  # MCP wrapper packages live in ./mcp-wrappers.nix (recon M11).
  # Values are byte-identical to the block that previously lived here.
  mcpWrappers = import ./mcp-wrappers.nix {
    inherit config pkgs self;
  };
  inherit (mcpWrappers)
    betterEmailPkg
    googleCalendarMcpPkg
    githubMcpPkg
    secondhandMcpPkg
    shoppingscraperMcpPkg
    keepaMcpPkg;
in
{
  imports = [
    inputs.home-manager.nixosModules.home-manager
  ];

  config = lib.mkIf cfg.enable {
    # The home-manager-seanc.service is Type=oneshot and runs `systemctl --user
    # show-environment` during activation. On the first rebuild after changes,
    # the user's systemd manager is often in transition (sysinit-reactivation.target
    # restarting, dbus-broker reloading), causing the command to fail. Auto-retry
    # makes it succeed on the next attempt after the session settles.
    systemd.services."home-manager-seanc" = {
      serviceConfig = {
        Restart = "on-failure";
        RestartSec = "10s";
      };
    };

    home-manager.backupFileExtension = "backup";
    home-manager.sharedModules = builtins.attrValues self.homeModules ++ [
      inputs.mcp-servers-nix.homeManagerModules.default
      inputs.spotify-playlist-manager.homeManagerModules.default
    ];

    age.secrets = {
      mcp-better-email-password = { owner = lib.mkForce username; group = lib.mkForce "users"; };
      clarifai-pat = { owner = lib.mkForce username; };
      deepinfra-key = { owner = lib.mkForce username; };
      opencode-token = { owner = lib.mkForce username; };
      opencode-token-2 = { owner = lib.mkForce username; };
      opencodeWeb-password = { owner = lib.mkForce username; group = lib.mkForce "users"; };
      groq-api-key = { owner = lib.mkForce username; };
      openrouter-api-key = { owner = lib.mkForce username; };
      futureagi-gateway-api-key = { owner = lib.mkForce username; };
      futureagi-mcp-api-key = { owner = lib.mkForce username; };
      futureagi-mcp-secret-key = { owner = lib.mkForce username; };
      github-token = { owner = lib.mkForce username; group = lib.mkForce "users"; };
      google-calendar-oauth = { owner = lib.mkForce username; group = lib.mkForce "users"; };
    };

    users.users.${username}.isNormalUser = lib.mkDefault true;

    home-manager.users.${username} = lib.mkMerge [
      {
        home.stateVersion = lib.mkDefault "26.05";
        systemd.user.startServices = lib.mkDefault "sd-switch";
        imports = cfg.extraModules;
      }

      # G8: my.programs defaults are declared once in profiles/home/config.nix
      # (common profile, imported via modules/nixos/profiles) — this duplicate
      # block removed (recon G8). Do not re-add bash/zsh/direnv/ghostty/just/yazi
      # mkDefault true here; keep single source of truth.

      {
        # Enable home-manager's centralized MCP server registry
        programs.mcp.enable = true;

        # Declare MCP servers via mcp-servers-nix — consumed by opencode,
        # claude-code, vscode, etc. via enableMcpIntegration.
        mcp-servers = {
          programs = {
            # mcp-servers-nix's generic-ts builder breaks under tsc 7 (pinned
            # nixpkgs): compilerOptions.types defaults to [] so @types/node
            # never loads. nixpkgs ships fixed builds (postPatch + typescript_7),
            # so override `package` for the failing servers here. (mcp-nixos is
            # technically already the nixpkgs fixed 3.0.1 via overlay fallthrough;
            # the explicit pin is defensive.)
            nixos = {
              enable = true;
              package = pkgs.mcp-nixos;
            };
            fetch.enable = true;
            filesystem = {
              enable = true;
              package = pkgs.mcp-server-filesystem;
              args = [ "/home/${username}/nixos-config" ]; # use flake config username instead of hard-coded seanc (M2)
            };
            time.enable = true;
            sequential-thinking = {
              enable = true;
              package = pkgs.mcp-server-sequential-thinking;
            };
            playwright.enable = true;
          };

          settings.servers = {
            # Official GitHub MCP server (github/github-mcp-server, Go binary).
            # Replaces the community @modelcontextprotocol/server-github — includes
            # file tree browsing (repos toolset), issues, PRs, actions, and more.
            # Token read from agenix at runtime via wrapper.
            github = {
              command = "${githubMcpPkg}/bin/github-mcp-server";
            };
            # Knowledge Graph Memory — official MCP reference implementation.
            # Persistent JSONL storage in XDG data dir so the graph survives rebuilds.
            memory = {
              command = "${pkgs.mcp-server-memory}/bin/mcp-server-memory";
              env = {
                MEMORY_FILE_PATH = "/home/${username}/.local/share/opencode/memory.jsonl";
              };
            };
            # better-email with agenix secret read by wrapper
            better-email = {
              command = "${betterEmailPkg}/bin/better-email";
              env = {
                EMAIL_PROVIDER = "gmail";
                EMAIL_USER = flake.config.me.email;
              };
            };
            # google-calendar-mcp — OAuth credentials from agenix
            google-calendar = {
              command = "${googleCalendarMcpPkg}/bin/google-calendar-mcp";
              env = {
                GOOGLE_OAUTH_CREDENTIALS = config.age.secrets.google-calendar-oauth.path;
              };
            };
          };
        };
      }

      {
        my.programs.opencode = {
          enable = lib.mkDefault true;
          clarifai.patFile = config.age.secrets.clarifai-pat.path;
          deepinfra.keyFile = config.age.secrets.deepinfra-key.path;
          opencode-go.keyFile = config.age.secrets.opencode-token.path;
          openrouter.keyFile = config.age.secrets.openrouter-api-key.path;
          # OpenCode Zen key: temporarily using opencode-token (same as opencode-go)
          # because opencode-token-2 is exhausted. Swap back when refreshed.
          opencode-zen.keyFile =
            lib.mkDefault config.age.secrets."opencode-token".path;
          # CLI + 5-min cache refresher for OpenCode Go usage (dashboard feeds
          # off ~/.cache/opencode/go-usage.json). Guarded on the secret existing.
          opencode-go.usage.enable =
            lib.mkDefault (config.age.secrets ? "opencode-token");
          groq.keyFile = config.age.secrets.groq-api-key.path;

          model = lib.mkDefault "opencode-go/deepseek-v4.1-flash";
          enableMcpIntegration = lib.mkDefault true;

          # Future AGI Standalone gateway (server tailnet :8453) + MCP (:8451).
          # Provider API key and MCP key pair live in agenix and are read by
          # opencode at runtime ({file:...}). Guarded on the secrets existing.
          futureAgiRoute = {
            enable = lib.mkDefault futureAgiRouteEnabled;
            modelMap = lib.mkDefault futureAgiModelMap;
          };
          settings = lib.mkMerge [
            (lib.mkIf (config.age.secrets ? "futureagi-gateway-api-key") {
              providers.future-agi = {
                name = "Future AGI";
                package = "aisdk:@ai-sdk/openai-compatible";
                settings = {
                  baseURL = futureAgiGatewayUrl;
                  apiKey = "{file:${config.age.secrets."futureagi-gateway-api-key".path}}";
                };
                models = {
                  "deepseek/deepseek-v4.1-flash-1214" = {
                    name = "DeepSeek V4.1 Flash 1214 (Future AGI gateway)";
                    limit = { context = 1048576; output = 384000; };
                    settings.reasoningEffort = "high";
                  };
                  "openai/gpt-4o-mini" = {
                    name = "GPT-4o mini (Future AGI gateway)";
                    limit = { context = 128000; output = 16384; };
                  };
                };
              };
            })
          ];

          # Shopping MCP servers. Each is enabled only when its agenix secret
          # exists (declared in secrets-manifest.json). Servers:
          #   - ebay  → secondhand-mcp (official Browse API, free dev keys)
          #   - amazon → ShoppingScraper API (paid SSC_API_KEY)
          #   - keepa → Amazon price history (paid KEEPA_API_KEY)
          # Create the secrets with: agenix-manager new
          mcp = lib.mkMerge [
            (lib.mkIf (config.age.secrets ? "ebay-client-id") {
              ebay = {
                enabled = true;
                type = "local";
                command = [ "${secondhandMcpPkg}/bin/secondhand-mcp" ];
                timeout = 120000;
              };
            })
            (lib.mkIf (config.age.secrets ? "ssc-api-key") {
              amazon = {
                enabled = true;
                type = "local";
                command = [ "${shoppingscraperMcpPkg}/bin/shoppingscraper-mcp" ];
                timeout = 120000;
              };
            })
            (lib.mkIf (config.age.secrets ? "keepa-api-key") {
              keepa = {
                enabled = true;
                type = "local";
                command = [ "${keepaMcpPkg}/bin/keepa-mcp" ];
                timeout = 120000;
              };
            })
            (lib.mkIf
              (config.age.secrets ? "futureagi-mcp-api-key"
                && config.age.secrets ? "futureagi-mcp-secret-key")
              {
                future-agi = {
                  enabled = true;
                  type = "remote";
                  url = futureAgiMcpUrl;
                  headers = {
                    X-Api-Key = "{file:${config.age.secrets."futureagi-mcp-api-key".path}}";
                    X-Secret-Key = "{file:${config.age.secrets."futureagi-mcp-secret-key".path}}";
                  };
                  timeout = 120000;
                };
              })
          ];

          # references.sillytavern: enable when opencode supports the
          # references config key (open ≥ 1.16 / check release notes)
          # path = "/home/${username}/SillyTavern";

          # Local opencode plugins are rendered to ~/.config/opencode/plugins/
          # by my.programs.opencode.pluginFiles; this npm-spec array stays empty.
          plugins = lib.mkDefault [ ];

          # Usage-aware model fallback (my.programs.opencode.modelFallback).
          # Agents use the paid OpenCode Go DeepSeek V4.1 Flash (opencode-go/ is
          # the Go provider prefix; model id format per https://opencode.ai/docs/go
          # — "opencode-go/<model-id>"). Chains resolve against
          # ~/.cache/opencode/go-usage.json percent data: first entry whose caps
          # all pass wins; the LAST entry is the cap-free safety net.
          # Self-improvement agents get tighter caps than the default chain
          # because they run unattended and in bursts. Thresholds are
          # PERCENT-based — the Go usage API exposes no dollar amounts, so USD
          # budgets are not enforceable here by construction. Every rung also
          # carries a maxMonthlyPercent: the monthly window is a hard backstop
          # (a rung is never eligible above it), and the lead rung's pacing can
          # only tighten it further.
          modelFallback.enable = lib.mkDefault true;
          modelFallback.chains = lib.mkDefault {
            # Main chain: DeepSeek V4.1 Flash (high reasoning, the main model)
            # → Muse Spark 1.3 Contributor (medium reasoning, the researcher
            # model) → LongCat 2.5 Preview Free (cap-free safety net).
            default = [
              # Lead rung: monthly is budget-paced (pacing.mode = "budget"):
              # the allowed monthly percent ratchets down the remaining budget
              # over the remaining slices of the fixed 30-day window, and the
              # static maxMonthlyPercent 90 is a hard backstop that pacing can
              # only tighten. Weekly/rolling stay static.
              { model = "opencode-go/deepseek-v4.1-flash"; maxRollingPercent = 70; maxWeeklyPercent = 80; maxMonthlyPercent = 90; pacing = { enable = true; mode = "budget"; }; }
              { model = "opencode-go/muse-spark-1.3-contributor"; maxRollingPercent = 85; maxWeeklyPercent = 95; maxMonthlyPercent = 95; }
              { model = "opencode-go/longcat-2.5-preview-free"; }
            ];
            # Triage roles: tighter rolling cap — they fire in bursts of three.
            # Self-improvement pipeline (learning-promoter + triage roles).
            # MiMo-V2.5 is the LEAD entry (D4 steady-state default); DeepSeek
            # V4 Flash is demoted to an escalation rung. NO free-tier
            # terminal (D3): these agents make promotion decisions that
            # auto-merge to the repo — exhaustion must surface as selector
            # exit 5 (BLOCKED) so the watcher pauses instead of degrading.
            # HONESTY NOTE (D4): mimo-as-lead is a reasoned default, not a
            # validated-in-isolation one — the evidence that "mimo already ran
            # this role successfully" was gathered largely while the old
            # default chain was already degraded to mimo via cap exhaustion,
            # not under light-usage steady state. Watch, don't assume.
            learning-promoter = [
              { model = "opencode-go/mimo-v2.5"; maxRollingPercent = 85; maxWeeklyPercent = 95; maxMonthlyPercent = 90; }
              { model = "opencode-go/deepseek-v4-flash"; maxRollingPercent = 70; maxWeeklyPercent = 80; maxMonthlyPercent = 95; }
              { blockedTerminal = true; }
            ];
            scout-skeptical = [
              { model = "opencode-go/mimo-v2.5"; maxRollingPercent = 40; maxWeeklyPercent = 60; maxMonthlyPercent = 90; }
              { model = "opencode-go/deepseek-v4-flash"; maxRollingPercent = 70; maxWeeklyPercent = 80; maxMonthlyPercent = 95; }
              { blockedTerminal = true; }
            ];
            qa-verification = [
              { model = "opencode-go/mimo-v2.5"; maxRollingPercent = 40; maxWeeklyPercent = 60; maxMonthlyPercent = 90; }
              { model = "opencode-go/deepseek-v4-flash"; maxRollingPercent = 70; maxWeeklyPercent = 80; maxMonthlyPercent = 95; }
              { blockedTerminal = true; }
            ];
            adversarial = [
              { model = "opencode-go/mimo-v2.5"; maxRollingPercent = 40; maxWeeklyPercent = 60; maxMonthlyPercent = 90; }
              { model = "opencode-go/deepseek-v4-flash"; maxRollingPercent = 70; maxWeeklyPercent = 80; maxMonthlyPercent = 95; }
              { blockedTerminal = true; }
            ];
          };

          # OpenCode 2 reads cli.json, not tui.json. The repo's theme
          # (modules/home/opencode/theme.nix, V1 `defs` shape) is not the V2
          # theme format; the stylix target writes a V2-compatible `stylix`
          # theme from the same palette, so point the CLI at that.
          cli.theme.name = lib.mkDefault "stylix";

          # Deny all providers except the ones we actually use
          policies = {
            enable = lib.mkDefault true;
            allowedProviders = lib.mkDefault [
              "opencode-go"
              "opencode-zen"
              "future-agi"
              "clarifai"
              "deepinfra"
            ];
          };

          # MCP server packages on PATH for manual use
          extraPackages = with pkgs; with mcpServersPkgs; [
            mcp-nixos
            mcp-server-fetch
            playwright-mcp
            betterEmailPkg
            googleCalendarMcpPkg
            nixpkgs-fmt
          ];
        };
      }

      cfg.extraConfig
    ];
  };
}
