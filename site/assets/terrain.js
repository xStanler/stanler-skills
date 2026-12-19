// Draws a contour map on the canvas of .panel. The land is carved around every [data-carve] text.
// Dark theme: white contour lines on black. Light theme: white paper layers around a black canyon.
function terrain(panel) {
  const canvas = panel.querySelector("canvas"), ctx = canvas.getContext("2d");
  const still = matchMedia("(prefers-reduced-motion: reduce)");
  const G = 6; // grid cell, px
  const clamp = (t) => Math.min(1, Math.max(0, t)), ease = (t) => t * t * (3 - 2 * t);
  let map = null, run = 0, dark = false;

  const hash = (x, y) => { const s = Math.sin(x * 127.1 + y * 311.7) * 43758.5453; return s - Math.floor(s); };
  function noise(x, y) {
    const xi = Math.floor(x), yi = Math.floor(y), u = ease(x - xi), v = ease(y - yi);
    const a = hash(xi, yi), b = hash(xi + 1, yi), c = hash(xi, yi + 1), d = hash(xi + 1, yi + 1);
    return a + (b - a) * u + (c - a) * v + (a - b - c + d) * u * v;
  }

  function survey() {
    const box = panel.getBoundingClientRect(), W = Math.round(box.width), H = Math.round(box.height);
    const small = W < 700, pad = small ? 12 : 30, STEP = small ? 11 : 15, seed = location.pathname.length * 5.3;
    const texts = [...panel.querySelectorAll("[data-carve]")].map((el) => {
      const range = document.createRange(); range.selectNodeContents(el);
      const q = el.classList.contains("install") ? [el.getBoundingClientRect()] : [...range.getClientRects()].filter((c) => c.width > 1);
      return [Math.min(...q.map((c) => c.left)) - box.left - pad, Math.min(...q.map((c) => c.top)) - box.top - pad, Math.max(...q.map((c) => c.right)) - box.left + pad, Math.max(...q.map((c) => c.bottom)) - box.top + pad];
    });
    const last = texts.at(-1);
    // bridge neighbouring blocks, so no small hill is left between them
    for (let i = texts.length - 1; i > 0; i--) { const a = texts[i - 1], b = texts[i]; texts.push([Math.min(a[0], b[0]), a[1], Math.max(a[2], b[2]), b[3]]); }
    // a gorge runs out of the panel above and below the text
    const top = texts[0], end = last, cx = (top[0] + top[2]) / 2;
    const gorge = (y) => cx + (noise(y / 120, seed) - 0.5) * W * 0.3;
    const cols = Math.ceil(W / G) + 2, rows = Math.ceil(H / G) + 2, h = new Float32Array(cols * rows);
    let max = 0;
    for (let j = 0; j < rows; j++) for (let i = 0; i < cols; i++) {
      const x = i * G, y = j * G;
      let d = 1e9;
      for (const [l, t, r, b] of texts) d = Math.min(d, Math.hypot(Math.max(l - x, 0, x - r), Math.max(t - y, 0, y - b)));
      if (y < top[1] + 20 || y > end[3] - 20) d = Math.min(d, Math.max(0, Math.abs(x - gorge(y)) - (small ? 14 : 34)));
      const wx = x + 150 * (noise(x / 210 + seed, y / 210) - 0.5), wy = y + 150 * (noise(x / 210, y / 210 + seed + 7) - 0.5);
      const a = noise(wx / 190 + seed, wy / 150), b = noise(wx / 70, wy / 62 + seed);
      const v = (d * (0.22 + 1.15 * a) + Math.min(1, d / 120) * (130 * a * a + 34 * b)) / STEP;
      h[j * cols + i] = v; if (v > max) max = v;
    }

    // marching squares, one path per level
    const levels = [];
    for (let k = 1; k <= max; k++) {
      const p = new Path2D();
      for (let j = 0; j < rows - 1; j++) for (let i = 0; i < cols - 1; i++) {
        const o = j * cols + i, a = h[o] - k, b = h[o + 1] - k, c = h[o + cols + 1] - k, d = h[o + cols] - k;
        const s = (a > 0) | ((b > 0) << 1) | ((c > 0) << 2) | ((d > 0) << 3);
        if (s === 0 || s === 15) continue;
        const x = i * G, y = j * G;
        const T = [x + (G * a) / (a - b), y], R = [x + G, y + (G * b) / (b - c)], B = [x + (G * d) / (d - c), y + G], L = [x, y + (G * a) / (a - d)];
        const seg = { 1: [L, T], 14: [L, T], 2: [T, R], 13: [T, R], 3: [L, R], 12: [L, R], 4: [R, B], 11: [R, B], 6: [T, B], 9: [T, B], 7: [L, B], 8: [L, B], 5: [L, T, R, B], 10: [T, R, L, B] }[s];
        for (let q = 0; q < seg.length; q += 2) { p.moveTo(...seg[q]); p.lineTo(...seg[q + 1]); }
      }
      levels.push(p);
    }
    const dpr = Math.min(2, devicePixelRatio || 1);
    canvas.width = W * dpr; canvas.height = H * dpr;
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0); ctx.lineCap = "round";
    map = { W, H, cols, h, levels, small, paper: null };
  }

  // Stacked paper: flat terraces, a shadow at the foot of every step, light from the left.
  function paper() {
    const { W, H, cols, h } = map, c = new OffscreenCanvas(W, H), g = c.getContext("2d"), img = g.createImageData(W, H), px = img.data;
    // slope at every grid node, so the shading stays smooth across cells
    const rows = h.length / cols, sx = new Float32Array(h.length), sy = new Float32Array(h.length);
    for (let j = 0; j < rows; j++) for (let i = 0; i < cols; i++) {
      const n = j * cols + i;
      sx[n] = h[j * cols + Math.min(cols - 1, i + 1)] - h[j * cols + Math.max(0, i - 1)];
      sy[n] = h[Math.min(rows - 1, j + 1) * cols + i] - h[Math.max(0, j - 1) * cols + i];
    }
    for (let y = 0, o = 0; y < H; y++) for (let x = 0; x < W; x++, o += 4) {
      const i = (x / G) | 0, j = (y / G) | 0, u = x / G - i, v = y / G - j, n = j * cols + i;
      const a = h[n], b = h[n + 1], d = h[n + cols], e = h[n + cols + 1];
      const z = a + (b - a) * u + (d - a) * v + (a - b - d + e) * u * v;
      if (z < 1) { px[o + 3] = 0; continue; }
      const at = (s) => (s[n] * (1 - u) + s[n + 1] * u) * (1 - v) + (s[n + cols] * (1 - u) + s[n + cols + 1] * u) * v;
      const dx = at(sx), dy = at(sy), len = Math.hypot(dx, dy) + 1e-4, f = z - Math.floor(z);
      const lit = (dx * 0.9 + dy * 0.35) / len; // 1 = slope turned away from the light
      const steep = Math.min(1, len * 0.75);
      const s = 250 - (28 + 78 * Math.max(0, lit)) * steep - 70 * f ** 4 * (0.35 + steep * 0.65);
      px[o] = px[o + 1] = px[o + 2] = s; px[o + 3] = 255;
    }
    g.putImageData(img, 0, 0);
    return c;
  }

  // reach: how many levels are drawn, from the text outwards. mix(level 0..1): 0 = light, 1 = dark.
  function draw(reach = 1, mix = () => (dark ? 1 : 0)) {
    const { W, H, levels, small } = map, n = levels.length;
    ctx.clearRect(0, 0, W, H);
    const day = 1 - mix(0.5);
    if (day > 0) { map.paper ??= paper(); ctx.globalAlpha = day * reach; ctx.drawImage(map.paper, 0, 0, W, H); ctx.globalAlpha = 1; }
    const upto = Math.ceil(n * reach);
    for (let k = 0; k < upto; k++) {
      const index = k % 5 === 0, m = mix(k / n);
      ctx.strokeStyle = m > 0.5 ? `rgba(255,255,255,${index ? 0.95 : 0.5})` : `rgba(0,0,0,${index ? 0.85 : 0.5})`;
      ctx.lineWidth = (index ? 1.5 : 0.8) * (small ? 0.85 : 1);
      ctx.stroke(levels[k]);
    }
  }

  function animate(ms, frame) {
    const id = ++run, t0 = performance.now();
    if (still.matches) return frame(1);
    requestAnimationFrame(function tick(now) {
      if (id !== run) return;
      const t = clamp((now - t0) / ms);
      frame(t);
      if (t < 1) requestAnimationFrame(tick);
    });
  }

  return {
    // The text sets the shape of the land, so wait for its font.
    start(isDark) {
      dark = isDark;
      document.fonts.ready.then(() => {
        survey();
        animate(1200, (t) => draw(1 - (1 - t) ** 3));
        new ResizeObserver(() => {
          const b = panel.getBoundingClientRect();
          if (!b.width) return; // swapped out of the page
          if (Math.round(b.width) === map.W && Math.round(b.height) === map.H) return;
          run++; survey(); draw();
        }).observe(panel);
      });
    },
    // The change travels outwards from the text, line by line.
    theme(isDark) {
      dark = isDark;
      if (map) animate(600, (t) => draw(1, (at) => { const v = ease(clamp(t * 1.8 - at * 0.8)); return dark ? v : 1 - v; }));
    },
  };
}
