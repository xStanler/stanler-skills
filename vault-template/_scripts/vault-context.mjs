#!/usr/bin/env node
// Prints the vault context for the current working directory.
// Used as a SessionStart hook (Claude Code passes JSON with "cwd" on stdin) or run by hand:
//   node vault-context.mjs [cwd]
// Never fails loudly: a hook must not break a session.
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const vault = process.env.AGENT_VAULT || path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const norm = (p) => path.resolve(p).replace(/\\/g, "/").replace(/\/+$/, "").toLowerCase();
const read = (f) => { try { return fs.readFileSync(f, "utf8"); } catch { return ""; } };
const stripFront = (s) => s.replace(/^---\r?\n[\s\S]*?\r?\n---\r?\n/, "");

async function stdinJson() {
  if (process.stdin.isTTY) return {};
  setTimeout(() => process.exit(0), 3000).unref(); // a hook gets its JSON at once; never hang if it does not
  let data = "";
  process.stdin.setEncoding("utf8");
  for await (const chunk of process.stdin) data += chunk;
  try { return JSON.parse(data); } catch { return {}; }
}

function repoOf(overview) {
  const m = overview.match(/^repo:\s*(.+)$/m);
  return m ? m[1].trim().replace(/^["']|["']$/g, "") : "";
}

function findProject(cwd) {
  const dir = path.join(vault, "Projects");
  let best = null;
  let names = [];
  try { names = fs.readdirSync(dir); } catch { return null; }
  for (const name of names) {
    const overviewPath = path.join(dir, name, "Overview.md");
    const text = read(overviewPath);
    if (!text) continue;
    // `repo:` may hold several paths separated by commas or semicolons.
    for (const r of repoOf(text).split(/[;,]/).map((x) => x.trim()).filter(Boolean)) {
      const rn = norm(r);
      if ((cwd === rn || cwd.startsWith(rn + "/")) && (!best || rn.length > best.len)) {
        best = { name, len: rn.length, overviewPath, text };
      }
    }
  }
  return best;
}

try {
  const input = process.argv[2] ? {} : await stdinJson();
  const cwd = norm(process.argv[2] || input.cwd || process.cwd());
  const out = [];
  out.push(`# Agent memory vault: ${vault.replace(/\\/g, "/")}`);
  out.push("Shared long-term memory. Protocol: AGENTS.md in the vault. Skills: vault-recall, vault-save, vault-init-project, vault-curate.");
  out.push("Write to the vault (vault-save) when you make a decision, learn a lesson, or finish a chunk of work a fresh session would need to know about. Never store secrets.");
  out.push("");

  const home = stripFront(read(path.join(vault, "Home.md"))).trim();
  if (home) out.push("## Home.md", home, "");

  const project = findProject(cwd);
  if (project) {
    out.push(`## Current project: ${project.name}`, stripFront(project.text).trim(), "");
    const log = stripFront(read(path.join(vault, "Projects", project.name, "Log.md")));
    const entries = log.split(/^(?=## )/m).filter((e) => e.startsWith("## ")).slice(0, 3);
    if (entries.length) out.push(`## Latest log entries (Projects/${project.name}/Log.md)`, entries.join("").trim(), "");
  } else {
    out.push("## Current project: none matched",
      `No project in the vault has \`repo:\` covering ${cwd}. If this is real work worth remembering, use vault-init-project.`, "");
  }
  process.stdout.write(out.join("\n") + "\n");
} catch (e) {
  process.stderr.write(`vault-context: ${e.message}\n`);
}
process.exit(0);
