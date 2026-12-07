#!/usr/bin/env node
// Installer for the grc-engineering-tools Claude Code marketplace.
// Wraps `claude plugin marketplace add` and `claude plugin install` so each
// plugin can be installed on its own: npx grc-engineering-tools install trestle opa
import { spawnSync } from "node:child_process";
import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const MARKETPLACE_SOURCE = "richardlzluo/grc-engineering-tools";
const root = join(dirname(fileURLToPath(import.meta.url)), "..");
const manifest = JSON.parse(
  readFileSync(join(root, ".claude-plugin", "marketplace.json"), "utf8"),
);
const MARKETPLACE = manifest.name;
const available = manifest.plugins.map((p) => p.name);

const USAGE = `Usage: npx grc-engineering-tools <command> [plugins...] [options]

Commands:
  list                      Show the plugins in the marketplace
  install <plugin...>       Install the named plugins (or --all)
  uninstall <plugin...>     Uninstall the named plugins (or --all)

Options:
  --all                     Every plugin in the marketplace
  -s, --scope <scope>       user (default), project, or local
  -h, --help                Show this help`;

function parseArgs(argv) {
  const opts = { command: undefined, plugins: [], all: false, scope: "user" };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === "-h" || a === "--help") opts.help = true;
    else if (a === "--all") opts.all = true;
    else if (a === "-s" || a === "--scope") opts.scope = argv[++i];
    else if (a.startsWith("--scope=")) opts.scope = a.slice(8);
    else if (!opts.command) opts.command = a;
    else opts.plugins.push(a);
  }
  return opts;
}

function claude(args) {
  const r = spawnSync("claude", args, { stdio: "inherit" });
  if (r.error?.code === "ENOENT") {
    console.error("The `claude` CLI was not found on PATH. Install Claude Code first.");
    process.exit(127);
  }
  return r.status ?? 1;
}

function resolvePlugins(opts) {
  const names = opts.all ? available : opts.plugins;
  if (names.length === 0) {
    console.error("Name at least one plugin, or pass --all. See `npx grc-engineering-tools list`.");
    process.exit(2);
  }
  const unknown = names.filter((n) => !available.includes(n));
  if (unknown.length) {
    console.error(`Unknown plugin(s): ${unknown.join(", ")}. Available: ${available.join(", ") || "(none yet)"}`);
    process.exit(2);
  }
  return names;
}

const opts = parseArgs(process.argv.slice(2));
if (opts.help || !opts.command) {
  console.log(USAGE);
  process.exit(opts.command || opts.help ? 0 : 1);
}
if (!["user", "project", "local"].includes(opts.scope)) {
  console.error(`Invalid scope: ${opts.scope}`);
  process.exit(2);
}

switch (opts.command) {
  case "list":
    for (const p of manifest.plugins) console.log(`${p.name.padEnd(12)} ${p.description ?? ""}`);
    if (!available.length) console.log("(no plugins published yet)");
    break;
  case "install": {
    const names = resolvePlugins(opts);
    // Adding a marketplace that is already configured is harmless; ignore its status.
    claude(["plugin", "marketplace", "add", MARKETPLACE_SOURCE]);
    let failed = 0;
    for (const n of names) failed += claude(["plugin", "install", `${n}@${MARKETPLACE}`, "--scope", opts.scope]) ? 1 : 0;
    process.exit(failed ? 1 : 0);
  }
  case "uninstall": {
    const names = resolvePlugins(opts);
    let failed = 0;
    for (const n of names) failed += claude(["plugin", "uninstall", `${n}@${MARKETPLACE}`]) ? 1 : 0;
    process.exit(failed ? 1 : 0);
  }
  default:
    console.error(`Unknown command: ${opts.command}\n\n${USAGE}`);
    process.exit(2);
}
