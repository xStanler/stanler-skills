# Agent memory vault

Shared long-term memory for every AI agent (Claude Code, Codex, Gemini, ...) and for the human, who browses it in Obsidian.
This folder is a plain Markdown vault. You don't need Obsidian running: read and write files directly.

If you only remember one thing: **read `Home.md` first, write down what a future session would regret not knowing, and never invent memories.**

## Layout

| Path | What lives there |
|---|---|
| `Home.md` | Index. Links to every project and to the main Knowledge notes. Keep it short. |
| `Projects/<name>/Overview.md` | Goal, repo path(s), stack, current status, open questions. Frontmatter `repo:` maps a working directory to the project. |
| `Projects/<name>/Decisions.md` | Append-only list of decisions with the reason. |
| `Projects/<name>/Log.md` | Append-only, newest on top: one short entry per working session. |
| `Knowledge/<topic>.md` | One reusable lesson per note, useful across projects (tool quirks, patterns, gotchas, user preferences). |
| `Sessions/` | Optional longer session write-ups. Most sessions only need a `Log.md` entry. |
| `Inbox/` | Unsorted notes. `vault-curate` files them away. |
| `Templates/` | Note templates. Copy the structure, fill the frontmatter. |
| `_scripts/` | Helper scripts (`vault-context.mjs` prints the context for a working directory). |

## Reading (start of a session)

1. Read `Home.md`.
2. Find the project: the SessionStart hook prints it, or grep `repo:` in `Projects/*/Overview.md` for the current directory.
3. Read that project's `Overview.md`, the top of `Log.md`, and `Decisions.md` if you are about to decide something.
4. Before non-trivial work, search the vault for the topic (`rg -i "<term>" <vault>`), including `Knowledge/`.
5. Treat notes as claims that were true when written. If a note names a file, flag or version, verify it before relying on it. If a note is wrong, fix it.

## Writing

Write when something happened that a fresh session could not rediscover cheaply:

- a **decision** and why (including the option you rejected),
- a **lesson**: a bug root cause, a tool quirk, a thing that wasted an hour,
- the user's **preferences or corrections** to how you work,
- the project's **status** change: what is done, what is next, what is blocked.

Do not write: code that is already in the repo, git history, secrets or tokens, raw logs, anything only relevant to this one conversation, or things you are guessing.

Rules:

- **One fact, one place.** Search before creating. Update an existing note instead of adding a near-duplicate.
- **Frontmatter on every note**: `type` (`project` | `decision` | `lesson` | `session` | `reference`), `project` (or `global`), `tags`, `created`, `updated` (ISO dates). Update `updated` when you edit.
- **Link with `[[wikilinks]]`** to the project overview and related notes. A note nothing links to is lost. Add new Knowledge notes to the list in `Home.md`.
- **Absolute dates** (`2026-12-21`), never "today" or "last week".
- **Log entries** are 2-5 lines: what was done, what is next, which notes changed. Newest on top.
- **Concise.** A note is a few lines to a page. Link instead of copying.
- **Never delete others' notes without a reason**; mark stale notes `status: stale` or fix them. Deleting is for exact duplicates and notes you can prove are wrong.
- Several agents may write at once. Re-read a file right before editing it and keep edits small.

## Skills

If your agent has them, use: `vault-recall` (read), `vault-save` (write), `vault-init-project` (new project), `vault-curate` (tidy up). They encode the rules above.

## Privacy

This vault may be synced or committed. Never store credentials, API keys, personal data about third parties, or anything the user asked to keep out.
