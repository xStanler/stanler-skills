// Builds the website into _site/ from skills.lock, groups.conf, modes.conf, hints.conf and README.md.
// No dependencies: node site/build.mjs
import { readFileSync, writeFileSync, mkdirSync, rmSync, cpSync } from "node:fs";
import { createHash } from "node:crypto";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const ROOT = join(dirname(fileURLToPath(import.meta.url)), "..");
const OUT = join(ROOT, "_site");
const ORIGIN = "https://xstanler.github.io";
const BASE = "/stanler-skills/";
const HOME = ORIGIN + BASE;
const REPO = "https://github.com/xStanler/stanler-skills";
const RAW = "https://raw.githubusercontent.com/xStanler/stanler-skills/master";
const PS = `irm ${RAW}/install.ps1 | iex`;
const SH = `curl -fsSL ${RAW}/install.sh | bash`;

const read = (f) => readFileSync(join(ROOT, f), "utf8").replace(/\r/g, "");
const rows = (f) => read(f).split("\n").filter((l) => l.trim() && !l.startsWith("#"));
const conf = (f) => rows(f).map((l) => l.split("|").map((c) => c.trim()));
const esc = (s) => s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
const code = (s) => esc(s).replace(/`([^`]+)`/g, "<code>$1</code>");
const cap = (s) => s[0].toUpperCase() + s.slice(1);

// ---------- data
const groups = conf("groups.conf").map(([id, label, hint]) => ({ id, label, hint }));
const hints = Object.fromEntries(conf("hints.conf"));
const readme = {};
for (const l of read("README.md").split("\n## Skills\n")[1].split("\n## ")[0].split("\n")) {
  const c = l.split("|").map((x) => x.trim());
  const m = c[1]?.match(/^`([^`]+)`$/);
  if (m) readme[m[1]] = { desc: c[2], needs: c[4] || "" };
}
const skills = rows("skills.lock").map((l) => {
  const [name, g, repo, commit, path] = l.trim().split(/\s+/);
  const local = repo === "local";
  const sub = path === "." ? "" : "/" + path;
  return {
    name, groups: g.split(","), repo: local ? "xStanler/stanler-skills" : repo, commit: local ? null : commit,
    desc: cap(readme[name]?.desc || hints[name] || " ").trim(), needs: readme[name]?.needs ?? "",
    url: local ? `${REPO}/tree/master${sub}` : `https://github.com/${repo}/tree/${commit}${sub}`,
  };
});
const missing = skills.filter((s) => !s.desc).map((s) => s.name);
if (missing.length) throw new Error("No description in README.md or hints.conf: " + missing.join(", "));
const byName = Object.fromEntries(skills.map((s) => [s.name, s]));
const core = skills.filter((s) => s.groups.includes("core"));
const inGroup = (id) => skills.filter((s) => s.groups.includes(id));
const modes = conf("modes.conf").map(([id, label, g, hint]) => {
  const ids = g === "*" ? groups.map((x) => x.id) : g.split(",");
  return { id, label, hint, groups: ids, skills: skills.filter((s) => s.groups.some((x) => x === "core" || ids.includes(x))) };
});
const agents = [["Claude Code", "claude", "~/.claude/skills", "~/.claude/CLAUDE.md"], ["Codex CLI", "codex", "~/.agents/skills", "~/.codex/AGENTS.md"], ["Cursor", "cursor", "~/.cursor/skills", "Paste it into User Rules yourself"], ["Gemini CLI", "gemini", "~/.gemini/skills", "~/.gemini/GEMINI.md"]];
const N = skills.length - core.length;
const sources = new Set(skills.filter((s) => s.commit).map((s) => s.repo)).size;

// ---------- assets
rmSync(OUT, { recursive: true, force: true });
mkdirSync(OUT, { recursive: true });
cpSync(join(ROOT, "site/assets"), join(OUT, "assets"), { recursive: true });
cpSync(join(ROOT, "site/root"), OUT, { recursive: true }); // files that must sit at the top, such as Google's verification
const asset = (f) => `${BASE}assets/${f}?v=${createHash("sha1").update(readFileSync(join(ROOT, "site/assets", f))).digest("hex").slice(0, 8)}`;

// ---------- pieces
const skillLink = (n) => {
  if (!byName[n]) throw new Error("The site mentions a skill that isn't in skills.lock: " + n);
  return `<a class="sk" href="${BASE}skills/#${n}">${n}</a>`;
};
const cmd = (text, label) => `<div class="cmd"><pre tabindex="0"${label ? ` aria-label="${esc(label)}"` : ""}><code>${esc(text)}</code></pre><button type="button" class="copy" hidden>Copy</button></div>`;
const install = () => `<div class="install" data-carve>
  <div class="os" role="group" aria-label="Operating system" hidden><button type="button" data-os="sh" aria-pressed="true">macOS / Linux</button><button type="button" data-os="ps" aria-pressed="false">Windows</button></div>
  <div data-for="sh"><p class="oslabel">macOS / Linux</p>${cmd(SH, "Install command for macOS and Linux")}</div>
  <div data-for="ps"><p class="oslabel">Windows (PowerShell)</p>${cmd(PS, "Install command for Windows PowerShell")}</div>
</div>`;

const nav = [["skills/", "Skills"], ["hackathon/", "Hackathon"], ["project-coding/", "Project coding"], ["video/", "Video"], ["install/", "Install"]];

// One hill per group, one contour ring per skill.
function hill(g, i, under) {
  const n = inGroup(g.id).length, gap = 12, r0 = 13, R = r0 + gap * (n - 1), S = Math.round(R * 1.2 + 5);
  const ring = (r) => {
    const t = r / R, P = 72, pts = [];
    for (let p = 0; p < P; p++) {
      const a = (p / P) * Math.PI * 2;
      const w = 1 + (0.11 * Math.sin(2 * a + i * 1.9) + 0.06 * Math.sin(3 * a + i * 2.7 + t) + 0.03 * Math.sin(5 * a + i + t * 2)) * (0.5 + t * 0.5);
      const dx = (1 - t) * R * 0.1 * Math.cos(i * 2.1), dy = (1 - t) * R * 0.1 * Math.sin(i * 2.1);
      pts.push(`${(dx + r * w * Math.cos(a)).toFixed(1)} ${(dy + r * w * Math.sin(a)).toFixed(1)}`);
    }
    return `M${pts.join("L")}Z`;
  };
  let s = "";
  for (let k = n - 1; k >= 0; k--) s += `<path style="--h:${n < 2 ? 1 : (1 - k / (n - 1)).toFixed(2)}" d="${ring(r0 + gap * k)}"/>`;
  return `<a class="hill${under ? " under" : ""}" id="hill-${g.id}" data-group="${g.id}" href="${BASE}skills/#group-${g.id}"><svg viewBox="${-S} ${-S} ${S * 2} ${S * 2}" style="--d:${S * 2}" aria-hidden="true">${s}</svg><span><b>${esc(g.label)}</b> ${n}</span></a>`;
}

const modeMap = () => {
  const cur = modes.find((m) => m.id === "hackathon") ?? modes[0];
  return `<section class="wrap modes" id="modes">
  <h2>Switch modes, and the skills you don’t need go under water</h2>
  <p class="lead">Every hill is a group of skills, and every ring is one skill. The squares above the map are the same skills: filled means visible. A mode decides which groups your agent can see. The rest stay downloaded but hidden, so a hackathon never turns into a requirements interview, and a real project never gets hackathon shortcuts.</p>
  <div class="modebar" role="group" aria-label="Mode">${modes.map((m) => `<button type="button" data-mode="${m.id}" data-groups="${m.groups.join(" ")}" data-count="${m.skills.length}" data-hint="${esc(cap(m.hint))}" aria-pressed="${m === cur}">${esc(m.label)}</button>`).join("")}</div>
  <div class="film" aria-hidden="true">${skills.map((s) => `<i data-in="${modes.filter((m) => m.skills.includes(s)).map((m) => m.id).join(" ")}"${cur.skills.includes(s) ? "" : ' class="off"'}></i>`).join("")}</div>
  <div class="map"><svg class="cross" aria-hidden="true"><defs><pattern id="x" width="104" height="104" patternUnits="userSpaceOnUse"><path d="M47 52h10M52 47v10"/></pattern></defs><rect width="100%" height="100%" fill="url(#x)" stroke="none"/></svg>${groups.map((g, i) => hill(g, i, !cur.groups.includes(g.id))).join("")}</div>
  <div class="modeout"><p aria-live="polite" id="modetext"><b>${cur.skills.length} of ${skills.length} skills visible.</b> ${esc(cap(cur.hint))}.</p>${cmd(`stanler-skills mode ${cur.id}`, "Command for this mode")}</div>
  <p class="note">The count includes the router skill ${skillLink("ask-stanler")}, which is visible in every mode. A skill that sits in two groups is counted once. A switch applies to new agent sessions.</p>
</section>`;
};

// A skill in two groups gets its id only once, so the anchors stay unique.
const table = (list, { seen = new Set(), ids = true } = {}) => `<div class="scroll"><table class="skills"><thead><tr><th scope="col">Skill</th><th scope="col">What it does</th><th scope="col">Source, at the pinned commit</th></tr></thead><tbody>${list.map((s) => {
  const id = ids && !seen.has(s.name) ? ` id="${s.name}"` : "";
  seen.add(s.name);
  return `<tr${id} data-skill><th scope="row"><a href="${ids ? "" : BASE + "skills/"}#${s.name}">${s.name}</a></th><td>${code(s.desc)}${s.needs ? `<span class="needs">Needs ${esc(s.needs)}</span>` : ""}</td><td><a href="${s.url}">${esc(s.repo)}</a></td></tr>`;
}).join("")}</tbody></table></div>`;

const chain = (names) => `<ol class="chain">${names.map((n) => `<li>${skillLink(n)}<p>${code(byName[n].desc)}</p></li>`).join("")}</ol>`;

const faq = [
  ["What is an agent skill?", "A folder with a `SKILL.md` file that teaches a coding agent how to do one job, such as reviewing a branch or recording a demo. The agent reads each skill’s name and description when a session starts, and opens the full instructions only when a task fits."],
  ["Which agents does stanler-skills work with?", "Claude Code, Codex CLI, Cursor and Gemini CLI, on Windows, macOS and Linux. The installer finds the agents on your machine and you choose which of them get the skills."],
  ["How is it different from installing skills one by one?", "It is a chosen set with one installer. You pick groups or single skills from a checklist, every skill is pinned to an exact commit, and modes let you hide whole groups without uninstalling them."],
  ["Do more skills cost more tokens?", "Yes. Each visible skill adds its name and description to every session. That is the main reason for groups and modes: hidden skills cost nothing."],
  ["Who wrote the skills?", `Their original authors, in ${sources} public repositories. The installer downloads each skill from its author’s repository, and it keeps its own license. Only the \`ask-stanler\` router comes from this project.`],
  ["Is it safe to install skills from other people?", "Skills are instructions and scripts your agent may follow, so treat them like any other dependency. Every source link on the skills page opens the exact commit you would get, and nothing changes on your machine until you run `stanler-skills` again."],
  ["Does it install anything besides skills?", "Only if you choose the Memory group. Its skills give your agents long-term notes in a folder of plain Markdown files, and ticking them installs Obsidian (with winget, brew or flatpak) so you can read the notes, and sets up that folder. Everything else is just skills. Untick the group, or set `STANLER_SKILLS_OBSIDIAN=off`, to skip Obsidian."],
  ["How do I remove it?", "Run `stanler-skills --uninstall`. It asks what to remove, leaves your own skills and notes alone, and keeps the backups it made."],
];

// ---------- page shell
const pages = [];
function page({ path, title, desc, h1, sub, body, hero = false, schema = [], crumb, index = true }) {
  const url = HOME + path;
  const graph = [...schema];
  if (crumb) graph.push({ "@type": "BreadcrumbList", itemListElement: [{ "@type": "ListItem", position: 1, name: "stanler-skills", item: HOME }, { "@type": "ListItem", position: 2, name: crumb, item: url }] });
  const html = `<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${esc(title)}</title>
<meta name="description" content="${esc(desc)}">
${index ? `<link rel="canonical" href="${url}">` : `<meta name="robots" content="noindex">`}
<meta name="color-scheme" content="light dark">
<meta property="og:type" content="website">
<meta property="og:site_name" content="stanler-skills">
<meta property="og:title" content="${esc(title)}">
<meta property="og:description" content="${esc(desc)}">
<meta property="og:url" content="${url}">
<meta property="og:image" content="${HOME}assets/og.png">
<meta property="og:image:width" content="1200">
<meta property="og:image:height" content="630">
<meta property="og:image:alt" content="Layered paper contours split by a black canyon, with the name stanler-skills">
<meta name="twitter:card" content="summary_large_image">
<link rel="icon" href="${asset("favicon.svg")}" type="image/svg+xml">
<link rel="alternate" type="text/plain" href="${BASE}llms.txt" title="Summary for AI agents">
<link rel="alternate" type="application/json" href="${BASE}skills.json" title="All skills as JSON">
<link rel="preload" href="${BASE}assets/archivo.woff2" as="font" type="font/woff2" crossorigin>
<link rel="stylesheet" href="${asset("style.css")}">
<script>try{var t=localStorage.getItem("theme");if(t)document.documentElement.dataset.theme=t}catch(e){}document.documentElement.classList.add("js")</script>
<script src="${asset("terrain.js")}" defer></script>
<script src="${asset("site.js")}" defer></script>
<script src="${asset("dive.js")}" defer></script>
${graph.length ? `<script type="application/ld+json">${JSON.stringify({ "@context": "https://schema.org", "@graph": graph }).replace(/</g, "\\u003c")}</script>` : ""}
</head>
<body>
<a class="skip" href="#main">Skip to content</a>
<header class="top"><a class="name" href="${BASE}">stanler-skills</a>
<nav aria-label="Main">${nav.map(([p, l]) => `<a href="${BASE}${p}"${p === path ? ' aria-current="page"' : ""}>${l}</a>`).join("")}<a href="${REPO}">GitHub</a></nav>
<button type="button" id="theme" hidden>Dark theme</button></header>
<main id="main">
<div class="poster${hero ? " big" : ""}">
<div class="panel"><canvas aria-hidden="true"></canvas><div class="carved">
<h1 data-carve>${hero ? h1 : esc(h1)}</h1>
<p class="sub" data-carve>${sub}</p>
${hero ? install() : ""}
</div></div>
${hero ? `<p class="spine" aria-hidden="true"><b>stanler</b><span>skills</span></p>
<ul class="strip"><li><a href="${BASE}skills/"><b>${N}</b> skills</a></li><li><a href="#groups"><b>${groups.length}</b> groups</a></li><li><a href="#modes"><b>${modes.length}</b> modes</a></li><li><a href="${BASE}install/#agents"><b>${agents.length}</b> agents</a></li><li class="wide"><a href="${BASE}install/">Windows, macOS and Linux</a></li></ul>` : ""}
</div>
${body}
</main>
<footer><div class="wrap"><p>stanler-skills is free and open source under the <a href="${REPO}/blob/master/LICENSE">MIT license</a>. Each skill keeps its author’s license.</p><p>For AI agents: <a href="${BASE}llms.txt">llms.txt</a>, <a href="${BASE}llms-full.txt">llms-full.txt</a>, <a href="${BASE}skills.json">skills.json</a></p><p>An independent project, not affiliated with Anthropic, OpenAI, Cursor or Google.</p></div></footer>
</body>
</html>
`;
  const file = path === "404.html" ? path : path + "index.html";
  mkdirSync(dirname(join(OUT, file)), { recursive: true });
  writeFileSync(join(OUT, file), html);
  if (index) pages.push({ path, url, title, desc });
}

// ---------- home
const app = {
  "@type": ["SoftwareApplication", "SoftwareSourceCode"], "@id": HOME + "#app", name: "stanler-skills", url: HOME,
  description: `A pack of ${N} agent skills for Claude Code, Codex CLI, Cursor and Gemini CLI, with an installer and switchable modes.`,
  applicationCategory: "DeveloperApplication", operatingSystem: "Windows, macOS, Linux", codeRepository: REPO,
  license: "https://opensource.org/license/mit", offers: { "@type": "Offer", price: "0", priceCurrency: "USD" },
  author: { "@type": "Person", name: "xStanler", url: "https://github.com/xStanler" }, image: HOME + "assets/og.png",
  keywords: "agent skills, Claude Code skills, Codex skills, Cursor skills, Gemini CLI skills, SKILL.md, hackathon",
};
page({
  path: "", hero: true,
  title: "stanler-skills: agent skills for Claude Code, Codex, Cursor and Gemini CLI",
  desc: `Install ${N} agent skills for Claude Code, Codex CLI, Cursor and Gemini CLI with one command. Pick groups, switch modes for projects, hackathons or video.`,
  h1: "<b>Agent skills</b> for Claude Code, Codex, Cursor and Gemini CLI",
  sub: `stanler-skills installs ${N} picked skills with one command, and lets you switch which ones your agent sees.`,
  schema: [{ "@type": "WebSite", name: "stanler-skills", url: HOME }, app, { "@type": "FAQPage", mainEntity: faq.map(([q, a]) => ({ "@type": "Question", name: q, acceptedAnswer: { "@type": "Answer", text: a.replace(/`/g, "") } })) }],
  body: `${modeMap()}
<section class="wrap" id="groups"><h2>${N} skills in ${groups.length} groups</h2>
<p class="lead">Take everything, whole groups, or single skills. The installer shows a checklist, and you can change your mind later with <code>stanler-skills --update</code>.</p>
<dl class="groups">${groups.map((g) => `<div><dt><a href="${BASE}skills/#group-${g.id}">${esc(g.label)}</a></dt><dd><p>${esc(cap(g.hint))}.</p><p class="list">${inGroup(g.id).map((s) => skillLink(s.name)).join(" ")}</p></dd></div>`).join("")}</dl></section>
<section class="wrap" id="how"><h2>What the installer does</h2>
<ol class="steps">
<li><h3>Asks what you want</h3><p>Which skills, which agents, and whether Claude Code should get a short reminder to check its skills. Everything starts checked.</p></li>
<li><h3>Downloads from the authors</h3><p>Each skill comes from its own repository at the exact commit in <a href="${REPO}/blob/master/skills.lock">skills.lock</a>. Nothing is copied into this project.</p></li>
<li><h3>Links them into your agents</h3><p>One copy on disk, linked into each agent’s skills folder. A folder of yours with the same name is moved to a backup first.</p></li>
</ol>
<p><a href="${BASE}install/">Read the install guide</a> for every command, automation and uninstalling.</p></section>
<section class="wrap" id="guides"><h2>Which skill do I use when?</h2>
<p class="lead">Ask your agent. The router skill ${skillLink("ask-stanler")} matches a task to a skill or a chain of them. These guides show the same chains:</p>
<ul class="guides"><li><a href="${BASE}hackathon/">Skills for a hackathon</a>, from the challenge page to the pitch</li><li><a href="${BASE}project-coding/">Skills for a real project</a>, from a vague idea to a reviewed pull request</li><li><a href="${BASE}video/">Skills for video and audio</a>, from raw footage to a captioned short</li></ul></section>
<section class="wrap" id="questions"><h2>Questions</h2><dl class="faq">${faq.map(([q, a]) => `<div><dt>${esc(q)}</dt><dd>${code(a)}</dd></div>`).join("")}</dl></section>`,
});

// ---------- skills
const seen = new Set();
page({
  path: "skills/", crumb: "Skills",
  title: `All ${N} agent skills by group | stanler-skills`,
  desc: `${N} agent skills for planning, TDD, code review, hackathons, UI design, ffmpeg, Remotion and research, each linked to its author's repo at a pinned commit.`,
  h1: `All ${N} agent skills, by group`, sub: "Every source link opens the exact version you would install.",
  schema: [{ "@type": "ItemList", name: "Skills in stanler-skills", numberOfItems: skills.length, itemListElement: skills.map((s, i) => ({ "@type": "ListItem", position: i + 1, name: s.name, description: s.desc.replace(/`/g, ""), url: `${HOME}skills/#${s.name}` })) }],
  body: `<div class="wrap catalog"><div class="filter" hidden><label for="q">Find a skill</label><input id="q" type="search" placeholder="video, review, hackathon…" autocomplete="off"><p id="found" aria-live="polite"></p></div>
${groups.map((g) => `<section id="group-${g.id}"><h2>${esc(g.label)}</h2><p>${esc(cap(g.hint))}. Visible in these modes: ${modes.filter((m) => m.groups.includes(g.id)).map((m) => m.id).join(", ")}.</p>${table(inGroup(g.id), { seen })}</section>`).join("\n")}
<section id="core"><h2>Router</h2><p>Always installed and visible in every mode.</p>${table(core, { seen })}</section></div>`,
});

// ---------- guides
const guide = (o) => page({ ...o, body: `<article class="wrap guide">${o.body}</article>` });
guide({
  path: "hackathon/", crumb: "Hackathon",
  title: "Claude Code skills for hackathons | stanler-skills",
  desc: "A chain of agent skills for a hackathon: read the challenge page, find existing code, build an MVP in slices, check the deploy, record the demo, make slides.",
  h1: "Agent skills for a hackathon", sub: "From the challenge page to a pitch, without interviews or test-first ceremony.",
  body: `<h2>Switch to hackathon mode</h2><p>Planning and project skills ask a lot of questions and write tests first. That is right for a real project and too slow for a weekend. Hackathon mode hides them.</p>${cmd("stanler-skills mode hackathon")}
<h2>The chain, in order</h2>${chain(["hackathon", "search-first", "orch-build-mvp", "browser-qa", "ui-demo", "frontend-slides"])}
<h2>Also useful under time pressure</h2><ul class="plain"><li>${skillLink("dispatching-parallel-agents")} when you have several independent tasks at once.</li><li>${skillLink("prototype")} when you can’t decide how something should feel.</li><li>${skillLink("caveman")} when you want short answers that still keep the facts.</li><li>${skillLink("unslop")} when the interface looks generic the night before judging.</li></ul>
<h2>Install only this group</h2><p>Choose Competitive coding in the installer, or skip the questions. This one is for Claude Code on macOS and Linux:</p>${cmd(`curl -fsSL ${RAW}/install.sh | STANLER_SKILLS_GROUPS=competitive-coding STANLER_SKILLS_AGENTS=claude STANLER_SKILLS_HOOK=smart bash`)}<p>On Windows, see <a href="${BASE}install/#automation">installing without questions</a>.</p>`,
});
guide({
  path: "project-coding/", crumb: "Project coding",
  title: "Claude Code skills for planning, TDD and code review | stanler-skills",
  desc: "Agent skills for careful work on a real codebase: question the plan, write a spec, split tickets, build test-first, review the branch and debug hard bugs.",
  h1: "Agent skills for a real project", sub: "Question the plan, write it down, build it test-first, then review it.",
  body: `<h2>Switch to project mode</h2><p>Project mode shows planning, coding, git, design and research skills, and hides the hackathon and video groups.</p>${cmd("stanler-skills mode project")}
<h2>From a vague idea to tickets</h2>${chain(["grilling", "to-spec", "to-tickets"])}<p>If the work is too big for one session, start with ${skillLink("wayfinder")}. If it has terms worth writing down, use ${skillLink("grill-with-docs")} in place of grilling.</p>
<h2>From a ticket to a pull request</h2>${chain(["implement", "tdd", "code-review", "pr"])}
<h2>When something is wrong</h2><ul class="plain"><li>${skillLink("diagnosing-bugs")} for a crash, a hard bug or a slowdown.</li><li>${skillLink("codebase-design")} and ${skillLink("improve-codebase-architecture")} when modules are hard to test or change.</li><li>${skillLink("triage")} for issues and outside pull requests.</li></ul>
<h2>At the end of a session</h2><p>${skillLink("retro")} looks back at how the session went, and ${skillLink("handoff")} writes the document the next agent picks up from.</p>
<h2>Only planning, no code yet</h2><p>Planning mode leaves just the planning, research and general skills visible.</p>${cmd("stanler-skills mode planning")}`,
});
guide({
  path: "video/", crumb: "Video",
  title: "Claude Code skills for video: ffmpeg, Remotion, captions | stanler-skills",
  desc: "Agent skills for video and audio editing: ffmpeg cuts and exports, Remotion video in React, word-synced captions, WhisperX transcription and beat analysis.",
  h1: "Agent skills for video and audio", sub: "Cut footage, render video from code, caption it and time it to the music.",
  body: `<h2>Switch to video mode</h2>${cmd("stanler-skills mode video")}
<h2>Pick by what you are making</h2><dl class="pick">
<div><dt>A cut, convert or export</dt><dd>${skillLink("ffmpeg-skill")}</dd></div>
<div><dt>An edit of real footage</dt><dd>${skillLink("video-editing")}</dd></div>
<div><dt>A video written in React</dt><dd>${skillLink("remotion-best-practices")} or ${skillLink("cinetic")}</dd></div>
<div><dt>A promo or launch video</dt><dd>${skillLink("motionmaxxing")}</dd></div>
<div><dt>A short with captions</dt><dd>${skillLink("whisperx")}, then ${skillLink("captions")}</dd></div>
<div><dt>A cut to the beat</dt><dd>${skillLink("librosa-audio")}, then ${skillLink("ffmpeg-skill")}</dd></div>
<div><dt>A cartoon story short</dt><dd>${skillLink("cartoon-3d-short")}</dd></div>
<div><dt>A Minecraft short or story</dt><dd>${skillLink("minecraft-shorts")} or ${skillLink("minecraft-story")}</dd></div></dl>
<h2>Every video and audio skill</h2><p>Some need a tool on your machine. The installer does not install those for you.</p>${table(inGroup("video"), { ids: false })}`,
});

// ---------- install
const commands = [["stanler-skills", "Pull the latest pack, fetch changed skills, relink for the current mode"], ["stanler-skills --update", "The same, and show the checklists again"], ["stanler-skills mode", "Pick a mode from a list"], ["stanler-skills mode <name>", "Switch straight to a mode"], ["stanler-skills mode --show", "Print the current mode and its skills"], ["stanler-skills --list", "Every skill: visible, hidden or not installed"], ["stanler-skills --uninstall", "Remove the pack; asks what to remove"]];
const autoSh = `curl -fsSL ${RAW}/install.sh | STANLER_SKILLS_GROUPS=all STANLER_SKILLS_AGENTS=claude,codex STANLER_SKILLS_HOOK=smart bash`;
const autoPs = `$env:STANLER_SKILLS_GROUPS="all"; $env:STANLER_SKILLS_AGENTS="claude,codex"; $env:STANLER_SKILLS_HOOK="smart"; irm ${RAW}/install.ps1 | iex`;
guide({
  path: "install/", crumb: "Install",
  title: "Install agent skills on Windows, macOS and Linux | stanler-skills",
  desc: "Install stanler-skills for Claude Code, Codex CLI, Cursor or Gemini CLI with one command. Covers the checklist, scripted installs, updating and uninstalling.",
  h1: "Install stanler-skills", sub: "One command. You need git, and one of the four agents.",
  body: `${install()}
<p>Then open a new terminal for the <code>stanler-skills</code> command, and a new agent session for the skills.</p>
<h2>Choosing skills</h2><p>Everything starts checked. <kbd>Space</kbd> turns a group or a skill on or off, <kbd>Tab</kbd> opens a group so you can pick single skills, <kbd>A</kbd> switches all of them, and <kbd>Enter</kbd> confirms. To change your choice later:</p>${cmd("stanler-skills --update")}
<h2 id="agents">Where each agent gets its skills</h2><div class="scroll"><table><thead><tr><th scope="col">Agent</th><th scope="col">Skills folder</th><th scope="col">“Check your skills” rule</th></tr></thead><tbody>${agents.map(([a, , d, r]) => `<tr><th scope="row">${a}</th><td><code>${d}</code></td><td>${r.startsWith("~") ? `<code>${r}</code>` : `<a href="${REPO}/blob/master/rules/skills-rule.md">${r}</a>`}</td></tr>`).join("")}</tbody></table></div>
<h2 id="existing">If you already have skills</h2><p>Only folders with the same name as a skill in the pack are touched. A link is replaced. A real folder is moved to <code>~/.stanler-skills/backups</code>. Your own text in the rules files stays.</p>
<h2 id="commands">Commands</h2><div class="scroll"><table><thead><tr><th scope="col">Command</th><th scope="col">What it does</th></tr></thead><tbody>${commands.map(([c, d]) => `<tr><th scope="row"><code>${esc(c)}</code></th><td>${d}</td></tr>`).join("")}</tbody></table></div>
<h2 id="automation">Installing without questions</h2><p>For scripts, and for AI agents setting this up for someone. Set the choices as environment variables and the checklists are skipped.</p><h3>macOS / Linux</h3>${cmd(autoSh)}<h3>Windows (PowerShell)</h3>${cmd(autoPs)}
<div class="scroll"><table class="vars"><thead><tr><th scope="col">Variable</th><th scope="col">Values</th></tr></thead><tbody><tr><th scope="row"><code>STANLER_SKILLS_GROUPS</code></th><td><code>all</code>, or a list of ${groups.map((g) => `<code>${g.id}</code>`).join(", ")}</td></tr><tr><th scope="row"><code>STANLER_SKILLS_SKIP</code></th><td>Skills to leave out, such as <code>hackathon,caveman</code></td></tr><tr><th scope="row"><code>STANLER_SKILLS_AGENTS</code></th><td><code>all</code>, or a list of ${agents.map((a) => `<code>${a[1]}</code>`).join(", ")}</td></tr><tr><th scope="row"><code>STANLER_SKILLS_HOOK</code></th><td><code>smart</code>, <code>always</code> or <code>off</code>: the Claude Code reminder</td></tr><tr><th scope="row"><code>STANLER_SKILLS_VAULT</code></th><td>Folder for the memory vault, default <code>~/Vault</code></td></tr><tr><th scope="row"><code>STANLER_SKILLS_OBSIDIAN</code></th><td><code>off</code> to skip installing Obsidian</td></tr></tbody></table></div>
<h2 id="memory">The Memory group installs Obsidian</h2><p>The four <code>vault-</code> skills give every agent long-term notes across sessions and projects, kept as plain Markdown. If you tick any of them, the installer also installs Obsidian, copies a starting vault into the folder you choose without overwriting your notes, adds a Claude Code hook that prints the project’s notes at the start of a session, and adds a short rule to each selected agent’s rules file. It needs Node.js. Unticking the skills removes the hook and the rules; your notes and Obsidian stay.</p>
<h2 id="uninstall">Uninstalling</h2><p>It asks what to remove and keeps your backups.</p>${cmd("stanler-skills --uninstall")}`,
});

page({ path: "404.html", index: false, title: "Page not found | stanler-skills", desc: "This page does not exist.", h1: "Off the map", sub: "There is no page at this address.", body: `<div class="wrap guide"><ul class="plain"><li><a href="${BASE}">Start page</a></li><li><a href="${BASE}skills/">All skills</a></li><li><a href="${BASE}install/">Install guide</a></li></ul></div>` });

// ---------- for agents and search engines
const about = `# stanler-skills

> A pack of ${N} agent skills (SKILL.md) for Claude Code, Codex CLI, Cursor and Gemini CLI, plus a router skill. One installer for Windows, macOS and Linux. Skills are split into ${groups.length} groups, and a mode (${modes.map((m) => m.id).join(", ")}) sets which groups the agent can see. Each skill is fetched from its author's repository at a pinned commit.

## Install

Interactive, macOS / Linux: \`${SH}\`
Interactive, Windows PowerShell: \`${PS}\`

Without questions, for agents and scripts. Ask the user which groups and agents they want first:

\`\`\`sh
${autoSh}
\`\`\`

\`\`\`powershell
${autoPs}
\`\`\`

- STANLER_SKILLS_GROUPS: \`all\` or a comma-separated list of ${groups.map((g) => g.id).join(", ")}
- STANLER_SKILLS_SKIP: skills to leave out
- STANLER_SKILLS_AGENTS: \`all\` or a list of ${agents.map((a) => a[1]).join(", ")}
- STANLER_SKILLS_HOOK: \`smart\`, \`always\` or \`off\`
- STANLER_SKILLS_VAULT: folder for the memory vault (default ~/Vault); STANLER_SKILLS_OBSIDIAN: \`off\` to skip installing Obsidian. Only used when the memory group is chosen, which installs Obsidian.

Needs git (and Node.js for the memory group). Skills load in new agent sessions.

## Commands

${commands.map(([c, d]) => `- \`${c}\`: ${d}`).join("\n")}

## Modes

${modes.map((m) => `- \`${m.id}\`: ${m.hint} (${m.skills.length} skills visible)`).join("\n")}
`;
writeFileSync(join(OUT, "llms.txt"), `${about}
## Pages

${pages.map((p) => `- [${p.title.replace(/ \| .*/, "")}](${p.url}): ${p.desc}`).join("\n")}
- [Every skill with its source](${HOME}llms-full.txt): this file plus the full skill list
- [Skills as JSON](${HOME}skills.json)
- [Source code](${REPO})
`);
writeFileSync(join(OUT, "llms-full.txt"), `${about}
## Skills

${[...groups, { id: "core", label: "Router (always installed)", hint: "visible in every mode" }].map((g) => `### ${g.label}\n\n${cap(g.hint)}.\n\n${inGroup(g.id).map((s) => `- [${s.name}](${s.url}): ${s.desc}${s.needs ? ` (needs ${s.needs})` : ""}`).join("\n")}`).join("\n\n")}

## Questions

${faq.map(([q, a]) => `### ${q}\n\n${a}`).join("\n\n")}
`);
writeFileSync(join(OUT, "skills.json"), JSON.stringify({
  name: "stanler-skills", homepage: HOME, repository: REPO, install: { sh: SH, powershell: PS }, groups,
  modes: modes.map((m) => ({ id: m.id, hint: m.hint, groups: m.groups, skills: m.skills.map((s) => s.name) })),
  skills: skills.map((s) => ({ name: s.name, description: s.desc.replace(/`/g, ""), groups: s.groups, repository: `https://github.com/${s.repo}`, commit: s.commit, source: s.url, needs: s.needs || undefined })),
}, null, 2));
writeFileSync(join(OUT, "sitemap.xml"), `<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n${pages.map((p) => `<url><loc>${p.url}</loc></url>`).join("\n")}\n</urlset>\n`);

console.log(`Built ${pages.length + 1} pages, ${skills.length} skills -> _site/`);
