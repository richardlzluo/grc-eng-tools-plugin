#!/usr/bin/env node
// grc-engineering-tools: npx installer for the grc-engineering-tools Claude Code
// plugin marketplace.
//
//   npx grc-engineering-tools list
//   npx grc-engineering-tools install trestle c2pcli [--scope user|project|local]
//   npx grc-engineering-tools install --all
//   npx grc-engineering-tools uninstall trestle
//
// It is a thin wrapper around the `claude` CLI: it never copies plugin files
// itself. `install` runs `claude plugin marketplace add` and then
// `claude plugin install <name>@<marketplace>` for each plugin, so Claude Code
// fetches the plugins from GitHub and can update them later.
//
// Kept dependency-free (Node built-ins only, Node >= 18) so `npx` downloads
// one small tarball. The plugin list comes from the bundled marketplace.json,
// so publish a new npm version whenever a plugin is added or removed.
import { spawnSync } from "node:child_process";
import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

// GitHub `owner/repo` that hosts .claude-plugin/marketplace.json.
const MARKETPLACE_SOURCE = "richardlzluo/grc-engineering-tools";

// Package root: this file lives in <root>/bin/. In ESM there is no __dirname,
// so it is derived from import.meta.url.
const root = join(dirname(fileURLToPath(import.meta.url)), "..");

// marketplace.json is shipped in the npm package (see "files" in package.json).
// Its `name` is the marketplace id used in `<plugin>@<marketplace>`, and its
// `plugins` array is the source of truth for which plugins exist.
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

// Minimal argv parser: the first positional argument is the command, the
// rest are plugin names. Flags may appear anywhere. Scope is validated later.
function parseArgs(argv) {
  const opts = { command: undefined, plugins: [], all: false, scope: "user" };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === "-h" || a === "--help") opts.help = true;
    else if (a === "--all") opts.all = true;
    else if (a === "-s" || a === "--scope") opts.scope = argv[++i]; // consumes the next arg
    else if (a.startsWith("--scope=")) opts.scope = a.slice("--scope=".length);
    else if (!opts.command) opts.command = a;
    else opts.plugins.push(a);
  }
  return opts;
}

// Run `claude <args>` with the terminal attached, so the user sees Claude
// Code's own output and prompts. Returns the exit status (non-zero on failure).
// spawnSync with an argument array means no shell is involved, so plugin
// names are never shell-interpreted.
function claude(args) {
  const r = spawnSync("claude", args, { stdio: "inherit" });
  if (r.error?.code === "ENOENT") {
    console.error("The `claude` CLI was not found on PATH. Install Claude Code first.");
    process.exit(127); // conventional "command not found" status
  }
  // status is null when the child was killed by a signal; treat that as failure.
  return r.status ?? 1;
}

// Turn the command line into a list of plugin names to act on. Exits with
// status 2 (usage error) if none are given or any name is not in the marketplace.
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

// --- main ---------------------------------------------------------------
// Exit statuses: 0 success, 1 a `claude` command failed (or no command was
// given), 2 usage error, 127 `claude` not installed.

const opts = parseArgs(process.argv.slice(2));
if (opts.help || !opts.command) {
  console.log(USAGE);
  // Explicit --help succeeds; running with no command at all is an error.
  process.exit(opts.command || opts.help ? 0 : 1);
}
// These are the scopes `claude plugin install --scope` accepts.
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
    // Install each plugin even if an earlier one failed, then report overall failure.
    let failed = 0;
    for (const n of names) failed += claude(["plugin", "install", `${n}@${MARKETPLACE}`, "--scope", opts.scope]) ? 1 : 0;
    process.exit(failed ? 1 : 0);
  }
  case "uninstall": {
    const names = resolvePlugins(opts);
    // The marketplace itself is left configured; only the plugins are removed.
    let failed = 0;
    for (const n of names) failed += claude(["plugin", "uninstall", `${n}@${MARKETPLACE}`]) ? 1 : 0;
    process.exit(failed ? 1 : 0);
  }
  default:
    console.error(`Unknown command: ${opts.command}\n\n${USAGE}`);
    process.exit(2);
}
