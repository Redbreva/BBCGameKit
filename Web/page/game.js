// Loads the game and joins it to the page: keys, mouse, controllers, sound, saved settings.
import { makeRenderer } from './render.js?v=BUILD';
import * as look from './look.js?v=BUILD';

const canvas = document.getElementById('screen'), note = document.getElementById('note');
const NAME = document.body.dataset.game, SAVE = NAME + '.';
let game, renderer, memory;
const bytes = (p, n) => new Uint8Array(memory.buffer, p, n);
const text = (p, n) => new TextDecoder().decode(bytes(p, n));
const stats = { frames: 0, work: 0, worst: 0, soundMissed: 0 };

// ---------------------------------------------------------------- what the game asks of the page

let loaded;
const env = {
  js_log: (p, n) => console.log(text(p, n)),
  js_store: (k, kn, v, vn) => { try { localStorage.setItem(SAVE + text(k, kn), text(v, vn)); } catch { /* private window */ } },
  js_load: (k, kn) => {
    let v = null;
    try { v = localStorage.getItem(SAVE + text(k, kn)); } catch { /* private window */ }
    if (v === null) return -1;
    loaded = new TextEncoder().encode(v);
    return loaded.length;
  },
  js_loaded: p => bytes(p, loaded.length).set(loaded),
  js_rumble: (strong, weak, ms) => (ms < 0 ? secondPad() : currentPad())?.vibrationActuator        // below nothing is for the second player's
    ?.playEffect?.('dual-rumble', { duration: Math.abs(ms), strongMagnitude: strong, weakMagnitude: weak })?.catch(() => {}),
  js_draw: (w, wn, h, hn, o, on, s, sn, u) => renderer.draw(memory.buffer, [[w, wn], [h, hn], [o, on], [s, sn]], u),
  js_field: (p, w, h) => renderer.setField(new Float32Array(memory.buffer, p, w * h * 4), w, h),
  js_screen: (p, w, h) => renderer.setScreen(bytes(p, w * h * 4), w, h),
  js_wait: already => renderer.wait(already),        // for a game with a thread of its own
  js_fullscreen: () => {
    if (document.fullscreenElement) document.exitFullscreen();
    else document.documentElement.requestFullscreen?.().catch(() => {});
  },
};

// The few system calls Swift's own library makes.
const wasi = {
  random_get: (p, n) => { for (let i = 0; i < n; i += 65536) crypto.getRandomValues(bytes(p + i, Math.min(65536, n - i))); return 0; },
  clock_time_get: (id, _, p) => {
    const ms = id === 0 ? Date.now() : performance.now();
    new DataView(memory.buffer).setBigUint64(p, BigInt(Math.round(ms * 1e6)), true);
    return 0;
  },
  fd_write: (fd, iov, n, out) => {
    const v = new DataView(memory.buffer);
    let s = '', total = 0;
    for (let i = 0; i < n; i++) {
      const p = v.getUint32(iov + i * 8, true), len = v.getUint32(iov + i * 8 + 4, true);
      s += text(p, len);
      total += len;
    }
    if (s.trim()) (fd === 2 ? console.error : console.log)(s);
    v.setUint32(out, total, true);
    return 0;
  },
  environ_sizes_get: (a, b) => { const v = new DataView(memory.buffer); v.setUint32(a, 0, true); v.setUint32(b, 0, true); return 0; },
  args_sizes_get: (a, b) => wasi.environ_sizes_get(a, b),
  environ_get: () => 0,
  args_get: () => 0,
  fd_prestat_get: () => 8,
  proc_exit: code => { throw new Error('the game stopped (' + code + ')'); },
};

// ---------------------------------------------------------------- keys

// The browser's key names to Mac key codes, which the game uses.
const KEYS = {
  ArrowLeft: 123, ArrowRight: 124, ArrowDown: 125, ArrowUp: 126, Space: 49, Enter: 36, NumpadEnter: 76, Escape: 53,
  Backspace: 51, Tab: 48, Slash: 44, Period: 47, Comma: 43, Semicolon: 41, Quote: 39, Backslash: 42, BracketLeft: 33, BracketRight: 30,
  KeyA: 0, KeyS: 1, KeyD: 2, KeyF: 3, KeyH: 4, KeyG: 5, KeyZ: 6, KeyX: 7, KeyC: 8, KeyV: 9, KeyB: 11, KeyQ: 12, KeyW: 13,
  KeyE: 14, KeyR: 15, KeyY: 16, KeyT: 17, KeyO: 31, KeyU: 32, KeyI: 34, KeyP: 35, KeyL: 37, KeyJ: 38, KeyK: 40, KeyN: 45, KeyM: 46,
  F1: 122, F2: 120, F3: 99, F4: 118, F5: 96, F6: 97, F7: 98, F8: 100, F9: 101, F10: 109, F11: 103, F12: 111,
};
// 1 to 0, - and = do the same as F1 to F12, for keyboards and browsers that keep those for themselves.
const NUMBERS = ['Digit1', 'Digit2', 'Digit3', 'Digit4', 'Digit5', 'Digit6', 'Digit7', 'Digit8', 'Digit9', 'Digit0', 'Minus', 'Equal'];
const NUMBER_CODES = [18, 19, 20, 21, 23, 22, 26, 28, 25, 29, 27, 24];   // what they are on a Mac
const held = new Map();
const modifiers = e => game.game_modifiers(e.shiftKey, e.ctrlKey, e.getModifierState('CapsLock'));

// Ctrl is a key in some games. While one of those is being played, Ctrl with a letter belongs to the game and not the browser.
const ctrlPlays = () => 'ctrl' in document.body.dataset && game.test_state(4) === 1 && game.test_state(6) !== 1;

function keyDown(e) {
  if ((e.metaKey || e.ctrlKey) && !e.altKey && e.key.length === 1 && game.game_command(e.key.toLowerCase().codePointAt(0))) { e.preventDefault(); return; }
  if (e.metaKey || e.altKey) return;
  wakeSound();
  modifiers(e);
  const n = NUMBERS.indexOf(e.code);
  let code = KEYS[e.code];
  if (n >= 0) code = n < game.game_typing() ? NUMBER_CODES[n] : KEYS['F' + (n + 1)];
  if (code === undefined || (e.ctrlKey && e.key.length === 1 && !ctrlPlays())) return;
  e.preventDefault();
  if (e.repeat) { if (held.has(e.code)) game.game_key(held.get(e.code), 2, 0); return; }
  held.set(e.code, code);
  game.game_key(code, 1, [...e.key].length === 1 ? e.key.codePointAt(0) : 0);
}
function keyUp(e) {
  modifiers(e);
  if (held.has(e.code)) game.game_key(held.get(e.code), 0, 0);
  held.delete(e.code);
  if (e.key === 'Meta') { for (const c of held.values()) game.game_key(c, 0, 0); held.clear(); }   // Macs drop key-ups while Command is held
}

// ---------------------------------------------------------------- mouse

function mouse(kind, e) {
  const button = e.button === 2 || (e.button === 0 && e.ctrlKey) ? 1 : e.button === 1 ? 2 : 0;
  game.game_mouse(kind, button, e.clientX, canvas.clientHeight - e.clientY, Math.hypot(e.movementX || 0, e.movementY || 0));
}

// ---------------------------------------------------------------- controllers

let padIndex = null, secondIndex = null;
const currentPad = () => padIndex === null ? null : navigator.getGamepads()[padIndex];
const secondPad = () => secondIndex === null ? null : navigator.getGamepads()[secondIndex];
const padKind = pad => !pad ? 0 : /054c|dualsense|dualshock|playstation/i.test(pad.id) ? 1 : /045e|xbox|xinput/i.test(pad.id) ? 2 : 3;
// Leaves a controller's readings in the inbox.
function padReadings(pad) {
  const v = new Float32Array(memory.buffer, game.inbox_address(), 21);
  for (let i = 0; i < 17; i++) v[i] = pad.buttons[i]?.value ?? 0;
  for (let i = 0; i < 4; i++) v[17 + i] = pad.axes[i] ?? 0;
}
// A game for two whose Join.swift has pad2_connect and pad2_update is told of a second controller too.
function readSecond(pads) {
  let pad = pads.find(p => p.index === secondIndex && p.index !== padIndex);
  if (!pad) {
    pad = pads.find(p => p.mapping === 'standard' && p.index !== padIndex) ?? null;
    const index = pad ? pad.index : null;
    if (index !== secondIndex) { secondIndex = index; game.pad2_connect(padKind(pad)); }
  }
  if (pad) { padReadings(pad); game.pad2_update(); }
}
function readPad() {
  const pads = [...(navigator.getGamepads?.() ?? [])].filter(p => p && p.connected);
  let pad = pads.find(p => p.index === padIndex);
  if (!pad) {
    pad = pads.find(p => p.mapping === 'standard') ?? null;
    const index = pad ? pad.index : null;
    if (index !== padIndex) {
      padIndex = index;
      game.pad_connect(padKind(pad));
    }
  }
  if (game.pad2_connect) readSecond(pads);
  if (!pad) return;
  padReadings(pad);
  game.pad_update();
}

// ---------------------------------------------------------------- sound

const RATE = look.rate ?? 48000, CHUNK = 480, AHEAD = 0.05;   // keep 50 ms ready
let sound = null, speaker = null, sentUntil = 0;

function wakeSound() {
  if (sound) { if (sound.state === 'suspended' && !document.hidden) sound.resume(); return; }
  sound = new AudioContext({ sampleRate: RATE, latencyHint: 'interactive' });
  sound.audioWorklet.addModule('speaker.js?v=BUILD').then(() => {
    speaker = new AudioWorkletNode(sound, 'speaker', { numberOfInputs: 0, outputChannelCount: [2] });
    speaker.port.onmessage = e => { stats.soundMissed = e.data; };
    if (look.room === 0) {            // the game makes its own echo
      speaker.connect(new GainNode(sound, { gain: look.volume ?? 1 })).connect(sound.destination);
      return;
    }
    // Most of the Mac games add 16% of a "medium hall"; this is a similar hall, made from fading noise. A look.js can ask for
    // a smaller room, by how many seconds it takes to fade.
    const long = look.room ?? 1.6, hall = sound.createBuffer(2, RATE * long, RATE);
    for (let c = 0; c < 2; c++) {
      const d = hall.getChannelData(c);
      let soft = 0;
      for (let i = 0; i < d.length; i++) {
        const t = i / RATE * 1.6 / long;
        soft += ((Math.random() * 2 - 1) - soft) * (0.55 - 0.3 * t / 1.6);
        d[i] = t < 0.012 ? 0 : soft * Math.exp(-4.3 * t);
      }
    }
    const reverb = new ConvolverNode(sound, { buffer: hall }), dry = new GainNode(sound, { gain: 0.84 * 0.9 }),
      wet = new GainNode(sound, { gain: 0.16 * 0.9 });
    speaker.connect(dry).connect(sound.destination);
    speaker.connect(reverb).connect(wet).connect(sound.destination);
  }).catch(e => console.error('sound:', e));
}
function feedSound() {
  if (broken || !speaker || sound.state !== 'running') return;
  const now = sound.currentTime;
  if (sentUntil < now) sentUntil = now;
  while (sentUntil < now + AHEAD) {
    const p = game.audio_render(CHUNK);
    const both = new Float32Array(memory.buffer, p, CHUNK * 2).slice();
    speaker.port.postMessage(both, [both.buffer]);
    sentUntil += CHUNK / RATE;
  }
}

// ---------------------------------------------------------------- loading and the frame loop

// The two big files are gzipped by the build, so they are small whatever the web server does.
async function unpack(url, type = 'application/octet-stream') {
  const packed = await fetch(url);
  if (!packed.ok) throw new Error(url + ': ' + packed.status);
  return new Response(packed.body.pipeThrough(new DecompressionStream('gzip')), { headers: { 'content-type': type } });
}

async function layer(url, w, h, channels) {
  const raw = new Uint8Array(await (await unpack(url)).arrayBuffer());
  const pixels = new Uint8Array(w * h * channels);
  for (let c = 0; c < channels; c++)
    for (let y = 0; y < h; y++) {
      let i = c * w * h + y * w, o = (y * w) * channels + c, v = 0;
      for (let x = 0; x < w; x++, i++, o += channels) pixels[o] = v = (v + raw[i]) & 255;
    }
  return pixels;
}
async function artwork(where) {
  const [width, height, more] = where.slice(2, where.indexOf('\n')).split(' ').map((v, i) => i < 2 ? Number(v) : v);
  const [pixels, normals] = await Promise.all([layer('atlas.bin?v=BUILD', width, height, 4), more && layer('normals.bin?v=BUILD', width, height, 3)]);
  return { width, height, pixels, normals };
}

function stopped(e) {
  broken = true;
  sound?.suspend();
  document.body.append(note);
  note.textContent = 'Sorry, the game has stopped. Reload the page to play again.';
  console.error(e);
}

let last = 0, broken = false;
function frame(now) {
  if (broken) return;
  requestAnimationFrame(frame);
  if (window.testHold) { last = now; return; }
  const began = performance.now();
  try { step(Math.min(0.1, Math.max(0, (now - last) / 1000))); } catch (e) { stopped(e); return; }
  last = now;
  const ms = performance.now() - began;
  stats.frames++;
  stats.work += ms;
  stats.worst = Math.max(stats.worst, ms);
}
function step(dt) {
  const w = canvas.clientWidth, h = canvas.clientHeight, k = window.devicePixelRatio || 1;
  const pw = Math.max(1, Math.round(w * k)), ph = Math.max(1, Math.round(h * k));
  if (canvas.width !== pw || canvas.height !== ph) { canvas.width = pw; canvas.height = ph; }
  readPad();
  game.game_frame(dt, w, h, pw, ph);
  feedSound();
}

async function start() {
  const began = performance.now();
  const where = await (await fetch('atlas.txt?v=BUILD')).text();
  const [art, module] = await Promise.all([artwork(where), WebAssembly.instantiateStreaming(unpack(NAME + '.bin?v=BUILD', 'application/wasm'), {
    env, wasi_snapshot_preview1: new Proxy(wasi, { get: (t, k) => t[k] ?? (() => 52), has: () => true }),
  })]);
  game = module.instance.exports;
  memory = game.memory;
  renderer = makeRenderer(canvas, art);
  game._initialize();
  const b = new TextEncoder().encode(where);
  bytes(game.inbox_address(), b.length).set(b);
  game.game_start(b.length);

  addEventListener('keydown', keyDown);
  addEventListener('keyup', keyUp);
  canvas.addEventListener('pointermove', e => mouse(0, e));
  canvas.addEventListener('pointerdown', e => { canvas.setPointerCapture(e.pointerId); canvas.focus(); wakeSound(); mouse(1, e); });
  canvas.addEventListener('pointerup', e => { mouse(2, e); wakeSound(); });
  canvas.addEventListener('pointercancel', e => mouse(2, e));
  canvas.addEventListener('pointerleave', e => mouse(3, e));
  canvas.addEventListener('contextmenu', e => e.preventDefault());
  const leave = () => { game.game_leave(); held.clear(); };
  addEventListener('blur', leave);
  document.addEventListener('visibilitychange', () => {
    if (document.hidden) { leave(); sound?.suspend(); } else sound?.resume();
  });
  setInterval(feedSound, 15);
  note.remove();
  canvas.focus();
  stats.loadMs = performance.now() - began;
  window.webGame = { game, stats, step, sound: () => sound, renderer };
  requestAnimationFrame(t => { last = t; frame(t); });
}
start().catch(e => { note.textContent = 'Sorry, the game could not start. ' + e.message; console.error(e); });
