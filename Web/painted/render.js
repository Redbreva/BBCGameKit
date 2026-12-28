// Draws what a painted game's CGContext wrote down (Sources/Painted/Shims/CoreGraphics.swift) on a 2D canvas.

export function makeRenderer(canvas, art) {
  const c = canvas.getContext('2d', { alpha: false });
  const pictures = new Map(), spare = new Map(), fonts = [], words = new Map();
  let depth = 0, files = art.pixels;
  const sheet = (w, h) => { const s = document.createElement('canvas'); s.width = w; s.height = h; return s; };
  const colour = (r, g, b, a) => `rgb(${Math.round(r * 255)} ${Math.round(g * 255)} ${Math.round(b * 255)} / ${a})`;

  // A picture's pixels are copied from the game's memory the first time it is drawn.
  function picture(buffer, id, at, w, h) {
    let p = pictures.get(id);
    if (!p) {
      p = spare.get(w + 'x' + h)?.pop() ?? sheet(w, h);
      p.getContext('2d').putImageData(new ImageData(new Uint8ClampedArray(buffer, at, w * h * 4), w, h), 0, 0);
      pictures.set(id, p);
    }
    return p;
  }

  // ---- Lettering. Each font comes as large letters: how much of each pixel they cover, plain and then with thicker strokes.
  function addFont(buffer, n, at, advance, [em, w, h, left, base, columns, first, count]) {
    if (fonts[n]) return;
    const W = w * columns, size = W * h * Math.ceil(count / columns);
    fonts[n] = { cover: new Uint8Array(buffer, at, size * 2).slice(), W, size, advance, em, w, h, left, base, columns, first, count };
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
  function word(f, n, px, ink, more, fx, codes) {
    const key = [n, px.toFixed(3), ink, fx, codes.join()].join('|');
    let t = words.get(key);
    if (t) return t;
    if (words.size > 1500) words.clear();
    const s = px / f.em, pad = Math.ceil(f.left * s) + 1, up = Math.ceil(f.base * s) + 1;
    t = sheet(Math.ceil(codes.length * f.advance * px + pad * 2) + 1, up + Math.ceil((f.h - f.base) * s) + 1);
    Object.assign(t, { pad, up });
    const g = t.getContext('2d'), total = new Float32Array(t.width * t.height), rows = shares(f.h, s, up - f.base * s);
    codes.forEach((u, i) => {
      const at = u - f.first;
      if (at <= 0 || at >= f.count) return;
      const from = at % f.columns * f.w + Math.floor(at / f.columns) * f.h * f.W, across = shares(f.w, s, pad + fx + i * f.advance * px - f.left * s);
      const line = new Float32Array(f.h);
      for (const [x, xs] of across) {
        if (x < 0 || x >= t.width) continue;
        for (let y = 0; y < f.h; y++) {
          let v = 0;
          for (const [k, share] of xs) { const p = from + y * f.W + k; v += share * (f.cover[p] * (1 - more) + f.cover[p + f.size] * more); }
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
    g.fillStyle = ink;
    g.fillRect(0, 0, 1, 1);
    const [r, gr, b, a] = g.getImageData(0, 0, 1, 1).data, d = new ImageData(t.width, t.height);
    total.forEach((v, i) => { d.data[i * 4] = r; d.data[i * 4 + 1] = gr; d.data[i * 4 + 2] = b; d.data[i * 4 + 3] = Math.min(255, v) * a / 255; });
    g.putImageData(d, 0, 0);
    words.set(key, t);
    return t;
  }
  function text(n, size, x, y, way, [r, g, b, a], codes) {
    const m = c.getTransform(), f = fonts[n], px = size * m.a;
    const X = Math.round((m.e + x * m.a) * 4) / 4, Y = Math.round(m.f + y * m.d);        // as the Mac does
    const t = word(f, n, px, colour(r, g, b, a), thickening(px, r, g, b), X - Math.floor(X), codes);
    c.save();
    c.setTransform(1, 0, 0, 1, 0, 0);
    c.drawImage(t, Math.floor(X) - t.pad, Y - t.up);
    c.restore();
  }

  function draw(buffer, [[at, count]], askForFiles) {
    if (askForFiles === 1) { new Uint8Array(buffer, at, count).set(files.subarray(0, count)); files = null; return; }
    const whole = new Int32Array(buffer, at, count), v = new Float32Array(buffer, at, count);
    let i = 0;
    const args = { 0: 2, 3: 2, 4: 2, 6: 4, 7: 4, 8: 1, 9: 1, 10: 1, 12: 2, 13: 2, 15: 5, 20: 4, 21: 4, 22: 8, 23: 10, 24: 1, 25: 11 };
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
        case 6: c.fillStyle = colour(v[a], v[a + 1], v[a + 2], v[a + 3]); break;
        case 7: c.strokeStyle = colour(v[a], v[a + 1], v[a + 2], v[a + 3]); break;
        case 8: c.lineWidth = v[a]; break;
        case 9: c.lineCap = ['butt', 'round', 'square'][whole[a]]; break;
        case 10: c.imageSmoothingEnabled = whole[a] !== 0; c.imageSmoothingQuality = 'high'; break;
        case 11: c.beginPath(); break;
        case 12: c.moveTo(v[a], v[a + 1]); break;
        case 13: c.lineTo(v[a], v[a + 1]); break;
        case 15: c.roundRect(v[a], v[a + 1], v[a + 2], v[a + 3], v[a + 4]); break;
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
          c.drawImage(p, 0, 0, v[a + 6], v[a + 7]);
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
          const p = pictures.get(whole[a]), size = p && p.width + 'x' + p.height;
          pictures.delete(whole[a]);
          if (p) spare.set(size, [...(spare.get(size) ?? []), p].slice(0, 4));
          break;
        }
        case 25: addFont(buffer, whole[a], whole[a + 1], v[a + 2], whole.subarray(a + 3, a + 11)); break;
        default: throw new Error('no drawing command ' + op);
      }
    }
  }

  document.addEventListener('fullscreenchange', () => window.webGame?.game.game_fullscreen(document.fullscreenElement ? 1 : 0));
  return { draw };
}
