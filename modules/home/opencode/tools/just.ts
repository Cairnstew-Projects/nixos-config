import { execFileSync } from "node:child_process";

function splitArgs(input: string | undefined): string[] {
  if (!input) return [];
  const args: string[] = [];
  const re = /"([^"]*)"|'([^']*)'|(\S+)/g;
  let match: RegExpExecArray | null;
  while ((match = re.exec(input)) !== null) {
    args.push(match[1] ?? match[2] ?? match[3]);
  }
  return args;
}

export default {
  description: "Run just command recipes. Use 'list' to see all available recipes. Use 'run <recipe>' to execute a specific recipe with optional arguments.",
  args: {
    action: {
      type: "string",
      description: "Either 'list' to show available recipes, or the recipe name to run (e.g. 'check', 'fmt', 'update').",
    },
    arguments: {
      type: "string",
      description: "Additional arguments to pass to the recipe (e.g. hostname for 'test' or 'activate').",
    },
  },
  async execute(args: { action?: string; arguments?: string }) {
    try {
      const flakeDir = process.env.PWD || ".";
      const action = args.action || "list";

      if (action === "list") {
        let out: string;
        try {
          out = execFileSync("just", ["--list"], {
            encoding: "utf-8",
            timeout: 60_000,
            cwd: flakeDir,
            stdio: ["ignore", "pipe", "pipe"],
          });
        } catch {
          out = execFileSync("nix", ["run", ".#just", "--", "--list"], {
            encoding: "utf-8",
            timeout: 60_000,
            cwd: flakeDir,
            stdio: ["ignore", "pipe", "pipe"],
          });
        }
        return `Available just recipes:\n\n${out}`;
      }

      if (!/^[A-Za-z0-9._-]+$/.test(action)) {
        return `just: invalid recipe name: ${action}`;
      }

      const out = execFileSync("just", [action, ...splitArgs(args.arguments)], {
        encoding: "utf-8",
        timeout: 300_000,
        cwd: flakeDir,
        maxBuffer: 10 * 1024 * 1024,
        stdio: ["ignore", "pipe", "pipe"],
      });

      if (out.trim()) {
        return out;
      }

      return `✓ just ${action} completed successfully`;
    } catch (e: any) {
      const stderr = e.stderr || "";
      const stdout = e.stdout || "";
      const action = args.action || "list";
      return `just ${action} failed:\n${(stdout + stderr).trim()}`;
    }
  },
};
