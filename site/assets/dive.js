// Clicking a skill group grows its contour lines over the screen and swaps in the skills
// page underneath, without a page load. The rings are drawn once; the animation only
// scales and fades that picture, which the graphics card does on its own.
(() => {
  const still = matchMedia("(prefers-reduced-motion: reduce)");
  const home = $("#main"), homeUrl = location.pathname, homeTitle = document.title;
  if (!$(".hill") || !home.animate) return;
  let skills = null, fetching = null, busy = false;

  const load = (url) => (fetching ??= fetch(url).then(async (r) => {
    if (!r.ok) throw new Error(r.status);
    const doc = new DOMParser().parseFromString(await r.text(), "text/html");
    return { main: document.adoptNode(doc.querySelector("#main")), title: doc.title };
  }).catch((e) => { fetching = null; throw e; }));

  // show one of the two <main> elements; the other is kept as it was
  function show(main, title) {
    const old = $("#main");
    if (old !== main) old.replaceWith(main);
    document.title = title;
    $$(".top nav a").forEach((a) => a.toggleAttribute("aria-current", main !== home && a.pathname.endsWith("/skills/")));
  }

  // the same wobble as the hills on the mode map
  function blob(c, r, i, t) {
    const p = new Path2D();
    for (let s = 0; s <= 160; s++) {
      const a = (s / 160) * Math.PI * 2;
      const w = 1 + (0.11 * Math.sin(2 * a + i * 1.9) + 0.06 * Math.sin(3 * a + i * 2.7 + t * 3) + 0.03 * Math.sin(5 * a + i + t * 6)) * (0.4 + t * 0.6);
      p[s ? "lineTo" : "moveTo"](c + r * w * Math.cos(a), c + r * w * Math.sin(a));
    }
    p.closePath();
    return p;
  }

  function veil(i, label) {
    const W = innerWidth, H = innerHeight, R = Math.hypot(W, H) / 2 / 0.8, size = Math.ceil(R * 2.45), c = size / 2;
    const el = document.createElement("div"), canvas = document.createElement("canvas"), name = document.createElement("p");
    el.className = "veil";
    el.setAttribute("aria-hidden", "true");
    name.textContent = label;
    canvas.width = canvas.height = size;
    Object.assign(canvas.style, { width: `${size}px`, height: `${size}px`, left: `${W / 2 - c}px`, top: `${H / 2 - c}px` });
    const ctx = canvas.getContext("2d"), dark = isDark(), rings = 26;
    for (let k = rings; k >= 1; k--) {
      const t = k / rings, p = blob(c, R * t, i, t), index = k % 5 === 0;
      if (dark) ctx.fillStyle = "#000";
      else {
        for (const [w, a] of [[18, 0.06], [9, 0.1]]) { ctx.strokeStyle = `rgba(0,0,0,${a})`; ctx.lineWidth = w; ctx.stroke(p); }
        const s = Math.round(212 + 40 * t);
        ctx.fillStyle = `rgb(${s},${s},${s})`;
      }
      ctx.fill(p);
      ctx.strokeStyle = dark ? `rgba(255,255,255,${index ? 0.95 : 0.55})` : `rgba(0,0,0,${index ? 0.85 : 0.45})`;
      ctx.lineWidth = index ? 2 : 1.2;
      ctx.stroke(p);
    }
    const hole = blob(c, Math.min(W * 0.44, 330), i + 3, 0.5);
    ctx.fillStyle = "#000";
    ctx.fill(hole);
    if (dark) { ctx.strokeStyle = "#fff"; ctx.lineWidth = 2; ctx.stroke(hole); }
    el.append(canvas, name);
    document.body.append(el);
    return { el, canvas, name, R, W, H };
  }

  async function dive(link, event) {
    busy = true;
    const id = link.hash.slice("#group-".length);
    const hills = $$(".hill"), i = Math.max(0, hills.findIndex((h) => h.dataset.group === id));
    const svg = link.querySelector("svg"), box = (svg ?? link).getBoundingClientRect();
    const x = svg || !event.clientX ? box.left + box.width / 2 : event.clientX;
    const y = svg || !event.clientY ? box.top + box.height / 2 : event.clientY;
    const page = load(link.pathname);
    page.catch(() => {});
    const v = veil(i, $("b", hills[i])?.textContent ?? link.textContent.trim());
    const from = `translate(${x - v.W / 2}px, ${y - v.H / 2}px) scale(${(svg ? box.width / 2 : 12) / v.R})`;
    v.name.animate([{ opacity: 0 }, { opacity: 1 }], { duration: 220, delay: 280, fill: "forwards" });
    try {
      await v.canvas.animate(
        [{ transform: from, opacity: 0 }, { opacity: 1, offset: 0.2 }, { transform: "none", opacity: 1 }],
        { duration: 600, easing: "cubic-bezier(.6, 0, .25, 1)", fill: "forwards" },
      ).finished;
      const next = await page;
      history.scrollRestoration = "manual";
      history.replaceState({ y: scrollY }, "");
      history.pushState({}, "", link.href);
      const first = !skills;
      skills = next;
      show(skills.main, skills.title);
      if (first) mount(skills.main);
      $(`#group-${id}`)?.scrollIntoView();
      v.name.animate([{ opacity: 1 }, { opacity: 0 }], { duration: 180, fill: "forwards" });
      await v.el.animate(
        [{ opacity: 1, transform: "scale(1)" }, { opacity: 0, transform: "scale(1.18)" }],
        { duration: 420, easing: "cubic-bezier(.3, 0, .2, 1)", fill: "forwards" },
      ).finished;
    } catch {
      location.href = link.href; // the fetch failed: load the page the ordinary way
    }
    v.el.remove();
    busy = false;
  }

  const groupLink = (e) => {
    const link = e.target.closest?.('a[href*="#group-"]');
    return link && home.contains(link) ? link : null;
  };
  // fetch as soon as the pointer is over a group, so the click doesn't wait
  addEventListener("pointerover", (e) => { const link = groupLink(e); if (link) load(link.pathname).catch(() => {}); });
  addEventListener("click", (e) => {
    const link = groupLink(e);
    if (!link || still.matches || e.defaultPrevented || e.button || e.metaKey || e.ctrlKey || e.shiftKey || e.altKey) return;
    e.preventDefault();
    if (!busy) dive(link, e);
  });

  // Back and Forward between the two
  addEventListener("popstate", (e) => {
    if (location.pathname === homeUrl) {
      if ($("#main") === home) return;
      show(home, homeTitle);
      scrollTo(0, e.state?.y ?? 0);
    } else if (skills) {
      show(skills.main, skills.title);
      $(location.hash || "#main")?.scrollIntoView();
    }
  });
})();
