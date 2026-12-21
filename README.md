# stanler-skills

My agent skill pack. It installs itself, with the same result on **Windows, macOS and Linux**:
one command on a fresh machine, then start your agent.

- **Website**: [xstanler.github.io/stanler-skills](https://xstanler.github.io/stanler-skills/), every skill and guide
- **Agents**: Claude Code, Codex CLI, Cursor and Gemini CLI, any of them
- **Skills**: 52 picked skills in 10 groups. The installer lets you [pick which groups you want](#choosing-skills)
- **Modes**: [switch which skills agents see](#modes), so hackathon work doesn't pull in slow planning skills
  and project work doesn't get hackathon shortcuts: `stanler-skills mode hackathon`
- **Pinned**: every skill comes from its author's repo at an exact commit in `skills.lock`, like `lazy-lock.json`.
  Nothing third-party is copied into this repo
- **Skill awareness**: agents [check their skills](#skill-awareness) before starting a task

---

## Install

### Windows (PowerShell)

```powershell
irm https://raw.githubusercontent.com/xStanler/stanler-skills/master/install.ps1 | iex
```

### macOS / Linux

```sh
curl -fsSL https://raw.githubusercontent.com/xStanler/stanler-skills/master/install.sh | bash
```

Needs `git` (on Windows: `winget install Git.Git`). Some skills need their own tools; see the
[skill tables](#skills).

### Choosing skills

The installer asks three things. Everything is checked; uncheck what you don't need. Press **Tab** on a group
to open it and pick single skills:

```
◆  Which skills do you want?
│  up/down move  space toggle  tab open/close a group  a all/none  enter confirm
│    ◼ > Planning            6/6: shape an idea before code: interviews, specs, tickets, roadmaps
│    ◼ > Project coding      9/9: careful work on a real project: TDD, reviews, architecture, debugging
│  ❯ ▣ v Competitive coding  7/9: hackathons and fast vibecoding: MVP first, demo, pitch
│        ◼ prototype                    throwaway prototype for one design question
│        ◻ hackathon                    challenge page -> working demo, prize tracks, tickets
│        ◼ orch-build-mvp               MVP in thin slices, builder + checker agents
│        …
│    ◼ > Video & audio       11/11: ffmpeg, Remotion, shorts, captions, transcription, music analysis
│    …
└
◆  Which agents should get the skills?
│    ◼ Claude Code  ~\.claude\skills
│    ◼ Codex CLI    ~\.agents\skills
│    …
└
◆  Remind Claude to check its skills on each prompt?
│  ● Smart     skip short replies like 'yes' or 'continue' (~25 tokens a prompt)
│  ○ Always    every prompt
│  ○ Off       rely on the CLAUDE.md rule only
└
```

| Key | On a group | On a skill |
|---|---|---|
| Space | all its skills on, or all off | that skill on / off |
| Tab | open / close it (one group open at a time) | close its group |
| → / ← | open / close it | |
| a | every skill on, or every skill off | |

`◼` all on, `▣` some on, `◻` none. A skill in two groups (like `prototype`) is one skill: ticking it in one group
ticks it in the other. Agents found on the machine are pre-checked.

Your choice is saved in `~/.stanler-skills/settings.conf`: the exact skills you ticked, and which ones you've been
shown. A skill **added to the pack later** is on if you use one of its groups (a group with a ticked skill of its own),
off otherwise.

**Change it later**, add or remove skills and agents, with `--update`. It pulls the latest pack and shows the same
checklists with your current choice. Skills you untick are removed:

```sh
stanler-skills --update
```

Without asking (automation): `STANLER_SKILLS_GROUPS=all` or a list such as `STANLER_SKILLS_GROUPS=planning,video`,
`STANLER_SKILLS_SKIP=hackathon,caveman` to leave single skills out, `STANLER_SKILLS_AGENTS=all` or `claude,codex`,
`STANLER_SKILLS_HOOK=smart|always|off`, and for the [memory group](#memory-shared-obsidian-vault) `STANLER_SKILLS_VAULT=<folder>` and `STANLER_SKILLS_OBSIDIAN=off`.

### What the script does

| Step | Windows | macOS / Linux |
|---|---|---|
| Clone the pack to | `~\.stanler-skills\pack` | `~/.stanler-skills/pack` |
| Choose groups, agents, reminder | checklists ([above](#choosing-skills)) | same |
| Fetch skills | shallow, sparse `git fetch` of each repo at its pinned commit, only the skill's folder | same |
| Store them in | `~\.stanler-skills\store` | `~/.stanler-skills/store` |
| Link them into the agents | junctions (no admin needed) | symlinks |
| Skills rule | a marked block in `CLAUDE.md` / `AGENTS.md` / `GEMINI.md` | same |
| Reminder hook | the `stanler-skills` Claude Code plugin | same |
| `stanler-skills` command | `~\.local\bin\stanler-skills.cmd`, added to user PATH | `~/.local/bin/stanler-skills`, PATH in `.zshrc`/`.bashrc` |

Where each agent gets its skills:

| Agent | Skills folder | Rule file |
|---|---|---|
| Claude Code | `~/.claude/skills` | `~/.claude/CLAUDE.md` |
| Codex CLI | `~/.agents/skills` | `~/.codex/AGENTS.md` |
| Cursor | `~/.cursor/skills` | none: paste [`rules/skills-rule.md`](rules/skills-rule.md) into *Cursor Settings → Rules → User Rules* |
| Gemini CLI | `~/.gemini/skills` | `~/.gemini/GEMINI.md` |

Running it again is safe: it only fetches skills whose pinned commit changed. A download that stalls for a minute
is retried once. When it finishes, **open a new terminal** for the `stanler-skills` command and a **new agent session**
for the skills.

### Already have skills installed?

Only folders named like a skill in the pack are touched. Everything else in your skills folders stays.

| What's there | What happens |
|---|---|
| A link (e.g. made by `npx skills`) | replaced with a link to the pack's copy |
| A real folder | moved to `~/.stanler-skills/backups/<date-time>/<agent>/` |
| Your text in `CLAUDE.md` / `AGENTS.md` / `GEMINI.md` | kept; the pack's rule goes in its own marked block below it |

### The `stanler-skills` command

| Command | What it does |
|---|---|
| `stanler-skills` | Pull the latest pack, fetch changed skills, relink for the current mode |
| `stanler-skills --update` | The same, and show the checklists to change groups, agents and the reminder |
| `stanler-skills mode` | Pick a mode from a list |
| `stanler-skills mode <name>` | Switch straight to a mode |
| `stanler-skills mode --show` | Print the current mode, its visible skills and the hidden ones |
| `stanler-skills --list` | Every skill by group: visible, hidden or not installed |
| `stanler-skills --uninstall` | Remove the pack. Asks what: skill links, rule blocks, reminder hook, the command, downloaded skills (all checked). Backups are kept |
| `stanler-skills --help` | List the options |

---

## Modes

A mode decides which of your installed groups are **linked** into the agents' skills folders. Skills outside the
mode stay downloaded, but agents can't see them, so they can't be used by accident. Switching takes a second and
applies to new agent sessions.

```
◆  Which skills should agents see?
│  ○ All        every installed skill
│  ○ Project    careful work on a real project
│  ● Hackathon  fast: no interviews, no TDD ceremony
│  ○ Planning   think it through before any code
│  ○ Video      making videos and audio
└
```

| Mode | Groups | For |
|---|---|---|
| `all` | everything installed | the default |
| `project` | planning, project coding, git & workflow, UI/UX, research, agent tooling, general, memory | careful work on a real project |
| `hackathon` | competitive coding, UI/UX, research, general, memory | fast: no interviews, no TDD ceremony |
| `planning` | planning, research, general, memory | think it through before any code |
| `video` | video & audio, UI/UX, research, general, memory | making videos and audio |

`ask-stanler` is visible in every mode. A skill in several groups (like `prototype` or `caveman`) is visible when any
of its groups is. Modes live in [`modes.conf`](modes.conf): change them or add your own.

If an agent needs a skill from another mode, it tells you and suggests the switch instead of doing that job by hand.

---

## Skills

### Core (always installed)

| Skill | What it is |
|---|---|
| `ask-stanler` | picks the right skill or chain of skills for a task, and suggests a mode switch when it's in another mode |

### Planning

| Skill | What it is | From |
|---|---|---|
| `grilling` | asks question after question about a plan until there are no gaps left | [mattpocock/skills](https://github.com/mattpocock/skills) |
| `grill-with-docs` | grilling that writes ADRs and a glossary as it goes | mattpocock/skills |
| `to-spec` | turns the conversation into a spec on your issue tracker | mattpocock/skills |
| `to-tickets` | breaks a spec into small end-to-end tickets with blocking edges | mattpocock/skills |
| `to-questionnaire` | turns a decision you can't make alone into a questionnaire for someone else | mattpocock/skills |
| `wayfinder` | plans work too big for one session as a map of decision tickets | mattpocock/skills |

### Project coding

| Skill | What it is | From |
|---|---|---|
| `implement` | builds a piece of work from a spec or tickets | mattpocock/skills |
| `tdd` | test-first: failing test, make it pass, clean up | mattpocock/skills |
| `diagnosing-bugs` | a loop for hard bugs and slowdowns: reproduce, guess, confirm, fix | mattpocock/skills |
| `code-review` | reviews a branch against your coding rules and the original spec | mattpocock/skills |
| `codebase-design` | vocabulary for modules with simple interfaces that hide a lot | mattpocock/skills |
| `improve-codebase-architecture` | finds weak module boundaries, shows them in an HTML report | mattpocock/skills |
| `domain-modeling` | keeps the glossary and ADRs up to date | mattpocock/skills |
| `prototype` | throwaway prototype to answer one design question (also in competitive coding) | mattpocock/skills |
| `wizard` | interactive bash script that walks you through manual setup steps | mattpocock/skills |

### Competitive coding

| Skill | What it is | From |
|---|---|---|
| `hackathon` | from the challenge page to a working demo: prize tracks, idea, tickets, parallel agents | [draht-dev/draht](https://github.com/draht-dev/draht) |
| `orch-build-mvp` | MVP from a spec in thin end-to-end slices, one agent builds and another checks | [affaan-m/everything-claude-code](https://github.com/affaan-m/everything-claude-code) |
| `search-first` | looks for an existing package, MCP server or repo before writing code | everything-claude-code |
| `ui-demo` | records a polished demo video of your web app with Playwright | everything-claude-code |
| `frontend-slides` | animated HTML pitch slides, or converts a PowerPoint | everything-claude-code |
| `browser-qa` | quick check after deploying: console errors, speed, forms, screenshots | everything-claude-code |
| `dispatching-parallel-agents` | splits independent tasks across parallel subagents | [obra/superpowers](https://github.com/obra/superpowers) |
| `prototype`, `caveman` | shared with project coding and general | |

### Git & workflow

| Skill | What it is | From |
|---|---|---|
| `pr` | writes pull request descriptions | mattpocock/skills |
| `triage` | moves issues and outside PRs through triage, writes briefs an agent can act on | mattpocock/skills |
| `retro` | retrospective on a coding session | mattpocock/skills |
| `handoff` | condenses the conversation into a document another agent can pick up | mattpocock/skills |

### UI/UX

| Skill | What it is | From |
|---|---|---|
| `apple-design` | Apple-style interface design and spring motion, for the web | [boraoztunc/skills](https://github.com/boraoztunc/skills) |
| `unslop` | turns generic AI-looking UI into a designed interface | [heydamir/unslop](https://github.com/heydamir/unslop) |
| `scrolltide-ai-studio` | scroll-driven sites (parallax, pinned scenes), checked with screenshots | [scrolltide/ai-studio-skill](https://github.com/scrolltide/ai-studio-skill) |
| `reanimate` | copies an animation from a site or video and checks it frame by frame | [NiazMorshed2007/reanimate](https://github.com/NiazMorshed2007/reanimate) |

### Video & audio

| Skill | What it is | From | Needs |
|---|---|---|---|
| `ffmpeg-skill` | cut, convert, export video and audio, then check the output | [kajisho5/ffmpeg-skill](https://github.com/kajisho5/ffmpeg-skill) | FFmpeg 6.1+, Python 3.10+ |
| `remotion-best-practices` | official best practices for video in React | [remotion-dev/skills](https://github.com/remotion-dev/skills) | Node |
| `video-editing` | editing pipeline for real footage: FFmpeg, Remotion, ElevenLabs, fal.ai | everything-claude-code | |
| `captions` | word-synced captions for Shorts as a green-screen clip | [fahniazz/claude-shorts-skills](https://github.com/fahniazz/claude-shorts-skills) | |
| `cartoon-3d-short` | vertical cartoon story shorts, three.js in Remotion | fahniazz/claude-shorts-skills | Node |
| `minecraft-shorts` | Minecraft short scripts from proven formats | fahniazz/claude-shorts-skills | |
| `minecraft-story` | "In this world…" Minecraft stories rendered in Remotion (instructions in Indonesian) | fahniazz/claude-shorts-skills | Node |
| `cinetic` | Remotion motion library for directing, animating and scoring films | [Leonxlnx/cinetic](https://github.com/Leonxlnx/cinetic) | Node |
| `motionmaxxing` | brand promos and launch videos with GSAP, reviews its own render | [Tejashmakwana/motionmaxxing](https://github.com/Tejashmakwana/motionmaxxing) | |
| `whisperx` | speech to text with per-word timestamps and speakers | [ThePlasmak/whisperx](https://github.com/ThePlasmak/whisperx) | Python, whisperx |
| `librosa-audio` | music analysis: tempo, beats, pitch, separating vocals and drums | [xjtulyc/awesome-rosetta-skills](https://github.com/xjtulyc/awesome-rosetta-skills) | Python, librosa |

### Research & learning

| Skill | What it is | From |
|---|---|---|
| `research` | researches a question from primary sources, saves findings as Markdown | mattpocock/skills |
| `teach` | teaches a concept inside your workspace | mattpocock/skills |
| `visualize` | interactive offline simulations and visual lessons | [Aaryan1524/Visualize](https://github.com/Aaryan1524/Visualize) |

### Agent tooling

| Skill | What it is | From |
|---|---|---|
| `writing-for-agents` | how to write skills, AGENTS.md and CLAUDE.md | mattpocock/skills |
| `find-skills` | finds and installs a skill when you ask "is there a skill for X" | [vercel-labs/skills](https://github.com/vercel-labs/skills) |

### Memory (shared Obsidian vault)

Gives every agent long-term memory across sessions and projects: a vault of plain Markdown that agents read and write, and that you browse in Obsidian. **Ticking any of these installs Obsidian** (winget on Windows, brew cask on macOS, flatpak on Linux) and sets the vault up.

| Skill | What it does |
|---|---|
| `vault-recall` | read the vault before working: decisions, lessons, project status |
| `vault-save` | save decisions, lessons, preferences and session logs |
| `vault-init-project` | register a repo so later sessions find its notes by working directory |
| `vault-curate` | file the inbox, merge duplicates, fix links, flag stale notes |

What the installer does for this group: asks for the vault folder (default `~/Vault`; `STANLER_SKILLS_VAULT`), copies `vault-template/` into it without overwriting your notes, adds it to Obsidian's vault list, adds a Claude Code SessionStart hook that prints the project's context, and writes a short "Agent memory vault" block into the rules file of each selected agent (CLAUDE.md, AGENTS.md, GEMINI.md). `STANLER_SKILLS_OBSIDIAN=off` skips installing Obsidian; `STANLER_SKILLS_OBSIDIAN_DIR` sets where winget puts it. Unticking the skills removes the hook and blocks; the vault and Obsidian stay. Needs Node.js.

### General purpose

| Skill | What it is | From |
|---|---|---|
| `caveman` | very short replies that keep every technical fact (also in competitive coding) | [JuliusBrussee/caveman](https://github.com/JuliusBrussee/caveman) |
| `wait-what` | makes the agent explain its last message again, more clearly | mattpocock/skills |

---

## Skill awareness

Agents load every skill's name and description when a session starts, but often start working without checking
them. Three things fix that:

| | What | Cost |
|---|---|---|
| **Rule** | a short block in the agent's global rules file: check your skills before a task, say which you use | ~80 tokens a session |
| **Router** | the `ask-stanler` skill: maps tasks to skills and chains, e.g. hackathon → search-first → orch-build-mvp → ui-demo | ~50 tokens until it's used |
| **Reminder hook** | Claude Code only: one line added to your prompts. *Smart* skips short replies like "yes" or "continue" | ~25 tokens a prompt |

The biggest cost is the number of installed skills (each adds its description to every session), not these three.
That's what groups and modes are for.

---

## Everyday use

| Task | How |
|---|---|
| Switch mode | `stanler-skills mode` (or `mode hackathon`), then start a new agent session |
| Which skill fits? | ask the agent, or `/ask-stanler` in Claude Code |
| See what's installed | `stanler-skills --list` |
| Add / remove skills or agents | `stanler-skills --update` (Tab opens a group) |
| Turn the reminder on or off | `stanler-skills --update`, or `hook = off` in `~/.stanler-skills/settings.conf` |
| Get newer skill versions | `stanler-skills` (pulls the pack with its updated `skills.lock`) |
| Something broke | run `stanler-skills` again; failed fetches are listed with their error |
| Uninstall | `stanler-skills --uninstall` |

---

## Layout

```
install.ps1 / install.sh       installers
skills.lock                    every skill: groups, source repo, pinned commit, path (commit it)
groups.conf                    the groups, in checklist order
hints.conf                     one-line hint per skill, shown when a group is open
modes.conf                     the modes and their groups
skills/
  ask-stanler/                 the router skill (this repo's own skills live here)
rules/skills-rule.md           the rule block added to CLAUDE.md / AGENTS.md / GEMINI.md
claude-plugin/                 the reminder hook, as a Claude Code plugin
.claude-plugin/marketplace.json   lets Claude Code install that plugin from this repo
scripts/bump.sh                moves skills.lock to the latest commits
scripts/setup-vault.mjs        sets up (or removes) the memory vault, called by the installers
vault-template/                the starting vault the memory group copies to your machine
```

On your machine:

```
~/.stanler-skills/
  pack/                        this repo (when installed with the one-liner)
  store/<skill>/               the downloaded skills
  settings.conf                your skills, agents, mode, reminder (edit it, then run stanler-skills)
  installed.conf               which commit each stored skill came from
  backups/                     anything the installer had to move out of the way
```

**Updating skill versions:** `scripts/bump.sh` moves every repo in `skills.lock` to its latest commit (or
`scripts/bump.sh owner/repo` for one) and prints compare links. Check what changed, run the installer, commit
`skills.lock`. Other machines get it with `stanler-skills`.

**Adding a skill:** one line in `skills.lock`:

```
# name          groups              repo                commit                                    path
my-skill        competitive-coding  someone/their-repo  0123456789abcdef0123456789abcdef01234567  skills/my-skill
```

For a skill at the root of its repo, the path is `.`, and an optional last column lists what to copy
(`SKILL.md,scripts,references`) or what to leave out (`!gallery`). Your own skills go in `skills/<name>/` with
repo `local`. Add its hint to `hints.conf`, and a row to `ask-stanler`'s table so the router knows it.

## Credits

Every skill except `ask-stanler` is the work of its author and keeps its license: MIT for most, Apache-2.0 for
`caveman` and `motionmaxxing`, CC-BY-4.0 for `unslop`, and the repo's own terms for `scrolltide-ai-studio`,
`remotion-best-practices`, `whisperx` and `librosa-audio`. They are fetched from their repos, never copied here.
This repo (installers, config, `ask-stanler`) is [MIT](LICENSE).
