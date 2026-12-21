---
name: vault-curate
description: Tidy the shared agent memory vault (Obsidian): file Inbox notes, merge duplicates, fix broken links and orphans, mark or fix stale notes, keep Home.md accurate, and trim bloated logs. Use when the user says "clean up the vault/memory", "curate", "memory is messy", or periodically after many sessions.
---

# vault-curate

Maintenance pass over the vault (path in your global rules "Agent memory vault" block, else `$AGENT_VAULT`). Conservative: fix and merge, rarely delete. Read `<vault>/AGENTS.md` first.

## Pass

1. **Survey**: list notes (`rg --files <vault> -g "*.md" -g "!_scripts"`), read `Home.md`, and skim recently changed notes.
2. **Inbox**: move each `Inbox/` note to its place (Knowledge, a project, Sessions) or merge it into an existing note. Add missing frontmatter.
3. **Duplicates**: notes covering the same fact: merge into the better one, keep unique details, leave no stub unless other notes link to it (then update those links).
4. **Links**: find `[[targets]]` that don't exist (fix the name or remove) and notes nothing links to (link from `Home.md` or the project overview, or merge if trivial). Check every project folder has Overview, Decisions, Log.
5. **Home.md**: every project and Knowledge note listed exactly once, one line each, no dead entries.
6. **Stale**: where a note names a file, tool, version or status you can check, check it. Fix it, or set `status: stale` in the frontmatter and add a line saying what to verify. Check each project's `repo:` path still exists.
7. **Logs**: if a `Log.md` is over ~200 lines, move entries older than ~3 months to `Projects/<p>/Log archive.md`. Never rewrite history, just move.
8. **Secrets**: scan for tokens, keys, passwords (`rg -i "(api[_-]?key|secret|token|password)\s*[:=]"`). Report hits to the user and remove them from the notes.
9. Update `updated:` on every note you changed.

## Rules

- Don't delete a note unless it's an exact duplicate or provably wrong. When unsure, mark it and ask.
- Don't reword content for style; fix facts and structure.
- Summarise at the end: moved N, merged N, fixed N links, flagged N stale, open questions for the user. Don't commit unless asked.
