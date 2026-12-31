import { execFileSync } from "node:child_process";

export interface RunOptions {
  cwd?: string;
  timeout?: number;
  input?: string;
  maxBuffer?: number;
}

export function runSync(command: string, args: string[], options: RunOptions = {}): string {
  const out = execFileSync(command, args, {
    encoding: "utf-8",
    timeout: options.timeout ?? 60_000,
    cwd: options.cwd,
    input: options.input,
    maxBuffer: options.maxBuffer ?? 10 * 1024 * 1024,
    stdio: options.input === undefined ? ["ignore", "pipe", "pipe"] : ["pipe", "pipe", "pipe"],
  });
  return out.trim();
}

export function runNixPkg(pkg: string, args: string[], options: RunOptions = {}): string {
  return runSync("nix", ["run", `nixpkgs#${pkg}`, "--", ...args], options);
}

export function errorOutput(error: any): string {
  return (
    error?.stderr?.toString().trim() ||
    error?.stdout?.toString().trim() ||
    `Exit code ${error?.status ?? 1}`
  );
}
