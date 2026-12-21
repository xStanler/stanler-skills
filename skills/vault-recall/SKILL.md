---
name: vault-recall
description: Read the shared agent memory vault (Obsidian) before working, to recall earlier decisions, lessons, project status and user preferences from past sessions and other projects. Use at the start of a session or task, when the user says "remember", "what did we decide", "last time", "recall", "check the vault/memory", or before a non-trivial decision in a project that may have history.
---

# vault-recall

Read the memory first; don't rediscover what an earlier session already learned.

## Find the vault

The vault path is in your global rules (the "Agent memory vault" block), else `$AGENT_VAULT`. If you can't find it or it doesn't exist, say so and stop; the pack installer (`stanler-skills`) creates it.

## Steps

1. If the SessionStart hook already printed vault context, use it; otherwise run `node <vault>/_scripts/vault-context.mjs` from the working directory and read the output. It gives `Home.md`, the matching project's `Overview.md`, and the latest `Log.md` entries.
2. For the task at hand, search for its terms: `rg -i -l "<term>" <vault> --glob "!_scripts"`, then read the best hits. Try 2-3 synonyms. Look in `Knowledge/` for cross-project lessons and in `Projects/<name>/Decisions.md` before deciding anything.
3. Follow `[[wikilinks]]` one hop when a note points at something relevant.
4. Report to the user in two or three lines what you found that matters ("Last session we chose X because Y; Z is still open"). If nothing relevant exists, say that plainly.

## Rules

- Notes are claims from the past. If one names a file, flag, version or status, verify it against the repo before acting on it. If it's wrong, fix the note (see `vault-save`).
- The user's current instruction wins over a note. If they conflict, tell the user and update the note after.
- Read-only: don't write anything from this skill.
- No project matched for the working directory but the work looks long-lived: suggest `vault-init-project`.
