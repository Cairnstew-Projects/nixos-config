import { spawnSync } from "node:child_process";
import { homedir } from "node:os";
import { basename, join } from "node:path";

// Notify when a primary OpenCode chat finishes.
//
// OpenCode 2 fires `session.idle` when the agent loop finishes a turn and the
// session goes quiet. We look the session up in the live `session_v2` table:
// subagent sessions (`parent_id` set) are skipped, and the session title,
// agent and idle outcome become the notification text. The actual desktop
// notification goes through `notify-send`, which Caelestia's notification
// daemon displays with the custom `opencode` icon.

type SessionRow = {
  parent_id: string | null;
  title: string | null;
  agent: string | null;
  idle_outcome: string | null;
  directory: string | null;
};

function opencodeDbPath(): string {
  return process.env.OPENCODE_DB ?? join(homedir(), ".local", "share", "opencode", "opencode.db");
}

// Same DB access pattern as self-improve-guard.ts: OpenCode's bundled Bun
// provides `bun:sqlite`; fall back to node:sqlite for plain-node hosts.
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

function notify(summary: string, body: string, urgency: "normal" | "critical"): void {
  const args = ["-a", "OpenCode", "-i", "opencode", "-u", urgency, summary, body];
  const candidates = [
    process.env.OPENCODE_NOTIFY_SEND,
    "notify-send",
    "/run/current-system/sw/bin/notify-send",
    `/etc/profiles/per-user/${process.env.USER ?? ""}/bin/notify-send`,
    join(homedir(), ".nix-profile", "bin", "notify-send"),
  ].filter((candidate): candidate is string => Boolean(candidate));

  for (const bin of candidates) {
    const result = spawnSync(bin, args, { stdio: "ignore", timeout: 5000 });
    if (result.status === 0) return;
  }
}

export default {
  id: "nixos.notify-complete",
  async setup(ctx: any) {
    const controller = new AbortController();

    void (async () => {
      for await (const event of ctx.event.subscribe({
        types: ["session.idle"],
        signal: controller.signal,
      })) {
        const sessionID =
          (event as any)?.properties?.sessionID ??
          (event as any)?.data?.sessionID ??
          (event as any)?.sessionID;
        if (!sessionID) continue;

        let row: SessionRow | null = null;
        try {
          const open = await openDb(opencodeDbPath());
          try {
            row = queryGet(
              open.db,
              open.kind,
              "SELECT parent_id, title, agent, idle_outcome, directory FROM session_v2 WHERE id = ?",
              sessionID,
            ) ?? null;
          } finally {
            open.db.close();
          }
        } catch {
          // Schema/DB unavailable: still fall back to a generic completion
          // notification rather than dropping the event.
        }

        // Subagent sessions are background workers; only primary chats should
        // interrupt the user with a notification.
        if (row?.parent_id) continue;

        const outcome = row?.idle_outcome ?? "";
        const failed = outcome === "failed";
        const interrupted = outcome === "interrupted";
        const summary = failed
          ? "OpenCode — chat failed"
          : interrupted
            ? "OpenCode — chat interrupted"
            : "OpenCode — chat complete";

        const sessionTitle = (row?.title ?? "").trim();
        const dir = row?.directory ? basename(row.directory) : "";
        const body = sessionTitle
          ? dir
            ? `${sessionTitle} (${dir})`
            : sessionTitle
          : dir
            ? `Finished in ${dir}`
            : "Chat finished";

        notify(summary, body, failed ? "critical" : "normal");
      }
    })().catch(() => {
      // The subscription ends with the plugin/abort; never crash the server.
    });

    return () => controller.abort();
  },
};
