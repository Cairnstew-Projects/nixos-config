import { homedir } from "node:os";
import { join } from "node:path";
import { existsSync, readFileSync } from "node:fs";

// Self-improvement guard for the checkpoint-carrying primary agents (build,
// researcher).
//
// The agents' prompts (modules/home/opencode/agents/{build,researcher}.md) bake
// a SELF_IMPROVE=true toggle that makes a post-task self-improvement CHECKPOINT
// mandatory: before the final summary the agent must explicitly evaluate whether
// this run produced a grounded lesson and either apply it (an append-only,
// evidence-backed edit committed as its OWN commit via the mechanical
// commit-helper tools/self-improve-commit.sh, carrying a "Self-Improve:" trailer)
// or explicitly state "no lessons this run". The checkpoint is required to be
// CONSIDERED, never to force an apply (forcing one every run manufactures noise).
// The prompt alone is soft: nothing at runtime enforces that the checkpoint
// actually happened. This sibling plugin closes that loop:
//
//   * When a session goes idle, look the session up in opencode.db's `session`
//     table. If its `agent` is `build` or `researcher` (the agents whose prompts
//     carry the toggle)...
//   * ...and the repo's live agent prompt still says SELF_IMPROVE=true (the
//     prompt itself tells agents to read the current value rather than trust a
//     stale baked copy)...
//   * ...and the session NEVER satisfied the checkpoint (no explicit "no lessons
//     this run" statement, and no "Self-Improve:" commit-trailer in its
//     transcript — i.e. no self-apply was made)...
//   * ...inject one reminder message into the session asking it to complete the
//     checkpoint before the final summary (apply or declare no lessons).
//
// It is deliberately a *reminder*, not a blocker: it never edits the session,
// never changes agent config, and never calls any goals tool (the goals MCP
// exposes no self-improvement tools anymore). It reads the transcript from
// opencode.db (bun:sqlite with node:sqlite fallback) because the SDK's
// session.messages API returns empty for another session at idle time.
//
// STORAGE (verified 2026-11-17 on desktop): the live tables are `session_v2`
// (has `agent`, `cost`, `tokens_*`) and `session_message` (assistant/user JSON
// with `data.content[]` blocks). The legacy `session`/`part` pair stopped being
// written on 2026-11-02, so querying it made this guard a silent no-op. Every
// lookup below tries the live table first and falls back for pre-migration rows.

function opencodeDbPath(): string {
  return process.env.SELF_IMPROVE_OPENCODE_DB ?? join(homedir(), ".local", "share", "opencode", "opencode.db");
}

// The plugin runs inside opencode's bundled Bun runtime, which provides
// `bun:sqlite` but NOT `node:sqlite` (verified in the retired triage-capture).
// Fall back to node:sqlite anyway so the same file runs on a plain-node host.
async function openDb(path: string): Promise<{ db: any; kind: string }> {
  try {
    const { Database } = await import("bun:sqlite");
    return { db: new Database(path, { readonly: true }), kind: "bun" };
  } catch {
    const { DatabaseSync } = await import("node:sqlite");
    return { db: new DatabaseSync(path, { readOnly: true }), kind: "node" };
  }
}

function queryGet(db: any, kind: string, sql: string, ...params: any[]): any | undefined {
  if (kind === "bun") return db.query(sql).get(...params);
  return db.prepare(sql).get(...params);
}

function queryAll(db: any, kind: string, sql: string, ...params: any[]): any[] {
  if (kind === "bun") return db.query(sql).all(...params);
  return db.prepare(sql).all(...params);
}

// The primary agents whose prompts carry the checkpoint toggle.
const CHECKPOINT_AGENTS: readonly string[] = ["build", "researcher"];

// The prompt for a given checkpoint agent lives under modules/home/opencode/agents/.
function agentPromptPath(directory: string, agent: string): string | null {
  const candidates = [
    join(directory, "modules", "home", "opencode", "agents", `${agent}.md`),
    // Allow running from a worktree or a subdir of the checkout.
    join(directory, "..", "modules", "home", "opencode", "agents", `${agent}.md`),
  ];
  for (const c of candidates) {
    if (existsSync(c)) return c;
  }
  return null;
}

function selfImproveEnabled(directory: string, agent: string): boolean {
  const p = agentPromptPath(directory, agent);
  if (!p) return false;
  try {
    const text = readFileSync(p, "utf-8");
    return /SELF_IMPROVE\s*=\s*true/.test(text);
  } catch {
    return false;
  }
}

// Did this session satisfy the self-improvement checkpoint? Under the single
// lineage there is no learning tool to observe; a session satisfies it by either
// (a) explicitly declaring "no lessons this run" (the build/researcher prompt's
// checkpoint semantics: required to CONSIDER, never forced to propose), or
// (b) reporting a self-apply — a commit carrying the "Self-Improve:" trailer that
// the commit-helper stamps. Either means the checkpoint ran; only when NEITHER
// appears should the guard remind.
function checkpointSatisfied(db: any, kind: string, sessionID: string): boolean {
  // Live storage: session_message.data.content[] text blocks.
  const messages = safeQueryAll(db, kind, "SELECT data FROM session_message WHERE session_id = ?", sessionID);
  for (const row of messages) {
    const data = parseJson(row.data);
    const content = Array.isArray(data?.content) ? data.content : [];
    for (const block of content) {
      if (block?.type === "text" && typeof block.text === "string" && textSatisfies(block.text)) return true;
    }
  }
  // Legacy fallback for rows written before 2026-11-02 (or on older installs).
  const parts = safeQueryAll(db, kind, "SELECT data FROM part WHERE session_id = ?", sessionID);
  for (const row of parts) {
    const data = parseJson(row.data);
    if (data?.type !== "text") continue;
    const text = typeof data.text === "string" ? data.text : "";
    if (textSatisfies(text)) return true;
  }
  return false;
}

// A missing table (schema differences across opencode versions) is "no rows".
function safeQueryAll(db: any, kind: string, sql: string, ...params: any[]): any[] {
  try {
    return queryAll(db, kind, sql, ...params);
  } catch {
    return [];
  }
}

function parseJson(value: any): any {
  if (typeof value !== "string") return value;
  try {
    return JSON.parse(value);
  } catch {
    return null;
  }
}

function textSatisfies(text: string): boolean {
  return /no lessons this run/i.test(text) || /no lessons\.?$/im.test(text.trim()) || /self-improve:/i.test(text);
}

// `session_v2` is the live table; `session` is the legacy fallback.
function sessionAgent(db: any, kind: string, sessionID: string): string | null {
  for (const table of ["session_v2", "session"] as const) {
    try {
      const row = queryGet(db, kind, `SELECT agent FROM ${table} WHERE id = ?`, sessionID);
      if (row?.agent) return row.agent;
    } catch {
      // Table absent on this opencode version — try the next one.
    }
  }
  return null;
}

export default {
  id: "nixos.self-improve-guard",
  async setup(ctx: any) {
    // OpenCode 2 loads plugins through a default export with `id` + `setup`.
    // The V1 named-export hook object is no longer executed; this is the
    // functional equivalent of the old `event: async ({event}) => …` hook.
    const directory: string = ctx.location?.directory ?? process.cwd();
    const controller = new AbortController();

    void (async () => {
      for await (const event of ctx.event.subscribe({
        types: ["session.idle"],
        signal: controller.signal,
      })) {
        // session.idle fires when the agent loop finishes a turn and the
        // session goes quiet — the natural point to check whether the
        // final-summary self-improvement pass was skipped. The payload shape
        // changed across V2 builds; accept the documented `properties` form
        // and the flat form.
        const sessionID =
          event?.properties?.sessionID ??
          event?.data?.sessionID ??
          event?.sessionID;
        if (!sessionID) continue;

        // Only guard the checkpoint-carrying agents (build, researcher).
        let agent: string | null = null;
        try {
          const open = await openDb(opencodeDbPath());
          try {
            agent = sessionAgent(open.db, open.kind, sessionID);
          } finally {
            open.db.close();
          }
        } catch {
          continue;
        }
        if (!agent || !CHECKPOINT_AGENTS.includes(agent)) continue;

        // Honour the live toggle: read the current value from the repo rather
        // than trusting a stale baked copy (exactly what the prompt tells the
        // agent to do).
        if (!selfImproveEnabled(directory, agent)) continue;

        // If the checkpoint already ran (a "no lessons this run" statement or
        // a "Self-Improve:" self-apply report), nothing to do.
        let alreadyRan = false;
        try {
          const open = await openDb(opencodeDbPath());
          try {
            alreadyRan = checkpointSatisfied(open.db, open.kind, sessionID);
          } finally {
            open.db.close();
          }
        } catch {
          continue;
        }
        if (alreadyRan) continue;

        try {
          // `synthetic` injects a message without starting a model turn.
          await ctx.session.synthetic({
            sessionID,
            text:
              "Reminder (self-improve-guard): this session's agent has SELF_IMPROVE=true " +
              "but neither a self-improvement commit (a 'Self-Improve:' trailer via " +
              "tools/self-improve-commit.sh) nor an explicit 'no lessons this run' statement " +
              "was recorded. Before your final summary, complete the checkpoint: capture any " +
              "grounded lesson against an allow-listed target through the commit-helper, or " +
              "explicitly state 'no lessons this run' if the checkpoint produced nothing " +
              "concrete.",
          });
        } catch {
          // Non-fatal — opencode may reject injecting into an idle session.
        }
      }
    })().catch(() => {
      // The subscription ends with the plugin/abort; never crash the server.
    });

    return () => controller.abort();
  },
};