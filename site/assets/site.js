const $ = (s, r = document) => r.querySelector(s), $$ = (s, r = document) => [...r.querySelectorAll(s)];

// ---------- theme
const sysDark = matchMedia("(prefers-color-scheme: dark)");
const isDark = () => (document.documentElement.dataset.theme || (sysDark.matches ? "dark" : "light")) === "dark";
const themeBtn = $("#theme"), label = () => { themeBtn.textContent = isDark() ? "Light theme" : "Dark theme"; };
themeBtn.hidden = false;
label();
themeBtn.addEventListener("click", () => {
  const to = isDark() ? "light" : "dark";
  document.documentElement.dataset.theme = to;
  try { localStorage.setItem("theme", to); } catch {}
  label();
  lands.forEach((l) => l.theme(isDark()));
});
sysDark.addEventListener("change", () => { label(); lands.forEach((l) => l.theme(isDark())); });

// ---------- install command for this system
const win = /Win/i.test(navigator.userAgentData?.platform || navigator.platform || "");
const pickOs = (os) => $$(".install").forEach((el) => {
  el.classList.add("picked");
  $$("[data-os]", el).forEach((b) => b.setAttribute("aria-pressed", b.dataset.os === os));
  $$("[data-for]", el).forEach((d) => d.classList.toggle("off", d.dataset.for !== os));
});
$$(".os").forEach((el) => { el.hidden = false; });
$$("[data-os]").forEach((b) => b.addEventListener("click", () => pickOs(b.dataset.os)));
pickOs(win ? "ps" : "sh");

$$(".copy").forEach((b) => {
  b.hidden = false;
  b.addEventListener("click", async () => {
    const el = $("code", b.parentElement);
    try { await navigator.clipboard.writeText(el.textContent); b.textContent = "Copied"; }
    catch { getSelection().selectAllChildren(el); b.textContent = "Selected"; }
    setTimeout(() => { b.textContent = "Copy"; }, 1600);
  });
});

// one contour map per page shown (dive.js can add the skills page without a reload)
const lands = [];

// ---------- mode map
$$("[data-mode]").forEach((b) => b.addEventListener("click", () => {
  const on = b.dataset.groups.split(" ");
  $$("[data-mode]").forEach((x) => x.setAttribute("aria-pressed", x === b));
  $$(".hill").forEach((h) => h.classList.toggle("under", !on.includes(h.dataset.group)));
  $$(".film i").forEach((i) => i.classList.toggle("off", !i.dataset.in.split(" ").includes(b.dataset.mode)));
  const n = document.createElement("b");
  n.textContent = `${b.dataset.count} of ${$("[data-mode=all]").dataset.count} skills visible.`;
  $("#modetext").replaceChildren(n, ` ${b.dataset.hint}.`);
  $(".modeout code").textContent = `stanler-skills mode ${b.dataset.mode}`;
}));

// ---------- what each page's <main> needs when it appears
function mount(root) {
  const land = terrain($(".panel", root));
  land.start(isDark());
  lands.push(land);

  // skill filter
  const q = $("#q", root);
  if (!q) return;
  $(".filter", root).hidden = false;
  q.addEventListener("input", () => {
    const words = q.value.toLowerCase().split(/\s+/).filter(Boolean), hits = new Set();
    $$(".catalog section", root).forEach((s) => {
      const head = $("h2", s).textContent.toLowerCase();
      let any = false;
      $$("[data-skill]", s).forEach((r) => {
        const text = `${head} ${r.textContent.toLowerCase()}`, hit = words.every((w) => text.includes(w));
        r.hidden = !hit;
        if (hit) { any = true; hits.add($("th", r).textContent); }
      });
      s.hidden = !any;
    });
    $("#found", root).textContent = !words.length ? "" : hits.size ? `${hits.size} ${hits.size === 1 ? "skill" : "skills"}` : "No skill matches. Try a broader word, such as video or review.";
  });
}
mount($("#main"));
