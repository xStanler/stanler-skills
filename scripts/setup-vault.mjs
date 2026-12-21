#!/usr/bin/env node
// Sets up (or removes) the agent memory vault. Called by install.ps1 / install.sh; safe to run by hand.
//
//   node setup-vault.mjs --vault <dir> [--rules f1,f2] [--claude-settings <settings.json>] [--no-obsidian-register]
//   node setup-vault.mjs --remove --vault <dir> [--rules f1,f2] [--claude-settings <settings.json>]
//
// Setup (idempotent):
//   - copies vault-template/ into the vault; existing files are never overwritten, except _scripts/ (kept current)
//   - registers the vault in Obsidian's vault list when Obsidian has no entry for it
//   - adds a SessionStart hook to Claude Code's settings.json that prints the vault context
//   - adds a marked "Agent memory vault" block to each rules file (CLAUDE.md, AGENTS.md, GEMINI.md)
// Remove: takes the hook and the rule blocks out. Notes and the vault itself are never deleted.
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import crypto from "node:crypto";
import { fileURLToPath } from "node:url";

const START = "<!-- agent-vault:start -->";
const END = "<!-- agent-vault:end -->";
const here = path.dirname(fileURLToPath(import.meta.url));
const template = path.resolve(here, "..", "vault-template");

const args = process.argv.slice(2);
const flag = (n) => args.includes(`--${n}`);
const opt = (n) => { const i = args.indexOf(`--${n}`); return i >= 0 ? args[i + 1] : undefined; };
const list = (s) => (s ? s.split(",").map((x) => x.trim()).filter(Boolean) : []);

const vault = opt("vault") && path.resolve(opt("vault").replace(/^~(?=$|[\\/])/, os.homedir()));
const rules = list(opt("rules"));
const claudeSettings = opt("claude-settings");
const remove = flag("remove");
const fwd = (p) => p.replace(/\\/g, "/");
const log = (m) => console.log(m);

if (!vault) { console.error("setup-vault: --vault is required"); process.exit(2); }

// ---- rules block
function ruleBlock() {
  return `${START}
## Agent memory vault

Shared long-term memory for all agents, an Obsidian vault of plain Markdown at \`${fwd(vault)}\`.
At the start of work read \`${fwd(vault)}/AGENTS.md\` and \`Home.md\` (Claude Code's SessionStart hook prints the project context for you; other agents run \`node "${fwd(vault)}/_scripts/vault-context.mjs"\` from the project folder).
Use the skills \`vault-recall\` (read), \`vault-save\` (write decisions, lessons, status), \`vault-init-project\` (new project), \`vault-curate\` (tidy up). Never store secrets in it.
${END}`;
}
function setBlock(file, on) {
  let text = "";
  try { text = fs.readFileSync(file, "utf8"); } catch { if (!on) return false; }
  const re = new RegExp(`\\r?\\n?${START}[\\s\\S]*?${END}\\r?\\n?`);
  let next = text.replace(re, "\n").replace(/\s+$/, "");
  if (on) next = (next ? next + "\n\n" : "") + ruleBlock();
  if (next) next += "\n";
  if (next === text) return false;
  fs.mkdirSync(path.dirname(file), { recursive: true });
  fs.writeFileSync(file, next);
  return true;
}

// ---- Claude Code hook
const isOurs = (h) => (h.hooks || []).some((x) => typeof x.command === "string" && x.command.includes("vault-context.mjs"));
function setHook(file, on) {
  let raw = "";
  try { raw = fs.readFileSync(file, "utf8"); } catch { if (!on) return false; }
  let json;
  try { json = raw.trim() ? JSON.parse(raw.replace(/^\uFEFF/, "")) : {}; } catch (e) { log(`  could not parse ${file} (${e.message}): hook not changed`); return false; }
  const before = JSON.stringify(json);
  json.hooks = json.hooks || {};
  const rest = (json.hooks.SessionStart || []).filter((h) => !isOurs(h));
  if (on) {
    rest.push({
      matcher: "startup|resume|clear|compact",
      hooks: [{ type: "command", command: `node "${fwd(path.join(vault, "_scripts", "vault-context.mjs"))}"`, timeout: 15 }],
    });
  }
  if (rest.length) json.hooks.SessionStart = rest; else delete json.hooks.SessionStart;
  if (!Object.keys(json.hooks).length) delete json.hooks;
  if (JSON.stringify(json) === before) return false;
  if (raw && !fs.existsSync(file + ".bak-vault")) fs.writeFileSync(file + ".bak-vault", raw);
  fs.mkdirSync(path.dirname(file), { recursive: true });
  fs.writeFileSync(file, JSON.stringify(json, null, 2) + "\n");
  return true;
}

// ---- template copy
function copyDir(src, dst, overwrite) {
  let n = 0;
  for (const e of fs.readdirSync(src, { withFileTypes: true })) {
    const s = path.join(src, e.name), d = path.join(dst, e.name);
    if (e.isDirectory()) { fs.mkdirSync(d, { recursive: true }); n += copyDir(s, d, overwrite || e.name === "_scripts"); }
    else if (!fs.existsSync(d) || (overwrite && !fs.readFileSync(s).equals(fs.readFileSync(d)))) { fs.copyFileSync(s, d); n++; }
  }
  return n;
}

// ---- Obsidian vault list
function obsidianConfigFile() {
  if (process.platform === "win32") return path.join(process.env.APPDATA || path.join(os.homedir(), "AppData", "Roaming"), "obsidian", "obsidian.json");
  if (process.platform === "darwin") return path.join(os.homedir(), "Library", "Application Support", "obsidian", "obsidian.json");
  return path.join(process.env.XDG_CONFIG_HOME || path.join(os.homedir(), ".config"), "obsidian", "obsidian.json");
}
function registerInObsidian() {
  const file = obsidianConfigFile();
  let cfg = {};
  const existed = fs.existsSync(file);
  if (existed) { try { cfg = JSON.parse(fs.readFileSync(file, "utf8").replace(/^\uFEFF/, "")); } catch { return "could not parse Obsidian's config: vault not registered"; } }
  cfg.vaults = cfg.vaults || {};
  const same = (p) => path.resolve(p).toLowerCase() === vault.toLowerCase();
  if (Object.values(cfg.vaults).some((v) => v && v.path && same(v.path))) return "already in Obsidian's vault list";
  cfg.vaults[crypto.randomBytes(8).toString("hex")] = { path: vault, ts: Date.now(), ...(existed ? {} : { open: true }) };
  fs.mkdirSync(path.dirname(file), { recursive: true });
  fs.writeFileSync(file, JSON.stringify(cfg));
  return "added to Obsidian's vault list";
}

// ---- run
if (remove) {
  let changed = 0;
  if (claudeSettings && setHook(claudeSettings, false)) { log("  removed the SessionStart hook"); changed++; }
  for (const f of rules) if (setBlock(f, false)) { log(`  removed the vault block from ${f}`); changed++; }
  log(changed ? `Vault wiring removed. The vault at ${vault} is untouched.` : "Nothing to remove.");
} else {
  if (!fs.existsSync(template)) { console.error(`setup-vault: template not found at ${template}`); process.exit(1); }
  fs.mkdirSync(vault, { recursive: true });
  const n = copyDir(template, vault, false);
  log(`  vault ${vault}: ${n} files written${n ? "" : " (nothing new)"}`);
  if (!flag("no-obsidian-register")) log(`  Obsidian: ${registerInObsidian()}`);
  if (claudeSettings) log(`  Claude Code SessionStart hook: ${setHook(claudeSettings, true) ? "added" : "already set"}`);
  for (const f of rules) log(`  ${f}: ${setBlock(f, true) ? "vault block written" : "up to date"}`);
}
