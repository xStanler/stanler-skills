---
name: vault-init-project
description: Register a project in the shared agent memory vault (Obsidian) so future sessions in that repo recall it automatically. Creates Projects/<name>/ with Overview, Decisions and Log and links it from Home.md. Use when the working directory has no project in the vault, when starting a new project, or when the user says "add this project to memory/the vault".
---

# vault-init-project

Vault: the path in your global rules ("Agent memory vault" block), else `$AGENT_VAULT`. It must already exist.

## Steps

1. **Check it isn't already there**: `node <vault>/_scripts/vault-context.mjs`, or grep `repo:` in `Projects/*/Overview.md`. A match means use `vault-save` instead.
2. **Gather facts** from the repo, not from guessing: README, manifest (package.json, Cargo.toml, ...), top-level folders, `git remote -v`. If the goal isn't clear, ask the user one question.
3. **Pick the name**: the repo folder name, kebab-case, unique under `Projects/`.
4. **Create** `Projects/<name>/Overview.md` from `Templates/Project Overview.md`. Fill in: goal, stack, status, next. Set `repo:` to the absolute working directory with forward slashes (`C:/Programowanie/foo`); several paths go comma-separated. The hook matches by this path prefix, so it must be right.
5. **Create** `Projects/<name>/Decisions.md` and `Projects/<name>/Log.md`, each with frontmatter (`type`, `project`, `created`, `updated`) and a `# <name> decisions` / `# <name> log` heading. Add a first log entry ("Registered in the vault").
6. **Link** it from `Home.md` under Projects: `- [[Projects/<name>/Overview|<name>]] — one-line purpose`.
7. Verify: run `node <vault>/_scripts/vault-context.mjs <repo path>` and confirm the project is picked up.
8. Tell the user the project name and what you recorded. If the repo has relevant decisions already written down (ADRs, docs), link or summarise them; don't copy them.
