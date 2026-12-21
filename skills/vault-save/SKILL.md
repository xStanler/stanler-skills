---
name: vault-save
description: Write what a future session needs to the shared agent memory vault (Obsidian): decisions, lessons learned, user preferences, project status, session log. Use after a decision, a bug root cause, a correction from the user, at the end of a chunk of work, before context is lost, or when the user says "remember this", "save to memory", "note this down", "log this session".
---

# vault-save

Write only what a fresh agent could not rediscover cheaply. Conventions are in `<vault>/AGENTS.md`; read it if you haven't this session. Vault: the path in your global rules ("Agent memory vault" block), else `$AGENT_VAULT`.

## What to save

| Happened | Goes to |
|---|---|
| Decision with a reason | `Projects/<p>/Decisions.md` (newest first, template `Templates/Decision entry.md`) |
| Lesson useful beyond this project (root cause, quirk, gotcha) | `Knowledge/<topic>.md` (template `Templates/Lesson.md`), plus a line in `Home.md` |
| Lesson only for this project | `Projects/<p>/Overview.md`, under a "Gotchas" heading |
| User preference or correction to how you work | `Knowledge/` note with `project: global` |
| Status change: done, next, blocked | update `Projects/<p>/Overview.md` Status/Next |
| End of a session or chunk of work | entry at the top of `Projects/<p>/Log.md` (template `Templates/Log entry.md`) |
| Long investigation | `Sessions/<date>-<p>-<slug>.md`, linked from the log entry |

## Steps

1. **Pick what's worth keeping.** Skip: code that is in the repo, git history, one-conversation details, guesses, raw logs, secrets/tokens/keys (never).
2. **Search first**: `rg -i "<keywords>" <vault>`. If a note covers it, update that note; don't add a near-duplicate. If it contradicts the new fact, fix it.
3. **Find the project**: `node <vault>/_scripts/vault-context.mjs` or grep `repo:` in `Projects/*/Overview.md`. No match and it's worth tracking: run `vault-init-project`.
4. **Write it.** Frontmatter on new notes (`type`, `project`, `tags`, `created`, `updated`). Absolute dates. Kebab-case or plain-title file names. Link the project overview with `[[Projects/<p>/Overview|<p>]]`. Set `updated` on anything you edit.
5. **Wire it in**: new Knowledge notes get a one-line entry in `Home.md`; new log/decision entries are on top of their files.
6. **Re-read the file right before editing** (other agents may be writing) and keep edits small.
7. Tell the user in one line what you saved and where.

## Quality bar

A good note says what, why, and when it applies, in a few lines. Replace "fixed the build" with "build failed because X; fix was Y; check Z first next time." If you'd skip reading it yourself next session, don't write it.

If the vault is a git repo, don't commit unless the user asks.
