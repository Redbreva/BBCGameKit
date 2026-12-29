// Draws what a painted game's CGContext wrote down (Sources/Painted/Shims/CoreGraphics.swift) on a 2D canvas.

const sheet = (w, h) => { const s = document.createElement('canvas'); s.width = w; s.height = h; return s; };

// The game's pictures, unpacked before it starts: PNG files, or a JPEG for the colours and a grey PNG for how solid each dot is.
// A list of them comes first, after its length.
const FIRST_PICTURE = 1 << 24, unpacked = HAS_PICTURES ? await unpack('pictures.bin?v=BUILD') : [];
async function unpack(from) {
  const b = await (await fetch(from)).arrayBuffer(), n = new DataView(b).getUint32(0, true);
  const picture = async ([at, count]) => {
    const image = await createImageBitmap(new Blob([new Uint8Array(b, 4 + n + at, count)]), { colorSpaceConversion: 'none' });   // not premultiplyAlpha 'none', which Safari draws wrongly
    const s = sheet(image.width, image.height);
    s.getContext('2d').drawImage(image, 0, 0);
    return s;
  };
  return Promise.all(JSON.parse(new TextDecoder().decode(new Uint8Array(b, 4, n))).map(async ({ colours, solid }) => {
    const [p, m] = await Promise.all([picture(colours), solid && picture(solid)]);
    if (!m) return p;
    const all = s => s.getContext('2d').getImageData(0, 0, s.width, s.height), d = all(p), a = all(m).data, whole = sheet(p.width, p.height);
    for (let i = 0; i < a.length; i += 4) d.data[i + 3] = a[i];
    whole.getContext('2d').putImageData(d, 0, 0);
    return whole;
  }));
}

// What draws in 3D, for a game that has a shaders.js.
const scenes = HAS_SCENES ? (await import('./metal.js?v=BUILD')).makeScenes(await import('./shaders.js?v=BUILD')) : null;

export function makeRenderer(canvas, art) {
  let c = canvas.getContext('2d', { alpha: false });
  const pictures = new Map(unpacked.map((p, i) => [FIRST_PICTURE + i, p])), spare = new Map(), fonts = [], words = new Map(), outer = [];
  let depth = 0, files = art.pixels;
  const reuse = (w, h) => spare.get(w + 'x' + h)?.pop() ?? sheet(w, h);
  const keep = p => { const size = p.width + 'x' + p.height; spare.set(size, [...(spare.get(size) ?? []), p].slice(0, 4)); };
  const colour = (r, g, b, a) => `rgb(${Math.round(r * 255)} ${Math.round(g * 255)} ${Math.round(b * 255)} / ${a})`;

  // A picture's pixels are copied from the game's memory the first time it is drawn.
  function picture(buffer, id, at, w, h) {
    let p = pictures.get(id);
    if (!p) {
      p = reuse(w, h);
      p.getContext('2d').putImageData(new ImageData(new Uint8ClampedArray(buffer, at, w * h * 4), w, h), 0, 0);
      pictures.set(id, p);
    }
    return p;
  }

  // ---- A sheet to draw on, which becomes a picture. Core Graphics counts y up from the bottom of one.
  function begin(w, h, clear) {
    outer.push([c, depth]);
    depth = 0;
    c = reuse(w, h).getContext('2d');
    c.reset();
    if (!clear) c.fillRect(0, 0, w, h);
    c.setTransform(1, 0, 0, -1, 0, h);
  }
  function end(id, tent, clear) {
    const s = c.canvas;
    [c, depth] = outer.pop();
    pictures.set(id, tent === 7 ? blurred(s, clear) : s);
  }

  // A tent seven pixels wide each way, as BBCFrame's TitleBackdrop has it. It comes to four averages: twice of each pixel with the next,
  // both ways, which drawing half a pixel out does; and twice of each with the next but one.
  function blurred(s, clear) {
    const w = s.width, h = s.height, edge = 4;
    let from = reuse(w + edge * 2, h + edge * 2), to = reuse(w + edge * 2, h + edge * 2);
    let g = from.getContext('2d');
    g.reset();
    g.imageSmoothingEnabled = false;
    if (!clear) g.drawImage(s, 0, 0, w, h, 0, 0, w + edge * 2, h + edge * 2);        // so that the edges have more of the same past them
    if (clear) g.drawImage(s, edge, edge); else {
      for (const [x, y, sw, sh, dx, dy, dw, dh] of [[0, 0, w, 1, edge, 0, w, edge], [0, h - 1, w, 1, edge, h + edge, w, edge],
        [0, 0, 1, h, 0, edge, edge, h], [w - 1, 0, 1, h, w + edge, edge, edge, h], [0, 0, w, h, edge, edge, w, h]]) g.drawImage(s, x, y, sw, sh, dx, dy, dw, dh);
    }
    for (const places of [[[0.5, 0.5]], [[-0.5, -0.5]], [[-1, -1], [1, -1], [-1, 1], [1, 1]], [[-1, -1], [1, -1], [-1, 1], [1, 1]]]) {
      g = to.getContext('2d');
      g.reset();
      g.imageSmoothingQuality = 'low';
      if (clear) g.globalCompositeOperation = 'lighter';
      places.forEach(([x, y], i) => { g.globalAlpha = clear ? 1 / places.length : 1 / (i + 1); g.drawImage(from, x, y); });
      [from, to] = [to, from];
    }
    const out = reuse(w, h);
    g = out.getContext('2d');
    g.reset();
    g.drawImage(from, -edge, -edge);
    keep(from); keep(to); keep(s);
    return out;
  }

  function gradient(g, options, stops, all) {
    for (let i = 0; i < stops.length; i += 5) g.addColorStop(Math.min(Math.max(stops[i], 0), 1), colour(...stops.subarray(i + 1, i + 5)));
    c.save();
    c.fillStyle = g;
    c.beginPath();
    if (options & 2 || !all) c.rect(-1e5, -1e5, 2e5, 2e5); else c.arc(...all, 0, Math.PI * 2);
    c.fill();
    c.restore();
    c.beginPath();
  }

  // ---- Lettering. Each font comes as large letters: how much of each pixel they cover, plain and then with thicker strokes.
  // Where each character is, counting from 0, and how wide it is are in `letters`.
  function addFont(buffer, n, at, advance, [em, w, h, left, base, columns, first, count], others) {
    if (fonts[n]) return;
    const letters = new Map(Array.from({ length: count }, (_, i) => [first + i, [i, advance]]));
    others.forEach(([code, wide], i) => letters.set(code, [count + i, wide]));
    const W = w * columns, size = W * h * Math.ceil(letters.size / columns);
    fonts[n] = { cover: new Uint8Array(buffer, at, size * 2).slice(), W, size, em, w, h, left, base, columns, letters };
  }

  // Large letters are thickened by moving their edges out, as the Mac does: in those, a little of the thicker letters mixed in would show as a
  // pale edge. A slight blur of the plain letters tells how far each pixel is from an edge. The answer is how much is covered with the edges
  // moved, by as much as covers what `more` of the thicker letters would add.
  const LARGE = 40;
  function edgesMoved(f, more) {
    const { cover, W, size } = f;
    if (!f.soft) {
      const across = new Float32Array(size);
      let added = 0, edges = 0;
      f.soft = new Uint8Array(size);
      for (let p = 0; p < size; p++) {
        const v = cover[p], x = p % W;
        across[p] = x < 2 || x > W - 3 ? v : (cover[p - 2] + cover[p + 2] + 4 * (cover[p - 1] + cover[p + 1]) + 6 * v) / 16;
        added += cover[p + size] - v;
        if (x > 0 && x < W - 1 && p >= W && p < size - W) edges += Math.hypot(cover[p + 1] - cover[p - 1], cover[p + W] - cover[p - W]) / 2;
      }
      for (let p = 0; p < size; p++) f.soft[p] = p < W * 2 || p >= size - W * 2 ? across[p] :
        Math.round((across[p - W * 2] + across[p + W * 2] + 4 * (across[p - W] + across[p + W]) + 6 * across[p]) / 16);
      f.thick = added / edges;
    }
    // How far from the edge each value is: the blur is a bell curve one pixel wide.
    const out = new Float32Array(256), far = 4;
    let below = 0, i = 0;
    for (let d = -far; d <= far && i < 256; d += 0.01) {
      below += Math.exp(-d * d / 2) * 0.01 / Math.sqrt(2 * Math.PI);
      while (i < 256 && i / 255 <= below) out[i++] = Math.min(Math.max(d + 0.5 + more * f.thick, 0), 1) * 255;
    }
    while (i < 256) out[i++] = 255;
    out[0] = 0;
    return out;
  }

  // macOS thickens letters: more for bright ones than dark, in five steps, and by no more than so many pixels when they are large.
  // The numbers were measured on macOS 27 with Menlo. The answer is how much of the thicker letters, which cover 40% more, to mix in.
  function thickening(px, r, g, b) {
    const line = v => v <= 0.04045 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4;
    const light = 0.2126 * line(r) + 0.7152 * line(g) + 0.0722 * line(b);
    const step = [0.1, 0.38, 0.55, 0.86].filter(v => light > v).length;
    return Math.min([0.15, 0.217, 0.28, 0.345, 0.39][step], 8.35 / px) / 0.4;
  }

  // How much of each of n source pixels goes into each small one: s is the scale, and at is where the source starts.
  function shares(n, s, at) {
    const out = [], wide = Math.max(1, 1 / s);
    for (let d = Math.floor(at); d < Math.ceil(at + n * s); d++) {
      const middle = (d + 0.5 - at) / s, a = middle - wide / 2, b = middle + wide / 2, parts = [];
      for (let i = Math.max(0, Math.floor(a)); i < Math.min(n, Math.ceil(b)); i++) parts.push([i, (Math.min(b, i + 1) - Math.max(a, i)) / wide]);
      out.push([d, parts]);
    }
    return out;
  }

  // A word is made once for each size, colour and part of a pixel it starts at, then drawn on whole pixels so that it stays sharp.
  // It is made smaller here, and not by the browser, so that it is as sharp as can be and the same in all of them.
  function word(f, n, px, rgba, more, fx, codes, turned) {
    const [r, gr, b, a] = rgba.map(v => Math.round(v * 255)), key = [n, px.toFixed(3), r, gr, b, a, fx, codes.join(), turned].join('|');
    let t = words.get(key);
    if (t) return t;
    if (words.size > 1500) words.clear();
    const s = px / f.em, pad = Math.ceil(f.left * s) + 1, up = Math.ceil(f.base * s) + 1;
    const letters = codes.map(u => f.letters.get(u < 32 || u === 127 ? 32 : u) ?? f.letters.get(63));        // control characters are blank
    const wide = letters.reduce((t, l) => t + l[1], 0);
    t = sheet(Math.ceil(wide * px + pad * 2) + 1, up + Math.ceil((f.h - f.base) * s) + 1);
    Object.assign(t, { pad, up });
    const g = t.getContext('2d'), total = new Float32Array(t.width * t.height), rows = shares(f.h, s, up - f.base * s);
    const moved = px >= LARGE && more > 0 ? edgesMoved(f, more) : null;
    // The Mac moves each letter left to the nearest of a few places in a pixel: the larger the letters, the fewer.
    const places = Math.floor(32 / px) + 1, placed = x => turned ? x : Math.floor(x * places + 0.01) / places;
    let pen = 0;
    letters.forEach(([at, advance]) => {
      const x0 = pad + placed(fx + pen * px) - f.left * s;
      pen += advance;
      if (at === 0) return;        // a space
      const from = at % f.columns * f.w + Math.floor(at / f.columns) * f.h * f.W, across = shares(f.w, s, x0);
      const line = new Float32Array(f.h);
      for (const [x, xs] of across) {
        if (x < 0 || x >= t.width) continue;
        for (let y = 0; y < f.h; y++) {
          let v = 0;
          for (const [k, share] of xs) { const p = from + y * f.W + k; v += share * (moved ? moved[f.soft[p]] : f.cover[p] * (1 - more) + f.cover[p + f.size] * more); }
          line[y] = v;
        }
        for (const [y, ys] of rows) {
          if (y < 0 || y >= t.height) continue;
          let v = 0;
          for (const [k, share] of ys) v += share * line[k];
          total[y * t.width + x] += v;
        }
      }
    });
    const d = new ImageData(t.width, t.height);
    total.forEach((v, i) => { d.data[i * 4] = r; d.data[i * 4 + 1] = gr; d.data[i * 4 + 2] = b; d.data[i * 4 + 3] = Math.min(255, v) * a / 255; });
    g.putImageData(d, 0, 0);
    words.set(key, t);
    return t;
  }
  function text(n, size, x, y, smooths, [r, g, b, a], codes) {
    const m = c.getTransform(), f = fonts[n];
    if (Math.abs(m.b) > 1e-6 || Math.abs(m.c) > 1e-6) {        // turned, so the word is drawn upright and laid at that angle
      const k = Math.hypot(m.a, m.b), way = Math.sign(m.a * m.d - m.b * m.c), t = word(f, n, size * k, [r, g, b, a], smooths & 1 ? thickening(size * k, r, g, b) : 0, 0, codes, true);
      c.save();
      c.setTransform(m.a / k, m.b / k, m.c / k * way, m.d / k * way, m.e + x * m.a + y * m.c, m.f + x * m.b + y * m.d);
      c.imageSmoothingEnabled = true;
      c.drawImage(t, -t.pad, -t.up);
      c.restore();
      return;
    }
    const px = size * m.a;
    const X = Math.round((m.e + x * m.a) * 60) / 60, v = m.f + y * m.d, Y = smooths & 2 ? Math.round(v) : Math.ceil(v - 0.01);        // as the Mac does
    const t = word(f, n, px, [r, g, b, a], smooths & 1 ? thickening(px, r, g, b) : 0, X - Math.floor(X), codes);
    c.save();
    c.setTransform(1, 0, 0, 1, 0, 0);
    c.drawImage(t, Math.floor(X) - t.pad, Y - t.up);
    c.restore();
  }

  // ---- A game's own thread, if it has one (Sources/Painted/Threads): run() carries on with it until it sleeps, which it does by calling
  // wait(). What asyncify has added to the game lifts its calls off the stack there, and run() has them put back.
  const thread = { asleep: false, stack: 0, lifted: 0, began: 0 }, LONG = 12;        // ms
  function run(buffer, at) {
    const g = window.webGame.game, [stack, lifted, end] = new Int32Array(buffer, at, 3), page = g.__stack_pointer.value;
    g.__stack_pointer.value = thread.asleep ? thread.stack : stack;
    thread.lifted = lifted;
    thread.began = performance.now();
    if (thread.asleep) g.asyncify_start_rewind(lifted); else new Int32Array(buffer, lifted, 2).set([lifted + 8, end]);
    thread.asleep = false;
    g.thread_body();
    if (thread.asleep) g.asyncify_stop_unwind();
    g.__stack_pointer.value = page;
  }
  function wait(already) {
    const g = window.webGame.game;
    if (g.asyncify_get_state() === 2) { g.asyncify_stop_rewind(); return; }        // just woken
    if (already && performance.now() - thread.began < LONG) return;
    thread.asleep = true;
    thread.stack = g.__stack_pointer.value;
    g.asyncify_start_unwind(thread.lifted);
  }

  // ask: 1 for the block of files, 2 for a picture's pixels, whose number comes next, 3 for whether it can draw in 3D, 4 to run the thread.
  function draw(buffer, [[at, count], [number]], ask) {
    if (ask === 1) { new Uint8Array(buffer, at, count).set(files.subarray(0, count)); files = null; return; }
    if (ask === 4) { run(buffer, at); return; }
    if (ask === 2) {
      const p = pictures.get(number), s = sheet(p.width, p.height), g = s.getContext('2d', { willReadFrequently: true });
      g.drawImage(p, 0, 0);
      new Uint8Array(buffer, at, count).set(g.getImageData(0, 0, p.width, p.height).data);
      return;
    }
    const whole = new Int32Array(buffer, at, count), v = new Float32Array(buffer, at, count);
    if (ask === 3) { whole[0] = scenes ? 1 : 0; return; }
    let i = 0;
    const args = { 0: 2, 3: 2, 4: 2, 5: 1, 6: 4, 7: 4, 8: 1, 9: 1, 10: 1, 12: 2, 13: 2, 14: 4, 15: 5, 16: 4, 20: 4, 21: 4, 22: 12, 23: 10, 24: 1, 25: 12,
      26: 4, 27: 3, 28: 8, 29: 6, 31: 1, 32: 1, 35: 7, 36: 6 };
    while (i < count) {
      const op = whole[i++], a = i;
      i += args[op] ?? 0;
      switch (op) {
        case 0:
          while (depth > 0) { c.restore(); depth--; }
          c.setTransform(v[a], 0, 0, v[a + 1], 0, 0);
          c.beginPath();
          break;
        case 1: c.save(); depth++; break;
        case 2: if (depth > 0) { c.restore(); depth--; } break;
        case 3: c.translate(v[a], v[a + 1]); break;
        case 4: c.scale(v[a], v[a + 1]); break;
        case 5: c.rotate(v[a]); break;
        case 6: c.fillStyle = colour(v[a], v[a + 1], v[a + 2], v[a + 3]); break;
        case 7: c.strokeStyle = colour(v[a], v[a + 1], v[a + 2], v[a + 3]); break;
        case 8: c.lineWidth = v[a]; break;
        case 9: c.lineCap = ['butt', 'round', 'square'][whole[a]]; break;
        case 10: c.imageSmoothingEnabled = whole[a] !== 0; c.imageSmoothingQuality = 'high'; break;
        case 11: c.beginPath(); break;
        case 12: c.moveTo(v[a], v[a + 1]); break;
        case 13: c.lineTo(v[a], v[a + 1]); break;
        case 14: c.rect(v[a], v[a + 1], v[a + 2], v[a + 3]); break;
        case 15: c.roundRect(v[a], v[a + 1], v[a + 2], v[a + 3], v[a + 4]); break;
        case 16: {
          const x = v[a] + v[a + 2] / 2, y = v[a + 1] + v[a + 3] / 2;
          c.moveTo(v[a] + v[a + 2], y);
          c.ellipse(x, y, v[a + 2] / 2, v[a + 3] / 2, 0, 0, Math.PI * 2);
          c.closePath();
          break;
        }
        case 17: c.closePath(); break;
        // Core Graphics forgets a path once it is drawn.
        case 18: c.fill(); c.beginPath(); break;
        case 19: c.stroke(); c.beginPath(); break;
        case 20: c.beginPath(); c.rect(v[a], v[a + 1], v[a + 2], v[a + 3]); c.clip(); c.beginPath(); break;
        case 21: c.fillRect(v[a], v[a + 1], v[a + 2], v[a + 3]); break;
        case 22: {        // the top of a picture goes where y is greatest
          const p = picture(buffer, whole[a], whole[a + 1], whole[a + 2], whole[a + 3]);
          c.save();
          c.translate(v[a + 4], v[a + 5] + v[a + 7]);
          c.scale(1, -1);
          c.drawImage(p, ...whole.subarray(a + 8, a + 12), 0, 0, v[a + 6], v[a + 7]);
          c.restore();
          break;
        }
        case 23: {
          const n = whole[a + 9];
          text(whole[a + 8], v[a], v[a + 1], v[a + 2], v[a + 3], v.subarray(a + 4, a + 8), [...whole.subarray(i, i + n)]);
          i += n;
          break;
        }
        case 24: {        // finished with: kept for the next of its size
          const p = pictures.get(whole[a]);
          pictures.delete(whole[a]);
          if (p) keep(p); else scenes?.forget(whole[a]);
          break;
        }
        case 25: {
          const n = whole[a + 11], from = i;
          addFont(buffer, whole[a], whole[a + 1], v[a + 2], whole.subarray(a + 3, a + 11), Array.from({ length: n }, (_, k) => [whole[from + k * 2], v[from + k * 2 + 1]]));
          i += n * 2;
          break;
        }
        case 26: begin(whole[a + 1], whole[a + 2], whole[a + 3]); break;
        case 27: end(whole[a], whole[a + 1], whole[a + 2]); break;
        case 28: {
          const n = whole[a + 7], [x0, y0, r0, x1, y1, r1] = v.subarray(a, a + 6);
          gradient(c.createRadialGradient(x0, y0, r0, x1, y1, r1), whole[a + 6], v.subarray(i, i + n), [x1, y1, r1]);
          i += n;
          break;
        }
        case 29: {
          const n = whole[a + 5];
          gradient(c.createLinearGradient(v[a], v[a + 1], v[a + 2], v[a + 3]), whole[a + 4], v.subarray(i, i + n));
          i += n;
          break;
        }
        case 30: c.clip(); c.beginPath(); break;
        case 31: c.lineJoin = ['miter', 'round', 'bevel'][whole[a]]; break;
        case 32: c.globalAlpha = v[a]; break;
        case 33: {        // what Metal was asked to draw
          const end = a + 1 + whole[a];
          scenes.draw(buffer, whole.subarray(a + 1, end), v.subarray(a + 1, end), reuse, pictures, (id, p) => pictures.set(id, p));
          i = end;
          break;
        }
        case 34: c.fill(); c.stroke(); c.beginPath(); break;
        case 35: c.shadowOffsetX = v[a]; c.shadowOffsetY = -v[a + 1]; c.shadowBlur = v[a + 2]; c.shadowColor = colour(v[a + 3], v[a + 4], v[a + 5], v[a + 6]); break;
        case 36: c.arc(v[a], v[a + 1], v[a + 2], v[a + 3], v[a + 4], whole[a + 5] !== 0); break;
        default: throw new Error('no drawing command ' + op);
      }
    }
  }

  // What is pasted goes to a game that wants it.
  document.addEventListener('paste', e => {
    const g = window.webGame?.game, b = new TextEncoder().encode((e.clipboardData?.getData('text') ?? '').slice(0, 200));
    if (!g) return;
    new Uint8Array(g.memory.buffer, g.inbox_address(), b.length).set(b);
    g.game_paste(b.length);
  });
  document.addEventListener('fullscreenchange', () => window.webGame?.game.game_fullscreen(document.fullscreenElement ? 1 : 0));
  return { draw, scenes, wait };
}
