// Clicking a skill group: its contour lines grow to fill the screen, the skills page
// loads underneath, and the land opens up again on that group's section.
(() => {
  const still = matchMedia("(prefers-reduced-motion: reduce)");
  const ease = (t) => (t < 0.5 ? 4 * t * t * t : 1 - (-2 * t + 2) ** 3 / 2);
  const KEY = "dive";
  let veil = null;

  function make(d) {
    veil = document.createElement("div");
    veil.className = "veil";
    veil.setAttribute("aria-hidden", "true");
    const canvas = document.createElement("canvas"), name = document.createElement("p");
    name.textContent = d.label;
    veil.append(canvas, name);
    document.body.append(veil);
    const W = innerWidth, H = innerHeight, dpr = Math.min(2, devicePixelRatio || 1), ctx = canvas.getContext("2d");
    canvas.width = W * dpr; canvas.height = H * dpr; ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    return { ctx, name, W, H };
  }

  // the same wobble as the hills on the mode map
  function blob(x, y, r, i, t) {
    const p = new Path2D();
    for (let s = 0; s <= 120; s++) {
      const a = (s / 120) * Math.PI * 2;
      const w = 1 + (0.11 * Math.sin(2 * a + i * 1.9) + 0.06 * Math.sin(3 * a + i * 2.7 + t * 3) + 0.03 * Math.sin(5 * a + i + t * 6)) * (0.4 + t * 0.6);
      p[s ? "lineTo" : "moveTo"](x + r * w * Math.cos(a), y + r * w * Math.sin(a));
    }
    p.closePath();
    return p;
  }

  const far = (x, y, W, H) => Math.hypot(Math.max(x, W - x), Math.max(y, H - y)) / 0.78;

  // the land as a disc of radius R around (x, y), with the canyon in its middle
  function land(v, x, y, R, i, grown) {
    const { ctx, W, H } = v, dark = isDark(), rings = 30;
    for (let k = rings; k >= 1; k--) {
      const t = k / rings, p = blob(x, y, R * t ** 1.1, i, t);
      if (dark) ctx.fillStyle = "#000";
      else {
        for (const [w, a] of [[18, 0.06], [9, 0.1]]) { ctx.strokeStyle = `rgba(0,0,0,${a})`; ctx.lineWidth = w; ctx.stroke(p); }
        const s = Math.round(212 + 40 * t);
        ctx.fillStyle = `rgb(${s},${s},${s})`;
      }
      ctx.fill(p);
      const index = k % 5 === 0;
      ctx.strokeStyle = dark ? `rgba(255,255,255,${index ? 0.95 : 0.5})` : `rgba(0,0,0,${index ? 0.85 : 0.45})`;
      ctx.lineWidth = index ? 1.6 : 0.9;
      ctx.stroke(p);
    }
    // the canyon drifts to the middle of the screen, where the name is
    const cx = x + (W / 2 - x) * grown, cy = y + (H / 2 - y) * grown;
    ctx.fillStyle = "#000";
    const canyon = blob(cx, cy, Math.min(W * 0.44, 330) * grown, i + 3, 0.5);
    ctx.fill(canyon);
    if (dark) { ctx.strokeStyle = "#fff"; ctx.lineWidth = 1.6; ctx.stroke(canyon); }
    v.name.style.opacity = Math.max(0, grown * 3 - 1.2);
  }

  function run(ms, frame, done) {
    const t0 = performance.now();
    requestAnimationFrame(function tick(now) {
      const t = Math.min(1, Math.max(0, (now - t0) / ms));
      frame(ease(t));
      if (t < 1) requestAnimationFrame(tick); else done?.();
    });
  }

  const clear = () => { veil?.remove(); veil = null; document.documentElement.classList.remove("arriving"); };
  // coming back with the Back button must not show a covered page
  addEventListener("pageshow", (e) => { if (e.persisted) clear(); });

  document.addEventListener("click", (e) => {
    const link = e.target.closest?.('a[href*="#group-"]');
    if (!link || veil || still.matches || e.defaultPrevented || e.button || e.metaKey || e.ctrlKey || e.shiftKey || e.altKey) return;
    if (link.pathname === location.pathname) return;
    e.preventDefault();
    const id = link.hash.slice("#group-".length);
    const hills = [...document.querySelectorAll(".hill")], i = Math.max(0, hills.findIndex((h) => h.dataset.group === id));
    const label = (hills[i]?.querySelector("b") ?? link).textContent.trim();
    const svg = link.querySelector("svg"), box = (svg ?? link).getBoundingClientRect();
    const x = svg || !e.clientX ? box.left + box.width / 2 : e.clientX;
    const y = svg || !e.clientY ? box.top + box.height / 2 : e.clientY;
    const r = svg ? box.width / 2.4 : 6;
    const v = make({ label }), R = far(x, y, v.W, v.H);
    run(750, (t) => { v.ctx.clearRect(0, 0, v.W, v.H); land(v, x, y, r + (R - r) * t, i, t); }, () => {
      try { sessionStorage.setItem(KEY, JSON.stringify({ label, i, at: Date.now() })); } catch {}
      setTimeout(() => { location.href = link.href; }, 220); // long enough to read the name
      setTimeout(clear, 5000);
    });
  });

  // arriving on the skills page
  let from = null;
  try { from = JSON.parse(sessionStorage.getItem(KEY)); sessionStorage.removeItem(KEY); } catch {}
  if (!from || Date.now() - from.at > 8000 || still.matches) return clear();
  const v = make(from), x = v.W / 2, y = v.H / 2, R = far(x, y, v.W, v.H);
  land(v, x, y, R, from.i, 1);
  document.documentElement.classList.remove("arriving");
  document.fonts.ready.then(() => {
    document.getElementById(location.hash.slice(1))?.scrollIntoView();
    setTimeout(() => run(700, (t) => {
      v.ctx.clearRect(0, 0, v.W, v.H);
      land(v, x, y, R, from.i, 1);
      v.name.style.opacity = Math.max(0, 1 - t * 4);
      // an opening with the same outline grows from the middle
      v.ctx.globalCompositeOperation = "destination-out";
      v.ctx.fill(blob(x, y, R * t, from.i, 1));
      v.ctx.globalCompositeOperation = "source-over";
      if (t > 0 && t < 1) { v.ctx.strokeStyle = isDark() ? "#fff" : "#000"; v.ctx.lineWidth = 1.6; v.ctx.stroke(blob(x, y, R * t, from.i, 1)); }
    }, clear), 120);
  });
})();
