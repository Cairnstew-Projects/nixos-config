{ config, lib, pkgs, flake, ... }:

let
  inherit (lib) mkIf mkMerge;
  cfg = config.my.programs.opencode;

  # Count how many providers are active
  # Note: deepinfra is NOT included here because defining it in opencode.json breaks it
  activeProviders = lib.filter (p: p != null) [
    (if cfg.openai.keyFile != null then "openai" else null)
    (if cfg.anthropic.keyFile != null then "anthropic" else null)
    (if cfg.google.keyFile != null then "google" else null)
    (if cfg.groq.keyFile != null then "groq" else null)
    (if cfg.mistral.keyFile != null then "mistral" else null)
    (if cfg.xai.keyFile != null then "xai" else null)
    (if cfg.together.keyFile != null then "together" else null)
    (if cfg.openrouter.keyFile != null then "openrouter" else null)
    (if cfg.fireworks.keyFile != null then "fireworks" else null)
    (if cfg.cerebras.keyFile != null then "cerebras" else null)
    (if cfg.clarifai.patFile != null then "clarifai" else null)
    (if (cfg.azure.keyFile != null && cfg.azure.endpoint != null && cfg.azure.deployment != null) then "azure" else null)
    (if cfg.ollamaModels != { } then "ollama" else null)
  ];

  # Get the final opencode config that would be generated
  opencodeCfg = config.programs.opencode;

  # ── skill frontmatter (opencode skill visibility) ─────────────────────────
  # opencode only lists a skill in the model's <available_skills> block when
  # its SKILL.md carries YAML frontmatter with a `description`. A skill whose
  # body starts straight at its heading renders fine to
  # ~/.config/opencode/skills/<name>/SKILL.md (home-manager's opencode.nix
  # copies a string skill value verbatim — see :627-629) but the model never
  # sees it, so the skill is silently invisible. That is how 20 of this repo's
  # 24 global skills went missing. Assert the frontmatter on every source
  # skill here so a new skill cannot ship invisible.
  #
  # Deliberately a first-line string comparison + a per-line prefix scan, NOT
  # builtins.match: this Nix build's regex rejects `^---` and has no
  # builtins.matchGroups/splitString, so a regex here would be both fragile
  # and hard to read. lib.splitString "\n" + head/hasPrefix is exact.
  #
  # Scoped to THIS module's skills/ dir.
  # Read through the flake source (not `./skills`) so the directory is already
  # in the store: a bare path copy is only realised lazily, and
  # `nix flake check --no-build` then dies with "path '...-skills' is not
  # valid" after any GC (same class as the agenix secretsPath entry in
  # GOTCHAS.md).
  skillSourceDir = flake.inputs.self + /modules/home/opencode/skills;
  sourceSkillFiles =
    lib.filter (n: lib.hasSuffix ".md" n) (builtins.attrNames (builtins.readDir skillSourceDir));
  hasSkillFrontmatter = n:
    let
      lines = lib.splitString "\n" (builtins.readFile "${skillSourceDir}/${n}");
    in
    (lib.head lines) == "---"
    && lib.any (l: lib.hasPrefix "name:" l) lines
    && lib.any (l: lib.hasPrefix "description:" l) lines;
  skillsMissingFrontmatter = lib.filter (n: !(hasSkillFrontmatter n)) sourceSkillFiles;

in
{
  config = mkIf cfg.enable {
    # ── L0: Nix assertions ──────────────────────────────────────────────────
    assertions = [
      {
        assertion =
          !cfg.theme.enable
            || (config.my.programs.opencode.themes ? ${cfg.theme.palette.slug});
        message = "opencode theme: the generated theme was not added to my.programs.opencode.themes.";
      }

      {
        assertion = cfg.model != null -> (lib.length activeProviders > 0);
        message = "my.programs.opencode: model is set but no providers are configured. "
          + "Enable at least one provider by setting its keyFile.";
      }
      # ── modelFallback chain sanity ────────────────────────────────────────
      {
        assertion = lib.all (chain: chain != [ ])
          (lib.attrValues cfg.modelFallback.chains);
        message = "my.programs.opencode.modelFallback: every chain must be non-empty — "
          + "an empty chain would make the selector fail with no fallback at all.";
      }
      {
        assertion = lib.all
          (chain:
            let last = lib.last chain;
            in last.maxRollingPercent == null
              && last.maxWeeklyPercent == null
              && last.maxMonthlyPercent == null)
          (lib.attrValues cfg.modelFallback.chains);
        message = "my.programs.opencode.modelFallback: the LAST entry of every chain must be "
          + "cap-free (all max*Percent = null). It is the always-eligible safety net; a capped "
          + "last entry lets the whole chain exhaust under heavy usage.";
      }
      {
        # blockedTerminal entries (self-improve-limits Tier 1, D3): a chain
        # entry is either a model rung (model set, no marker) or the blocked
        # terminal marker — and the marker is only meaningful as the LAST
        # entry, where "no eligible model above it" must resolve to BLOCKED
        # (selector exit 5) instead of silently skipping past it.
        assertion = lib.all
          (entry:
            (entry.model != null) != entry.blockedTerminal)
          (lib.flatten (lib.attrValues cfg.modelFallback.chains));
        message = "my.programs.opencode.modelFallback: each chain entry must be exactly one of "
          + "a model rung (model set, blockedTerminal = false) or a blocked terminal "
          + "(blockedTerminal = true, model null).";
      }
      {
        assertion = lib.all
          (chain:
            lib.all (e: !e.blockedTerminal) (lib.init chain))
          (lib.attrValues cfg.modelFallback.chains);
        message = "my.programs.opencode.modelFallback: blockedTerminal is only valid as the "
          + "LAST entry of a chain — an earlier marker would short-circuit the chain.";
      }
      {
        # Pacing applies ONLY to weekly/monthly (rolling is a trailing 5h
        # sliding window with no fixed anchor — pacing tier0 findings §1).
        # Mirrors the eval-time throw in fallback.nix so this fails at the
        # assertions stage with a clearer location.
        assertion = lib.all
          (entry:
            !(entry.pacing.enable or false)
              || entry.maxWeeklyPercent != null
              || entry.maxMonthlyPercent != null)
          (lib.flatten (lib.attrValues cfg.modelFallback.chains));
        message = "my.programs.opencode.modelFallback: a chain entry sets pacing.enable "
          + "but constrains neither maxWeeklyPercent nor maxMonthlyPercent. The rolling "
          + "window cannot be paced (sliding, no anchor) — set a weekly/monthly cap or "
          + "drop pacing.enable.";
      }
      {
        assertion = cfg.ollamaModels != { } -> cfg.ollamaBaseURL != "";
        message = "my.programs.opencode: ollamaModels is non-empty but ollamaBaseURL is empty.";
      }
      {
        assertion = cfg.azure.keyFile != null -> (cfg.azure.endpoint != null && cfg.azure.deployment != null);
        message = "my.programs.opencode: azure.keyFile is set but azure.endpoint and/or azure.deployment are missing.";
      }
      # Note: deepinfra is NOT verified here because defining it in opencode.json breaks it.
      # The API key is exported via shell init instead.
      # Verify clarifai provider is properly configured when patFile is set
      {
        assertion = cfg.clarifai.patFile != null ->
          (lib.hasPrefix "{file:" (opencodeCfg.settings.providers.clarifai.settings.apiKey or ""));
        message = "my.programs.opencode: clarifai provider not properly configured. Check that settings are being merged correctly.";
      }
      # Verify MCP integration is enabled if set
      {
        assertion = cfg.enableMcpIntegration -> opencodeCfg.enableMcpIntegration == true;
        message = "my.programs.opencode: MCP integration not properly enabled.";
      }
      # Verify share value is valid
      {
        assertion = cfg.share != null -> (cfg.share == "manual" || cfg.share == "auto" || cfg.share == "disabled");
        message = "my.programs.opencode: share must be one of: manual, auto, or disabled.";
      }
      # Verify shorthand options are passed through correctly
      {
        assertion = cfg.smallModel != null -> opencodeCfg.settings.agents.title.model == cfg.smallModel;
        message = "my.programs.opencode: smallModel shorthand not passed through correctly.";
      }
      {
        assertion = cfg.defaultAgent != null -> opencodeCfg.settings.default_agent == cfg.defaultAgent;
        message = "my.programs.opencode: defaultAgent shorthand not passed through correctly.";
      }
      {
        assertion = cfg.shell != null -> opencodeCfg.settings.shell == cfg.shell;
        message = "my.programs.opencode: shell shorthand not passed through correctly.";
      }
      {
        assertion = cfg.snapshot != null -> opencodeCfg.settings.snapshots == cfg.snapshot;
        message = "my.programs.opencode: snapshot shorthand not passed through correctly.";
      }
      # ── V2 native shape guards ───────────────────────────────────────────
      # Agents must be emitted under `agents` (never the deprecated V1 `agent`
      # map) with `system`/`disabled`/`permissions` — V1 `prompt`, `permission`,
      # `temperature`, `top_p` and `disable` are dropped or ignored by V2.
      {
        assertion =
          !(opencodeCfg.settings ? agent)
            && !(opencodeCfg.settings ? permission)
            && builtins.all
            (a: !(a ? prompt) && !(a ? permission) && !(a ? temperature) && !(a ? top_p) && !(a ? disable))
            (builtins.attrValues (opencodeCfg.settings.agents or { }));
        message = "my.programs.opencode: agents must use the V2 `agents` shape (system/disabled/permissions); V1 `agent`/`permission`/`prompt`/`temperature`/`top_p`/`disable` must not be emitted.";
      }
      # Verify plugins are passed through to settings correctly
      {
        assertion = cfg.plugins != [ ] -> builtins.length (builtins.filter (p: builtins.isString p) cfg.plugins) == builtins.length cfg.plugins;
        message = "my.programs.opencode.plugins: all entries must be strings (npm package names).";
      }
      # ── skill frontmatter (opencode skill visibility) ────────────────────
      # opencode only lists a skill in the model's <available_skills> block
      # when its SKILL.md carries YAML frontmatter with a `description`. A
      # skill whose body starts straight at its heading renders fine to
      # ~/.config/opencode/skills/<name>/SKILL.md (home-manager's opencode.nix
      # copies a string skill value verbatim) but the model never sees it, so
      # the skill is silently invisible — that is how 20 of this repo's 24
      # global skills went missing. Fail here instead, where the message can
      # name the file, rather than shipping another invisible skill.
      {
        assertion = skillsMissingFrontmatter == [ ];
        message = "modules/home/opencode/skills: every skill needs YAML frontmatter with `name:` and `description:` — "
          + "opencode drops skills without it from the model's <available_skills> block. "
          + "Missing or incomplete: "
          + (if skillsMissingFrontmatter == [ ] then "<none>" else builtins.concatStringsSep ", " skillsMissingFrontmatter)
          + ". Add '---\nname: <stem>\ndescription: \"Use when ...\"\n---' above the first heading.";
      }
      # ── Single-lineage self-improvement invariants (post-gated-pipeline) ──
      # The decommissioned promote tool (goals_learning_promote) no longer
      # exists, so NO agent may retain a promote-equivalent permission.
      # The checkpoint lives on the `build` + `researcher` agents on every host
      # (their prompts carry SELF_IMPROVE=true) and is enforced by the
      # self-improve-guard plugin, which is loaded unconditionally through
      # pluginFiles whenever opencode is enabled — NOT gated behind
      # my.programs.goals.enable.
      {
        assertion = builtins.all
          (a: (cfg.agents.${a}.permission.tools.goals_learning_promote or "deny") != "allow")
          (lib.attrNames cfg.agents);
        message = "my.programs.opencode: no agent may grant goals_learning_promote — the promote tool was decommissioned with the gated pipeline. Self-improvement is now the in-band SELF_IMPROVE checkpoint (tools/self-improve-commit.sh).";
      }
      {
        assertion = cfg.agents ? "build" && cfg.agents ? "researcher";
        message = "my.programs.opencode: the checkpoint-carrying agents 'build' and 'researcher' must exist.";
      }
      {
        assertion = cfg.pluginFiles ? "self-improve-guard";
        message = "my.programs.opencode: the self-improve-guard plugin (which enforces the SELF_IMPROVE checkpoint for build+researcher) must be wired in pluginFiles on every host — not gated behind my.programs.goals.enable.";
      }
      {
        assertion = !cfg.notifications.enable || cfg.pluginFiles ? "notify-complete";
        message = "my.programs.opencode.notifications.enable = true requires the notify-complete plugin to be wired in pluginFiles.";
      }
      {
        assertion =
          !(cfg.theme.enable
            && config.my.programs.caelestia.enable
            && config.my.programs.caelestia.theme.enable)
          || config.my.programs.caelestia.theme.templates ? "opencode.json";
        message = "my.programs.opencode + Caelestia: the OpenCode dynamic theme template must be registered in my.programs.caelestia.theme.templates.";
      }
      {
        assertion =
          !(cfg.theme.enable
            && config.my.programs.caelestia.enable
            && config.my.programs.caelestia.theme.enable)
          || (config.my.programs.caelestia.theme.templates."opencode.json".contrastMode or false);
        message = "my.programs.opencode + Caelestia: the OpenCode dynamic theme template must enable contrastMode for readable colours.";
      }
      {
        assertion = builtins.isNull cfg.selfImprove.maxCommitsPerSession
          || cfg.selfImprove.maxCommitsPerSession > 0;
        message = "my.programs.opencode.selfImprove.maxCommitsPerSession must be null or a positive int.";
      }
      {
        assertion = builtins.isNull cfg.selfImprove.maxCommitsPerDay
          || cfg.selfImprove.maxCommitsPerDay > 0;
        message = "my.programs.opencode.selfImprove.maxCommitsPerDay must be null or a positive int.";
      }
      {
        assertion = builtins.isNull cfg.selfImprove.efficiencyLensMinToolCalls
          || cfg.selfImprove.efficiencyLensMinToolCalls > 0;
        message = "my.programs.opencode.selfImprove.efficiencyLensMinToolCalls must be null or a positive int.";
      }
      {
        assertion = builtins.isNull cfg.selfImprove.efficiencyLensMinCost
          || cfg.selfImprove.efficiencyLensMinCost >= 0;
        message = "my.programs.opencode.selfImprove.efficiencyLensMinCost must be null or a non-negative number.";
      }
      # ── stale-service guard state must be runtime state, not config ───────
      # ~/.config/opencode is home-manager managed (every entry is a store
      # symlink), so a marker written there would be clobbered on the next
      # switch — or worse, make the tree dirty. Keep the fingerprint + marker
      # under ~/.local/state/opencode.
      {
        assertion =
          lib.hasPrefix "${config.home.homeDirectory}/.local/state/"
            (toString cfg.serviceStaleGuard.statePath)
          && lib.hasPrefix "${config.home.homeDirectory}/.local/state/"
            (toString cfg.serviceStaleGuard.markerPath);
        message = "my.programs.opencode.serviceStaleGuard: statePath and markerPath must live under ~/.local/state/… — ~/.config/opencode is home-manager managed and the marker/fingerprint are runtime state.";
      }
    ] ++ (lib.concatLists (lib.mapAttrsToList
      (alias: ref: [
        {
          assertion = builtins.match "^[a-zA-Z0-9_-]+$" alias != null;
          message = "my.programs.opencode.references: '${alias}' contains invalid characters. "
            + "Aliases cannot contain /, whitespace, backticks, or commas.";
        }
        {
          assertion = ref.path != null || ref.repository != null;
          message = "my.programs.opencode.references: '${alias}' must set at least one of path or repository.";
        }
      ])
      cfg.references));

    # ── L1: Shell init — export secrets as env vars for SDK-based providers ─
    # OpenAI-compatible providers (Clarifai, etc.) use {file:...} syntax.
    # DeepInfra is handled here because defining it in opencode.json breaks it.
    programs.zsh.initContent = lib.optionalString cfg.enable ''
      ${lib.optionalString (cfg.groq.keyFile != null) ''
        export GROQ_API_KEY="$(cat ${cfg.groq.keyFile})"
      ''}
      ${lib.optionalString (cfg.openai.keyFile != null) ''
        export OPENAI_API_KEY="$(cat ${cfg.openai.keyFile})"
      ''}
      ${lib.optionalString (cfg.anthropic.keyFile != null) ''
        export ANTHROPIC_API_KEY="$(cat ${cfg.anthropic.keyFile})"
      ''}
      ${lib.optionalString (cfg.google.keyFile != null) ''
        export GOOGLE_GENERATIVE_AI_API_KEY="$(cat ${cfg.google.keyFile})"
      ''}
      ${lib.optionalString (cfg.mistral.keyFile != null) ''
        export MISTRAL_API_KEY="$(cat ${cfg.mistral.keyFile})"
      ''}
      ${lib.optionalString (cfg.xai.keyFile != null) ''
        export XAI_API_KEY="$(cat ${cfg.xai.keyFile})"
      ''}
      ${lib.optionalString (cfg.deepinfra.keyFile != null) ''
        export DEEPINFRA_API_KEY="$(cat ${cfg.deepinfra.keyFile})"
      ''}
    '';

    programs.bash.initExtra = lib.optionalString cfg.enable ''
      ${lib.optionalString (cfg.groq.keyFile != null) ''
        export GROQ_API_KEY="$(cat ${cfg.groq.keyFile})"
      ''}
      ${lib.optionalString (cfg.openai.keyFile != null) ''
        export OPENAI_API_KEY="$(cat ${cfg.openai.keyFile})"
      ''}
      ${lib.optionalString (cfg.anthropic.keyFile != null) ''
        export ANTHROPIC_API_KEY="$(cat ${cfg.anthropic.keyFile})"
      ''}
      ${lib.optionalString (cfg.google.keyFile != null) ''
        export GOOGLE_GENERATIVE_AI_API_KEY="$(cat ${cfg.google.keyFile})"
      ''}
      ${lib.optionalString (cfg.mistral.keyFile != null) ''
        export MISTRAL_API_KEY="$(cat ${cfg.mistral.keyFile})"
      ''}
      ${lib.optionalString (cfg.xai.keyFile != null) ''
        export XAI_API_KEY="$(cat ${cfg.xai.keyFile})"
      ''}
      ${lib.optionalString (cfg.deepinfra.keyFile != null) ''
        export DEEPINFRA_API_KEY="$(cat ${cfg.deepinfra.keyFile})"
      ''}
    '';

    # ── L2: Config validation script ────────────────────────────────────────
    home.file.".local/share/opencode/test-config.sh" = mkIf (cfg.clarifai.patFile != null || cfg.share != null || cfg.tui != { }) {
      executable = true;
      text = ''
        #!/usr/bin/env bash
        set -euo pipefail

        CONFIG_FILE="$HOME/.config/opencode/home-manager.json"

        if [ ! -f "$CONFIG_FILE" ]; then
          echo "ERROR: opencode config file not found at $CONFIG_FILE"
          exit 1
        fi

        echo "Checking opencode configuration..."

        # Check that the config is valid JSON
        if ! ${pkgs.jq}/bin/jq . "$CONFIG_FILE" > /dev/null 2>&1; then
          echo "ERROR: opencode.json is not valid JSON"
          exit 1
        fi

        ${lib.optionalString (cfg.clarifai.patFile != null) ''
          # Check clarifai provider
          if ${pkgs.jq}/bin/jq -e '.providers.clarifai' "$CONFIG_FILE" > /dev/null 2>&1; then
            echo "✓ clarifai provider configured"
            API_KEY=$(${pkgs.jq}/bin/jq -r '.providers.clarifai.settings.apiKey // empty' "$CONFIG_FILE")
            if [[ "$API_KEY" == {file:* ]]; then
              echo "✓ clarifai apiKey uses file substitution: $API_KEY"
            else
              echo "ERROR: clarifai apiKey should use {file:...} syntax (got: $API_KEY)"
              exit 1
            fi
          else
            echo "ERROR: clarifai provider not found in config"
            exit 1
          fi
        ''}

        ${lib.optionalString cfg.enableMcpIntegration ''
          # Check MCP configuration
          if ${pkgs.jq}/bin/jq -e '.mcp.servers' "$CONFIG_FILE" > /dev/null 2>&1; then
            echo "✓ MCP configuration present"
          else
            echo "WARNING: MCP configuration not found"
          fi
        ''}

        ${lib.optionalString (cfg.share != null) ''
          # Check share setting
          SHARE_VAL=$(${pkgs.jq}/bin/jq -r '.share // empty' "$CONFIG_FILE")
          if [ "$SHARE_VAL" = "${cfg.share}" ]; then
            echo "✓ share setting is correct: $SHARE_VAL"
          else
            echo "ERROR: share setting mismatch (expected: ${cfg.share}, got: $SHARE_VAL)"
            exit 1
          fi
        ''}

        ${lib.optionalString (cfg.smallModel != null) ''
          SMALL_MODEL=$(${pkgs.jq}/bin/jq -r '.agents.title.model // empty' "$CONFIG_FILE")
          if [ "$SMALL_MODEL" = "${cfg.smallModel}" ]; then
            echo "✓ title agent model is correct: $SMALL_MODEL"
          else
            echo "ERROR: title agent model mismatch (expected: ${cfg.smallModel}, got: $SMALL_MODEL)"
            exit 1
          fi
        ''}

        ${lib.optionalString (cfg.defaultAgent != null) ''
          DEFAULT_AGENT=$(${pkgs.jq}/bin/jq -r '.default_agent // empty' "$CONFIG_FILE")
          if [ "$DEFAULT_AGENT" = "${cfg.defaultAgent}" ]; then
            echo "✓ default_agent setting is correct: $DEFAULT_AGENT"
          else
            echo "ERROR: default_agent setting mismatch (expected: ${cfg.defaultAgent}, got: $DEFAULT_AGENT)"
            exit 1
          fi
        ''}

        ${lib.optionalString (cfg.shell != null) ''
          SHELL_VAL=$(${pkgs.jq}/bin/jq -r '.shell // empty' "$CONFIG_FILE")
          if [ "$SHELL_VAL" = "${cfg.shell}" ]; then
            echo "✓ shell setting is correct: $SHELL_VAL"
          else
            echo "ERROR: shell setting mismatch (expected: ${cfg.shell}, got: $SHELL_VAL)"
            exit 1
          fi
        ''}

        ${lib.optionalString (cfg.snapshot != null) ''
          SNAPSHOT=$(${pkgs.jq}/bin/jq -r '.snapshots // empty' "$CONFIG_FILE")
          if [ "$SNAPSHOT" = "${lib.boolToString cfg.snapshot}" ]; then
            echo "✓ snapshot setting is correct: $SNAPSHOT"
          else
            echo "ERROR: snapshots setting mismatch (expected: ${lib.boolToString cfg.snapshot}, got: $SNAPSHOT)"
            exit 1
          fi
        ''}

        echo "All checks passed!"
      '';
    };
  };
}
