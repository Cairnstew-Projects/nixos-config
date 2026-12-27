{ config, lib, pkgs, ... }:

let
  inherit (lib)
    mkEnableOption
    mkOption
    types
    literalExpression
    ;

  # Common keyFile option for SDK-based providers
  mkKeyFileOpt = description: mkOption {
    type = types.nullOr types.path;
    default = null;
    example = "/run/secrets/api-key";
    inherit description;
  };

  # Common keyFile option for OpenAI-compatible providers
  mkOpenAiKeyFileOpt = description: mkOption {
    type = types.nullOr types.path;
    default = null;
    example = "/run/secrets/api-key";
    description = description + ''

      Uses {file:...} substitution because opencode has a known bug where
      {env:...} does not expand for apiKey in openai-compatible providers.
    '';
  };

  # Shared agent permission types
  actionType = types.enum [ "allow" "ask" "deny" ];

  globActionType = types.either actionType (types.attrsOf actionType);

  agentPermissionSubmodule = types.submodule {
    options = {
      read = mkOption {
        type = types.nullOr globActionType;
        default = null;
        description = "Permission for reading files.";
      };
      edit = mkOption {
        type = types.nullOr globActionType;
        default = null;
        description = "Permission for file edits (write, edit, apply_patch).";
      };
      glob = mkOption {
        type = types.nullOr globActionType;
        default = null;
        description = "Permission for glob searches.";
      };
      grep = mkOption {
        type = types.nullOr globActionType;
        default = null;
        description = "Permission for grep searches.";
      };
      list = mkOption {
        type = types.nullOr globActionType;
        default = null;
        description = "Permission for listing files.";
      };
      bash = mkOption {
        type = types.nullOr globActionType;
        default = null;
        description = "Permission for bash commands. Accepts glob patterns for fine-grained control.";
      };
      task = mkOption {
        type = types.nullOr globActionType;
        default = null;
        description = "Permission for invoking subagents via the Task tool. Glob patterns match agent names.";
      };
      external_directory = mkOption {
        type = types.nullOr globActionType;
        default = null;
        description = "Permission for accessing files outside the project worktree.";
      };
      lsp = mkOption {
        type = types.nullOr globActionType;
        default = null;
        description = "Permission for LSP operations.";
      };
      skill = mkOption {
        type = types.nullOr globActionType;
        default = null;
        description = "Permission for loading skills.";
      };
      todowrite = mkOption {
        type = types.nullOr actionType;
        default = null;
        description = "Permission for writing todo items.";
      };
      webfetch = mkOption {
        type = types.nullOr actionType;
        default = null;
        description = "Permission for fetching web content.";
      };
      websearch = mkOption {
        type = types.nullOr actionType;
        default = null;
        description = "Permission for web searches.";
      };
      question = mkOption {
        type = types.nullOr actionType;
        default = null;
        description = "Permission for asking the user questions.";
      };
      doom_loop = mkOption {
        type = types.nullOr actionType;
        default = null;
        description = "Permission for recovery prompts when an agent appears stuck.";
      };
      tools = mkOption {
        type = types.nullOr (types.attrsOf actionType);
        default = null;
        description = ''
          Per-tool permission overrides keyed by exact tool name, merged into the
          agent's rendered V2 `permissions` ruleset (as
          <literal>{ action = "&lt;tool&gt;"; resource = "*"; effect = …; }</literal>).
          Use to scope MCP tools per agent, e.g.
          `{ "nix_graph_graph_stats" = "deny"; }`. opencode names MCP tools
          as `<server>_<tool>` (verified against live tool-call data).
        '';
      };
    };
  };

in
{
  options.my.programs.opencode = {

    enable = mkEnableOption "opencode – AI coding agent for the terminal";

    package = mkOption {
      type = types.nullOr types.package;
      default = pkgs.opencode;
      defaultText = literalExpression "pkgs.opencode";
      description = "The opencode package to use.";
    };

    sessionGate = {
      enable = mkOption {
        type = types.bool;
        default = false;
        description = ''
          Refuse to start a terminal opencode session while the opencode web
          (browser) service is running, and write a PID lock the web service
          checks before starting. Both sessions share
          <filename>~/.config/opencode</filename> and one background service,
          so running them concurrently corrupts session state. Set
          <literal>true</literal> on hosts that run
          <option>my.services.opencodeWeb</option>. Set
          <literal>OPENCODE_ALLOW_CONCURRENT=1</literal> to bypass.
        '';
      };

      lockPath = mkOption {
        type = types.path;
        default = "${config.home.homeDirectory}/.local/share/opencode/terminal.lock";
        description = ''
          Lock file holding the terminal session's PID, checked by the web
          service. Must match
          <option>my.services.opencodeWeb.sessionGate.lockPath</option>.
        '';
      };
    };

    serviceStaleGuard = {
      enable = mkOption {
        type = types.bool;
        default = true;
        description = ''
          Mark the shared background service as stale when a home-manager
          activation changes the files it loads at boot (local plugins, custom
          tools, and the <filename>home-manager*.json</filename> /
          <filename>model-fallback.json</filename> config layers), then restart
          it lazily on the next session start.

          OpenCode 2 caches plugin modules for the life of the service. Because
          home-manager renders those files as store symlinks, a switch retargets
          them and the running service either keeps executing the old plugin
          set or reports <literal>failed to load plugin: Cannot find module
          '/nix/store/…'</literal> once the previous store path is garbage
          collected. The marker makes the wrapper stop the old service before
          dispatching a session, so the replacement loads the new files. The
          rebuild itself never kills a running session (e.g. a
          <command>nixos-rebuild</command> started from inside opencode); set
          <literal>OPENCODE_SERVICE_STALE_GUARD_OFF=1</literal> to skip the
          check for one invocation.
        '';
      };

      statePath = mkOption {
        type = types.path;
        default = "${config.home.homeDirectory}/.local/state/opencode/service-payload.sha256";
        description = ''
          Record of the payload fingerprint the running service was last
          started with. Runtime state only — never place this under
          <filename>~/.config/opencode</filename>, which is home-manager
          managed.
        '';
      };

      markerPath = mkOption {
        type = types.path;
        default = "${config.home.homeDirectory}/.local/state/opencode/service-stale";
        description = ''
          Marker written by activation when the boot-time payload changed. The
          <command>opencode</command> wrapper consumes it on the next session
          start (bare TUI, <literal>run</literal>, <literal>mini</literal>,
          <literal>serve</literal>, <literal>acp</literal>) by stopping the
          stale service; explicit <command>opencode service …</command> commands
          never consume it.
        '';
      };
    };

    enableMcpIntegration = mkOption {
      type = types.bool;
      default = false;
      description = "Forward programs.mcp.servers into opencode's MCP configuration.";
    };

    # ── SDK-based cloud providers (env-var keys) ────────────────────────────

    openai = {
      keyFile = mkKeyFileOpt ''
        Path to a file containing the OpenAI API key.
        When set, OPENAI_API_KEY is exported in your shell session and the
        OpenAI provider is registered.

        Recommended models:
          - openai/gpt-4o
          - openai/gpt-4o-mini
          - openai/o3-mini
      '';
    };

    anthropic = {
      keyFile = mkKeyFileOpt ''
        Path to a file containing the Anthropic API key.
        When set, ANTHROPIC_API_KEY is exported and the Anthropic provider is
        registered.

        Recommended models:
          - anthropic/claude-sonnet-4-20250514
          - anthropic/claude-opus-4-20250514
          - anthropic/claude-3-5-haiku-20241022
      '';
    };

    google = {
      keyFile = mkKeyFileOpt ''
        Path to a file containing the Google Generative AI API key.
        When set, GOOGLE_GENERATIVE_AI_API_KEY is exported and the Google
        provider is registered.

        Recommended models:
          - google/gemini-2.5-pro
          - google/gemini-2.5-flash
          - google/gemini-2.0-flash
      '';
    };

    groq = {
      keyFile = mkKeyFileOpt ''
        Path to a file containing the Groq API key.
        When set, GROQ_API_KEY is exported and the Groq provider is registered.

        Recommended models:
          - groq/llama-3.3-70b-versatile
          - groq/llama-3.1-8b-instant
          - groq/llama-4-scout
      '';
    };

    mistral = {
      keyFile = mkKeyFileOpt ''
        Path to a file containing the Mistral API key.
        When set, MISTRAL_API_KEY is exported and the Mistral provider is
        registered.

        Recommended models:
          - mistral/mistral-large-latest
          - mistral/mistral-small-latest
          - mistral/codestral-latest
      '';
    };

    xai = {
      keyFile = mkKeyFileOpt ''
        Path to a file containing the xAI API key.
        When set, XAI_API_KEY is exported and the xAI provider is registered.

        Recommended models:
          - xai/grok-3-beta
          - xai/grok-3-mini-beta
      '';
    };

    deepinfra = {
      keyFile = mkKeyFileOpt ''
        Path to a file containing the DeepInfra API key.
        When set, DEEPINFRA_API_KEY is exported.

        Note: This only exports the API key. You must manually configure the
        provider in your opencode.json or use the `/connect` command in opencode.

        Recommended models:
          - deepinfra/deepseek-ai/DeepSeek-V3-0324
          - deepinfra/deepseek-ai/DeepSeek-R1
          - deepinfra/moonshotai/Kimi-K2.5
      '';
    };

    # ── OpenAI-compatible providers (file-substitution keys) ────────────────

    together = {
      keyFile = mkOpenAiKeyFileOpt ''
        Path to a file containing a Together AI API key.
        When set, the Together provider is registered.

        Get a key at https://api.together.xyz/settings/api-keys.

        Recommended models:
          - together/deepseek-ai/DeepSeek-V3
          - together/meta-llama/Llama-3.3-70B-Instruct-Turbo
          - together/Qwen/Qwen2.5-72B-Instruct-Turbo
      '';
    };

    openrouter = {
      keyFile = mkOpenAiKeyFileOpt ''
        Path to a file containing an OpenRouter API key.
        When set, the OpenRouter provider is registered.

        Get a key at https://openrouter.ai/settings/keys.

        Recommended models:
          - openrouter/anthropic/claude-sonnet-4
          - openrouter/openai/gpt-4o
          - openrouter/google/gemini-2.5-pro
      '';
    };

    fireworks = {
      keyFile = mkOpenAiKeyFileOpt ''
        Path to a file containing a Fireworks AI API key.
        When set, the Fireworks provider is registered.

        Get a key at https://fireworks.ai/account/api-keys.

        Recommended models:
          - fireworks/accounts/fireworks/models/llama4-maverick-instruct-basic
          - fireworks/accounts/fireworks/models/deepseek-v3-0324
      '';
    };

    cerebras = {
      keyFile = mkOpenAiKeyFileOpt ''
        Path to a file containing a Cerebras API key.
        When set, the Cerebras provider is registered.

        Get a key at https://cloud.cerebras.ai/platform/org_level/api_keys.

        Recommended models:
          - cerebras/llama-4-scout-17b-16e-instruct
          - cerebras/llama-4-maverick-17b-128e-instruct
      '';
    };

    clarifai = {
      patFile = mkOpenAiKeyFileOpt ''
        Path to a file containing a Clarifai Personal Access Token (PAT).
        When set, the Clarifai provider is registered.

        Get a PAT from the Secrets section of your Clarifai app settings.

        Recommended models:
          - clarifai/gpt-oss-120b
          - clarifai/DeepSeek-R1
          - clarifai/Kimi-K2_6
      '';
    };

    # ── First-class providers (auth.json only, NOT in opencode.json provider block) ─

    opencode-go = {
      keyFile = mkKeyFileOpt ''
        Path to a file containing an OpenCode Go API key.
        Credentials are written to ~/.local/share/opencode/auth.json.
        OpenCode Go is a first-class provider and must NOT appear in
        opencode.json's provider block.

        Get a key at https://opencode.ai/.

        Recommended models:
          - opencode-go/kimi-k2.5
          - opencode-go/kimi-k2.6
          - opencode-go/qwen3.5-plus
          - opencode-go/deepseek-v4-flash
      '';

      usage = {
        enable = lib.mkEnableOption ''
          the opencode-go-usage CLI and its 5-minute cache refresher
          (queries https://opencode.ai/zen/go/v1/usage and writes a JSON
          snapshot to ~/.cache/opencode/go-usage.json for the dashboard)
        '';
      };
    };

    opencode-zen = {
      keyFile = mkKeyFileOpt ''
        Path to a file containing an OpenCode Zen API key.
        Credentials are written to ~/.local/share/opencode/auth.json.
        OpenCode Zen is a first-class provider and must NOT appear in
        opencode.json's provider block.

        NOTE: the auth.json key name is 'opencode-zen', but Zen model IDs in
        config use the 'opencode/' prefix (e.g. opencode/deepseek-v4-flash-free),
        per https://opencode.ai/docs/zen — do not guess 'opencode-zen/model'.
      '';
    };

    # ── Azure OpenAI ────────────────────────────────────────────────────────

    azure = {
      keyFile = mkOption {
        type = types.nullOr types.path;
        default = null;
        example = "/run/secrets/azure-openai-key";
        description = ''
          Path to a file containing the Azure OpenAI API key.
          When set, AZURE_API_KEY is exported and the Azure provider is registered.
        '';
      };

      endpoint = mkOption {
        type = types.nullOr types.str;
        default = null;
        example = "https://my-resource.openai.azure.com";
        description = "Azure OpenAI endpoint base URL (without /openai/deployments/…).";
      };

      deployment = mkOption {
        type = types.nullOr types.str;
        default = null;
        example = "gpt-4o";
        description = "Azure OpenAI deployment name.";
      };
    };

    # ── Ollama ──────────────────────────────────────────────────────────────

    ollamaModels = mkOption {
      type = types.attrsOf types.anything;
      default = { };
      example = {
        "qwen3.5:9b" = {
          name = "qwen3.5:9b";
          tools = true;
          numCtx = 32768;
          temperature = 0.7;
          opencode_default = true;
        };
      };
      description = ''
        Ollama models to expose to opencode.  Accepts the same attrset shape as
        <option>my.services.ollama.models</option>; Ollama-specific fields are
        silently ignored by opencode.

        Set <literal>opencode_default = true</literal> on exactly one model to
        make it the default.  Each key becomes an
        <literal>ollama/&lt;tag&gt;</literal> entry in the provider config.
      '';
    };

    ollamaBaseURL = mkOption {
      type = types.str;
      default = "http://127.0.0.1:11434/v1";
      example = "http://100.64.0.1:11434/v1";
      description = "Base URL for the Ollama OpenAI-compatible endpoint.";
    };

    # ── Shorthands ───────────────────────────────────────────────────────────

    model = mkOption {
      type = types.nullOr types.str;
      default = null;
      example = "anthropic/claude-sonnet-4-20250514";
      description = "Shorthand for <option>settings.model</option>. Takes highest priority — overrides any auto-selected default.";
    };

    futureAgiRoute = {
      enable = mkEnableOption ''
        route configured opencode model ids through the Future AGI gateway by
        rewriting them with <option>futureAgiRoute.modelMap</option> before the
        config is rendered (default model, agent models and the title small
        model). Keep writing the direct provider ids as usual and leave this on
        to send those calls through Future AGI.<br/>
        <br/>
        The Future AGI provider itself is configured by the host/homeManager
        integration (proxied gateway URL + agenix key); this option only
        performs the model-id rewrite.
      '';

      modelMap = mkOption {
        type = types.attrsOf types.str;
        default = { };
        example = {
          "opencode-go/deepseek-v4.1-flash" = "future-agi/deepseek/deepseek-v4.1-flash-1214";
        };
        description = ''
          Direct model id → routed model id rewrite map applied when
          <option>futureAgiRoute.enable</option> is true. Entries not in the
          map are left unchanged.
        '';
      };
    };

    share = mkOption {
      type = types.nullOr (types.enum [ "manual" "auto" "disabled" ]);
      default = null;
      example = "auto";
      description = "Shorthand for \u003coption\u003esettings.share\u003c/option\u003e. Controls session sharing behavior: manual, auto, or disabled.";
    };

    autoupdate = mkOption {
      type = types.nullOr (types.either types.bool (types.enum [ "notify" ]));
      default = null;
      example = "notify";
      description = ''
        Shorthand for <option>settings.update</option> (V2 renamed
        <literal>autoupdate</literal>). <literal>false</literal> maps to
        <literal>"disable"</literal>; <literal>true</literal> and
        <literal>"notify"</literal> map to <literal>"notify"</literal> — never
        <literal>"auto"</literal>, because this install is Nix-owned. The module
        default is <literal>"disable"</literal>.
      '';
    };

    smallModel = mkOption {
      type = types.nullOr types.str;
      default = null;
      example = "anthropic/claude-haiku-4-5";
      description = ''
        Shorthand for the built-in <literal>title</literal> agent's model
        (<option>settings.agents.title.model</option>), which V2 uses for
        lightweight tasks like title generation in place of V1
        <literal>small_model</literal>.
      '';
    };

    defaultAgent = mkOption {
      type = types.nullOr types.str;
      default = null;
      example = "plan";
      description = "Shorthand for \u003coption\u003esettings.default_agent\u003c/option\u003e. Default agent to use when none is specified. Must be a primary agent (not a subagent).";
    };

    shell = mkOption {
      type = types.nullOr types.str;
      default = null;
      example = "zsh";
      description = "Shorthand for \u003coption\u003esettings.shell\u003c/option\u003e. Shell used for the interactive terminal and agent tool calls.";
    };

    snapshot = mkOption {
      type = types.nullOr types.bool;
      default = null;
      description = "Shorthand for <option>settings.snapshots</option> (V2 renamed the V1 `snapshot` key). Whether to track file changes during agent operations (enables undo/revert).";
    };

    # ── Pass-throughs ────────────────────────────────────────────────────────

    settings = mkOption {
      type = (pkgs.formats.json { }).type;
      default = { };
      description = "Verbatim JSON written to \$XDG_CONFIG_HOME/opencode/config.json.";
    };

    context = mkOption {
      type = types.either types.lines types.path;
      default = "";
      description = "Global instructions written to \$XDG_CONFIG_HOME/opencode/context.md.";
    };

    commands = mkOption {
      type = types.attrsOf (types.either types.lines types.path);
      default = { };
      description = "Custom slash-commands.";
    };

    agents = mkOption {
      type = types.attrsOf (types.submodule {
        options = {
          model = mkOption {
            type = types.nullOr types.str;
            default = null;
            example = "anthropic/claude-sonnet-4-20250514";
            description = ''
              Model to use for this agent.
              When null, primary agents use the globally configured model and
              subagents inherit the calling agent's model.
            '';
          };
          mode = mkOption {
            type = types.nullOr (types.enum [ "primary" "subagent" "all" ]);
            default = null;
            example = "primary";
            description = ''
              Agent mode: "primary", "subagent", or "all".
              When null, defaults to "all".
            '';
          };
          description = mkOption {
            type = types.nullOr types.str;
            default = null;
            example = "Reviews code for best practices and potential issues";
            description = ''
              Brief description of what the agent does and when to use it.
              Required by opencode for all agents.
            '';
          };
          prompt = mkOption {
            type = types.nullOr (types.either types.path types.lines);
            default = null;
            example = "{file:./prompts/build.txt}";
            description = ''
              Custom system prompt for the agent. Either a path to a prompt file
              or inline Nix string content.
            '';
          };
          temperature = mkOption {
            type = types.nullOr types.float;
            default = null;
            example = 0.1;
            description = ''
              Inert under OpenCode V2: agent request bodies are kept but never
              sent, so this value is not emitted. Set sampling on a model
              variant (`providers.<p>.models.<m>.variants[].body`) instead.
            '';
          };
          top_p = mkOption {
            type = types.nullOr types.float;
            default = null;
            example = 0.9;
            description = ''
              Inert under OpenCode V2 (same reason as <option>temperature</option>);
              not emitted.
            '';
          };
          steps = mkOption {
            type = types.nullOr types.ints.positive;
            default = null;
            example = 10;
            description = "Maximum number of agentic iterations before forced summarization.";
          };
          disable = mkOption {
            type = types.bool;
            default = false;
            description = "When true, the agent is disabled and unavailable.";
          };
          hidden = mkOption {
            type = types.bool;
            default = false;
            description = "Hide from TUI @ autocomplete. Only applies to subagent mode agents.";
          };
          color = mkOption {
            type = types.nullOr types.str;
            default = null;
            example = config.my.theming.colors.accent;
            description = ''
              Custom color for the agent in the UI. Use a theme color name
              (primary, secondary, accent, success, warning, error, info) or a
              six-digit hex colour.
            '';
          };
          permission = mkOption {
            type = types.nullOr agentPermissionSubmodule;
            default = null;
            description = "Per-agent permission overrides.";
          };
          extraOptions = mkOption {
            type = (pkgs.formats.json { }).type;
            default = { };
            example = {
              reasoningEffort = "high";
              textVerbosity = "low";
            };
            description = ''
              Additional provider-specific model options passed through directly.
              For example, reasoningEffort for OpenAI reasoning models.
            '';
          };
        };
      });
      default = { };
      example = literalExpression ''
        {
          plan = {
            model = "opencode-go/deepseek-v4-flash";
            mode = "primary";
            temperature = 0.1;
            steps = 10;
            permission = { edit = "deny"; bash = "deny"; };
          };
          code-reviewer = {
            description = "Reviews code for best practices and potential issues";
            mode = "subagent";
            model = "opencode-go/deepseek-v4-flash";
            prompt = "You are a code reviewer. Focus on security, performance, and maintainability.";
            permission = { edit = "deny"; };
          };
        }
      '';
      description = ''
        Agent configurations. Each key is an agent name.
        See https://opencode.ai/docs/agents/ for available options.
      '';
    };

    themes = mkOption {
      type = types.attrsOf (types.either (pkgs.formats.json { }).type types.path);
      default = { };
      description = "Custom colour themes.";
    };

    references = mkOption {
      type = types.attrsOf (types.coercedTo types.str (path: { inherit path; }) (types.submodule {
        options = {
          path = mkOption {
            type = types.nullOr types.str;
            default = null;
            description = "Path to a local reference directory.";
          };
          repository = mkOption {
            type = types.nullOr types.str;
            default = null;
            description = "Git URL, host/path, or GitHub owner/repo shorthand.";
          };
          branch = mkOption {
            type = types.nullOr types.str;
            default = null;
            description = "Git branch or ref (repository only).";
          };
          description = mkOption {
            type = types.nullOr types.str;
            default = null;
            description = "Guidance describing when an agent should use this reference.";
          };
          hidden = mkOption {
            type = types.bool;
            default = false;
            description = "Omit from TUI @ autocomplete.";
          };
        };
      }));
      default = { };
      example = literalExpression ''
        {
          nixos-config = {
            path = "/home/user/nixos-config";
            description = "Use for NixOS configuration details";
          };
          sdk = {
            repository = "anomalyco/opencode-sdk-js";
            branch = "main";
            description = "Use for JavaScript SDK implementation details";
          };
        }
      '';
      description = ''
        Local directories and Git repositories to make available as project references.
        See https://opencode.ai/docs/references/ for the full reference format.
      '';
    };

    tui = mkOption {
      type = (pkgs.formats.json { }).type;
      default = { };
      example = {
        theme = "system";
        keybinds = { leader = "alt+b"; };
        scroll_speed = 3;
      };
      description = ''
        Legacy OpenCode 1 TUI configuration written to
        <filename>$XDG_CONFIG_HOME/opencode/tui.json</filename>.
        OpenCode 2 no longer reads this file; use <option>cli</option>.
      '';
    };

    cli = mkOption {
      type = (pkgs.formats.json { }).type;
      default = { };
      example = {
        theme = { name = "stylix"; };
        tabs.mode = "auto";
      };
      description = ''
        OpenCode 2 CLI configuration written to
        <filename>$XDG_CONFIG_HOME/opencode/cli.json</filename>.
        This is where theme, keybinds, tabs, diffs and session presentation
        live in V2. See https://opencode.ai/v2/docs/cli/config.
      '';
    };

    skills = mkOption {
      type = types.attrsOf (types.either types.lines (types.either types.path types.str));
      default = { };
      description = "Custom skills. See https://opencode.ai/docs/skills/.";
    };

    plugins = mkOption {
      type = types.listOf types.str;
      default = [ ];
      example = [ "opencode-helicone-session" "opencode-wakatime" ];
      description = ''
        npm package names of plugins to load. Packages are installed
        automatically by opencode at startup using Bun.
        See https://opencode.ai/docs/plugins/.
      '';
    };

    pluginFiles = mkOption {
      type = types.attrsOf (types.either types.lines types.path);
      default = { };
      example = literalExpression ''
        {
          my-plugin = builtins.readFile ./my-plugin.js;
          notification = ./notification.js;
        }
      '';
      description = ''
        Local plugin JavaScript/TypeScript files. Each key becomes a file in
        <filename>$XDG_CONFIG_HOME/opencode/plugins/&lt;name&gt;.js</filename>
        (or .ts) and is auto-discovered by opencode at startup.
        OpenCode 2 requires a default export with `id` and `setup(ctx)`; V1
        named-export hook objects are not executed.
        See https://opencode.ai/v2/docs/build/plugins/server.
      '';
    };

    tools = mkOption {
      type = types.attrsOf (types.either types.lines types.path);
      default = { };
      description = ''
        Custom tools. OpenCode 2 no longer scans
        <filename>$XDG_CONFIG_HOME/opencode/tools/</filename> directly, so the
        module also generates a loader plugin (`nixos-tools`) that registers
        every entry through `ctx.tool.transform`. Tool names are preserved
        (the dash in `nix-eval` stays).
        See https://opencode.ai/v2/docs/build/plugins/server.
      '';
    };

    mcp = mkOption {
      type = (pkgs.formats.json { }).type;
      default = { };
      example = {
        nixos = {
          enabled = true;
          type = "local";
          command = [ "nix" "run" "github:utensils/mcp-nixos" "--" ];
          timeout = 120000;
        };
      };
      description = ''
        MCP (Model Context Protocol) server configurations.
        See https://opencode.ai/docs/mcp-servers.

        Each server should have:
        - enabled: Boolean to enable/disable the server
        - type: "local" or "remote"
        - command: Array of command and arguments
        - timeout: (optional) Timeout in milliseconds (default: 5000)
        - environment: (optional) Environment variables for the server
      '';
    };

    extraPackages = mkOption {
      type = types.listOf types.package;
      default = [ ];
      example = lib.literalExpression "[ pkgs.mcp-nixos pkgs.nodejs ]";
      description = "Extra packages added to the PATH available to OpenCode.";
    };

    # ── Directory access permissions ──────────────────────────────────────────
    # Modules can contribute directories that agents should be allowed to access
    # outside the project worktree. These are merged into the external_directory
    # permission globs.

    allowedDirs = mkOption {
      type = types.listOf (types.either types.str (types.submodule {
        options = {
          path = mkOption {
            type = types.str;
            description = "Directory path or glob pattern to allow.";
          };
          description = mkOption {
            type = types.nullOr types.str;
            default = null;
            description = "Human-readable description of why this directory is needed.";
          };
        };
      }));
      default = [ ];
      example = lib.literalExpression ''
        [
          "~/Projects/*"
          "~/Documents/work/**"
          { path = "/data/models/*"; description = "ML model files"; }
        ]
      '';
      description = ''
        Directories that agents are allowed to access outside the project worktree.
        Supports glob patterns. Each entry can be a plain string path/glob or an
        attrset with `path` and optional `description`.

        These are merged into `programs.opencode.settings.permission.external_directory`
        as `"allow"` entries. Modules can contribute their own directories here
        (e.g., `my.programs.opencode.allowedDirs = [ "~/my-project" ];`).

        The following paths are always allowed by default:
        - /nix/*, /nix/store/**, /nix/var/nix/**
        - /run/current-system/**, /run/agenix/**
        - /etc/nixos/**
        - /etc/xdg/waybar/** (waybar config and menu files)
        - /etc/profiles/per-user/*/bin/* (user profile binaries)
        - /tmp/*
        - ~/.cache/opencode/go-usage.json
        - ~/.local/share/opencode/worktree/**
      '';
    };

    enableLsp = mkOption {
      type = types.bool;
      default = false;
      example = true;
      description = ''
        Deprecated and inert under OpenCode 2. V2 accepts an `lsp` config key
        but does not run language servers or expose LSP tools/diagnostics.
        The option is kept so existing host configs keep evaluating; it no
        longer adds `nixd` or emits `lsp = true`.
      '';
    };

    # ── Usage-aware model fallback ────────────────────────────────────────────

    modelFallback = {
      enable = mkEnableOption ''
        Usage-aware model fallback for opencode agents.

        Ships the `opencode-model-select` selector, which reads the cached
        OpenCode Go usage snapshot (~/.cache/opencode/go-usage.json, refreshed
        by my.programs.opencode.opencode-go.usage) and resolves an ordered
        fallback chain per agent: the first chain entry whose percent caps are
        not exceeded wins. Requires usage data to be present; without it the
        selector falls back to the chain's LAST entry (the safe default).

        The `opencode` wrapper injects --model into `opencode run` and
        `opencode mini` (opencode v2 no longer accepts a root --model flag;
        the full TUI uses the configured opencode.json model).

        NOTE: thresholds are PERCENT-based. The OpenCode Go usage API exposes
        only status/percent/resetsAt per window — no dollar amounts — so USD
        budgets cannot be enforced here by design.
      '';

      cacheFile = mkOption {
        type = types.str;
        default = "${config.home.homeDirectory}/.cache/opencode/go-usage.json";
        defaultText = literalExpression ''"''${config.home.homeDirectory}/.cache/opencode/go-usage.json"'';
        description = "Path to the usage snapshot consumed by the selector.";
      };

      sliceFile = mkOption {
        type = types.str;
        default = "${config.home.homeDirectory}/.cache/opencode/go-usage-slices.json";
        defaultText = literalExpression ''"''${config.home.homeDirectory}/.cache/opencode/go-usage-slices.json"'';
        description = ''
          Path to the budget-pacing slice snapshot, written by
          <option>my.programs.opencode.opencode-go.usage</option> on each poll
          (usage.nix → snapshot-roll.sh). The selector passes it to
          model-select.jq for entries with
          <literal>pacing.mode = "budget"</literal>; a missing file disables
          budget pacing (static caps only).
        '';
      };

      logFile = mkOption {
        type = types.str;
        default = "${config.home.homeDirectory}/.cache/opencode/model-select.log";
        defaultText = literalExpression ''"''${config.home.homeDirectory}/.cache/opencode/model-select.log"'';
        description = ''
          Decision log appended to by the selector on every resolution: one
          JSON line per run —
          <literal>{"ts", "agent", "chosen", "skipped": [{"model","window","used","cap","by"}], "degraded"}</literal>.
          Used to tune pacing from real skip data. Appends are best-effort
          (never fail/slow the selector), contain no secrets, and the file is
          trimmed in batches to the last ~2000 lines. See README "Decision
          log" for the per-day jq reports.
        '';
      };

      chains = mkOption {
        type = types.attrsOf (types.listOf (types.submodule {
          options = {
            model = mkOption {
              type = types.nullOr types.str;
              default = null;
              example = "opencode-go/longcat-2.5-preview-free";
              description = ''
                Model id in provider/model format. Mutually exclusive with
                blockedTerminal: an entry is either a model rung (model set)
                or the blocked terminal marker (blockedTerminal = true, model
                null).
              '';
            };
            blockedTerminal = mkOption {
              type = types.bool;
              default = false;
              description = ''
                Mark this (last) entry as a BLOCKED terminal instead of a
                model rung: when every capped entry above it is exhausted,
                the selector exits 5 ("chain blocked") rather than degrading
                to a free-tier or always-eligible fallback. Use for chains —
                like decision-making pipelines that auto-merge to the repo —
                where running on a degraded model is worse than not running.
              '';
            };
            maxRollingPercent = mkOption {
              type = types.nullOr (types.ints.between 0 100);
              default = null;
              description = ''
                Entry is eligible only while rolling-window usage percent is
                at or below this value. null = no constraint on this window.
              '';
            };
            maxWeeklyPercent = mkOption {
              type = types.nullOr (types.ints.between 0 100);
              default = null;
              description = "Like maxRollingPercent, for the weekly window.";
            };
            maxMonthlyPercent = mkOption {
              type = types.nullOr (types.ints.between 0 100);
              default = null;
              description = "Like maxRollingPercent, for the monthly window.";
            };
            pacing = {
              enable = mkOption {
                type = types.bool;
                default = false;
                description = ''
                  Pace-based cap for this entry on the WEEKLY and MONTHLY
                  windows (see <literal>mode</literal> for the formula).
                  This is a hard backstop for the monthly leak: without it a
                  rung is capped only by maxMonthlyPercent, and
                  maxMonthlyPercent was historically left unset until fixed
                  2026-09-20. The effective window cap is always
                  `min(staticCap, paceCap)` — pacing can only tighten, never
                  loosen. Rolling is EXCLUDED by design (Tier 0:
                  it is a trailing 5h sliding window with no fixed anchor).
                  Period lengths are VERIFIED: weekly rollover observed
                  verbatim (resetsAt = 2026-08-31T00:00:00Z, Monday 00:00 UTC);
                  monthly is a fixed 30-day window anchored at
                  2026-09-20T09:25:34Z, so periodStart = resetsAt − 30d is
                  exact, not approximate. Re-confirm at the 2026-10-20 reset
                  (next expected 2026-11-19T09:25:34Z). Ships disabled by
                  default; the monthly window is guarded by the fixed
                  `maxMonthlyPercent` backstop on every rung and, with
                  <literal>mode = "budget"</literal>, by budget pacing.
                '';
              };
              mode = mkOption {
                type = types.enum [ "elapsed" "budget" ];
                default = "elapsed";
                description = ''
                  Pacing formula for this entry:
                  <literal>"elapsed"</literal> (default, unchanged legacy
                  behavior) — cap grows with elapsed time in the window,
                  `paceCap = min(100, elapsedPercent + buffer)`, inert below
                  <literal>floor</literal>.
                  <literal>"budget"</literal> — remaining-budget pacing:
                  divide the usage LEFT in the window over the slices LEFT.
                  On each slice the cap becomes
                  `usageAtStart + (100 − usageAtStart) / slicesLeft`, where
                  `slicesLeft = ceil((resetsAt − sliceStart) / sliceHours)`.
                  Unspent budget rolls forward each slice; overspend spreads
                  over the remaining slices instead of locking out then
                  resuming at full rate. Reads the slice snapshot written by
                  <option>my.programs.opencode.opencode-go.usage</option>
                  (~/.cache/opencode/go-usage-slices.json) and silently
                  degrades to static caps when that snapshot is missing,
                  older than 2 slices, or its <literal>resetsAt</literal>
                  disagrees with the cache (see README "Budget pacing").
                '';
              };
              budget = {
                windows = mkOption {
                  type = types.listOf (types.enum [ "weekly" "monthly" ]);
                  default = [ "monthly" ];
                  description = ''
                    Windows budget pacing applies to. Defaults to monthly
                    only: the monthly window is a fixed 30-day period, which
                    is what remaining-budget math needs. Rolling and weekly
                    are use-it-or-lose-it and stay on static ceilings; weekly
                    can be added here later using the same math.
                  '';
                };
                sliceHours = mkOption {
                  type = types.ints.positive;
                  default = 24;
                  description = ''
                    Slice length in hours for budget pacing (used for the
                    monthly window; weekly would need its own length).
                  '';
                };
              };
              floor = mkOption {
                type = types.ints.between 0 100;
                default = 5;
                description =
                  "Pacing applies only once elapsed percent of the period reaches this value (%). Below it pacing is inert.";
              };
              buffer = mkOption {
                type = types.ints.between 0 100;
                default = 10;
                description = ''
                  Additive slack in percentage points:
                  paceCap = min(100, elapsedPercent + buffer).
                '';
              };
            };
          };
        }));
        default = { };
        example = {
          default = [
            { model = "opencode-go/deepseek-v4-flash"; maxWeeklyPercent = 80; }
            { model = "opencode-go/mimo-v2.5"; maxWeeklyPercent = 95; }
            { model = "opencode-go/longcat-2.5-preview-free"; }
          ];
          scout-skeptical = [
            { model = "opencode-go/deepseek-v4-flash"; maxRollingPercent = 50; maxWeeklyPercent = 60; }
            { model = "opencode-go/mimo-v2.5"; }
          ];
        };
        description = ''
          Ordered fallback chains keyed by agent name. The special key
          `default` applies to every agent without an explicit entry.
          The FIRST eligible entry wins; eligibility means every specified
          percent cap is >= current usage for that window. Make the last
          entry cap-free (always eligible) or the chain can exhaust.
        '';
      };
    };

    # ── Single-lineage self-improvement (in-band checkpoint, Decision 3) ────

    selfImprove = {
      maxCommitsPerSession = mkOption {
        type = types.nullOr types.int;
        default = null;
        example = 3;
        description = ''
          Max self-improvement commit-helper applies per opencode session.
          null (default) = uncapped. Enforced mechanically by
          tools/self-improve-commit.sh, which reads the value from
          ~/.config/opencode/self-improve.json (written by this module) and
          keys its counter by session id, resetting it when the session changes.
        '';
      };

      maxCommitsPerDay = mkOption {
        type = types.nullOr types.int;
        default = null;
        example = 10;
        description = "Max self-improvement commit-helper applies per day. null (default) = uncapped.";
      };

      efficiencyLensMinToolCalls = mkOption {
        type = types.nullOr types.int;
        default = null;
        example = 30;
        description = ''
          Optional floor on the session's tool-call count before the checkpoint's
          efficiency lens runs. null (default) = no gate, lens runs every pass.
          Count is taken from the live `session_message` rows (tool blocks in
          `data.content[]`). Set later from usage data to skip the DB query
          reflection on trivial sessions; read from
          ~/.config/opencode/self-improve.json.
        '';
      };

      efficiencyLensMinCost = mkOption {
        type = types.nullOr types.number;
        default = null;
        example = 0.5;
        description = ''
          Optional floor on session cost (USD) before the checkpoint's
          efficiency lens runs. null (default) = no gate, lens runs every pass.
          Set later from usage data; read from ~/.config/opencode/self-improve.json.
        '';
      };
    };

    # ── Policies ──────────────────────────────────────────────────────────────

    policies = {
      enable = mkEnableOption "opencode provider access policies (deny all, allow listed)";

      allowedProviders = mkOption {
        type = types.listOf types.str;
        default = [ ];
        example = [ "opencode-go" "opencode-zen" "clarifai" "deepinfra" ];
        description = ''
          Providers to allow when policies are enabled.
          All other providers will be denied.

          Resource names are the provider prefix from model IDs (e.g. "opencode-go"
          for "opencode-go/deepseek-v4-flash").
        '';
      };

      extraPolicies = mkOption {
        type = types.listOf (types.submodule {
          options = {
            effect = mkOption {
              type = types.enum [ "allow" "deny" ];
              description = "Whether to allow or deny the action.";
            };
            action = mkOption {
              type = types.str;
              default = "provider.use";
              description = "The action this policy controls.";
            };
            resource = mkOption {
              type = types.str;
              description = "The resource ID or wildcard pattern the statement applies to.";
            };
          };
        });
        default = [ ];
        description = ''
          Additional policy statements appended after the generated allow/deny rules.
          Useful for future policy actions beyond provider.use.
        '';
      };
    };
  };
}
