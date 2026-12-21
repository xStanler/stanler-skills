---
name: ask-stanler
description: Pick the right skill, or chain of skills, from the stanler-skills pack for the task at hand, and switch skill modes (project, hackathon, planning, video, all). Use when unsure which skill fits, when starting a new task, when the user asks "which skill", "what should I use", "switch to hackathon mode", or when a skill you need is missing from your list.
---

# ask-stanler

Router over the stanler-skills pack. Skills are installed in groups, and a **mode** decides which groups the agent can see. Only the current mode's skills appear in your skill list.

## 1. Know the mode

Run `stanler-skills mode --show` to print the current mode and its skills. If the command is missing, the pack isn't installed: say so and stop.

## 2. Pick

Match the task to a row below and use the skills in that order. Skip a skill that isn't in your list; don't recreate its workflow from memory.

| Task | Mode | Chain |
|---|---|---|
| Vague idea, needs shaping | planning | `grilling` → `to-spec` → `to-tickets` |
| Idea with domain terms worth recording | planning | `grill-with-docs` → `to-spec` |
| Work bigger than one session | planning | `wayfinder` |
| Decision only someone else can answer | planning | `to-questionnaire` |
| Build from a spec or tickets | project | `implement` (with `tdd`) → `code-review` → `pr` |
| Bug, crash, slowdown | project | `diagnosing-bugs` |
| Unsure how a design or state model feels | project / hackathon | `prototype` |
| Module boundaries, refactor, testability | project | `codebase-design`, `improve-codebase-architecture` |
| Glossary, ADRs | project | `domain-modeling` |
| Manual setup only a human can do | project | `wizard` |
| Hackathon from the challenge page | hackathon | `hackathon` → `search-first` → `orch-build-mvp` → `browser-qa` → `ui-demo` + `frontend-slides` |
| Several independent tasks at once | hackathon | `dispatching-parallel-agents` |
| Generic-looking UI | any with ui-ux | `unslop`, `apple-design` for motion |
| Scroll-driven site or landing page | any with ui-ux | `scrolltide-ai-studio` |
| Copy an animation from a site or video | any with ui-ux | `reanimate` |
| Cut, convert, export video or audio | video | `ffmpeg-skill` |
| Video in React | video | `remotion-best-practices`, `cinetic`, `cartoon-3d-short` |
| Promo or launch video | video | `motionmaxxing` |
| Short with captions | video | `whisperx` → `captions` |
| Cut to the beat | video | `librosa-audio` → `ffmpeg-skill` |
| Minecraft short or story | video | `minecraft-shorts`, `minecraft-story` |
| Look something up properly | any with research | `research` |
| Learn a concept | any with research | `teach`, `visualize` |
| Issues and outside PRs | project | `triage` |
| End of session | project | `retro`, `handoff` |
| Write or edit a skill, AGENTS.md, CLAUDE.md | project | `writing-for-agents` |
| Need a skill the pack doesn't have | any | `find-skills` |
| Start of work: what did we decide before? | any | `vault-recall` |
| Decision, lesson, status worth keeping | any | `vault-save` (new repo: `vault-init-project`; messy vault: `vault-curate`) |

## 3. When the right skill is in another mode

Don't use or imitate it. Tell the user which mode has it and offer the switch, for example: "`tdd` is in project mode. Switch with `stanler-skills mode project`?" Switch only when they agree. The switch takes effect in new sessions (some agents pick it up sooner).

In hackathon mode, prefer speed: no interviews, no test-first ceremony, ship the demo path.

## 4. Say what you picked

Before starting, say in one line which skills you'll use and in what order.
