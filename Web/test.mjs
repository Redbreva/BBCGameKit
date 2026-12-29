// Plays a built game in a separate, hidden, silent copy of Chrome: node test.mjs <site folder or address> <the game's test.mjs> <pictures folder>
// The game's own test.mjs says what is different about it.
import http from 'node:http';
import { readFile, writeFile, mkdir, mkdtemp } from 'node:fs/promises';
import { spawn } from 'node:child_process';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { pathToFileURL } from 'node:url';

const [site, about, out] = process.argv.slice(2);
const { default: own } = await import(pathToFileURL(path.resolve(about)));
await mkdir(out, { recursive: true });
const TYPES = { '.html': 'text/html', '.js': 'text/javascript', '.wasm': 'application/wasm', '.txt': 'text/plain' };
const server = http.createServer(async (q, r) => {
  const name = path.basename(new URL(q.url, 'http://x').pathname) || 'index.html';
  try {
    const b = await readFile(path.join(site, name));
    r.writeHead(200, { 'content-type': TYPES[path.extname(name)] ?? 'application/octet-stream' }).end(b);
  } catch { r.writeHead(404).end(); }
}).listen(0, '127.0.0.1');
await new Promise(d => server.once('listening', d));
const page = /^http/.test(site) ? site : 'http://127.0.0.1:' + server.address().port + '/';

const profile = await mkdtemp(path.join(tmpdir(), 'game-web-'));
const chrome = spawn('/Applications/Google Chrome.app/Contents/MacOS/Google Chrome', ['--headless=new', '--remote-debugging-port=0',
  '--user-data-dir=' + profile, '--no-first-run', '--mute-audio', '--use-angle=metal', '--window-size=1024,832', 'about:blank'], { stdio: ['ignore', 'ignore', 'pipe'] });
const wsUrl = await new Promise((d, f) => {
  let s = '';
  chrome.stderr.on('data', b => { s += b; const m = s.match(/ws:\/\/\S+/); if (m) d(m[0]); });
  setTimeout(() => f(new Error('Chrome did not start: ' + s)), 20000);
});
const ws = new WebSocket(wsUrl);
await new Promise(d => ws.addEventListener('open', d));
let id = 0;
const waiting = new Map(), problems = [], logs = [];
ws.addEventListener('message', e => {
  const m = JSON.parse(e.data);
  if (m.id) { const w = waiting.get(m.id); waiting.delete(m.id); m.error ? w[1](new Error(JSON.stringify(m.error))) : w[0](m.result); }
  if (m.method === 'Runtime.exceptionThrown') problems.push(m.params.exceptionDetails.exception?.description ?? m.params.exceptionDetails.text);
  if (m.method === 'Runtime.consoleAPICalled') (m.params.type === 'error' ? problems : logs).push(m.params.args.map(a => a.value ?? a.description).join(' '));
});
let session;
// Every step has a time limit, so a hang is reported and not waited for.
const send = (method, params = {}) => new Promise((a, b) => {
  const n = ++id, late = setTimeout(() => b(new Error('no answer in 60 s: ' + method + ' ' + JSON.stringify(params).slice(0, 160))), 60000);
  waiting.set(n, [v => { clearTimeout(late); a(v); }, e => { clearTimeout(late); b(e); }]);
  ws.send(JSON.stringify({ id: n, method, params, sessionId: session }));
});
const FIRE = own.fire ?? ['Space', ' '];      // the key that fires, if it isn't Space
const sleep = ms => new Promise(d => setTimeout(d, ms));
const results = [];
const say = line => { results.push(line); console.log(line); };
const check = (name, ok, detail = '') => say([ok ? 'ok  ' : 'FAIL', name, detail].join(' '));

try {
  const { targetId } = await send('Target.createTarget', { url: 'about:blank' });
  session = (await send('Target.attachToTarget', { targetId, flatten: true })).sessionId;
  await send('Runtime.enable');
  await send('Page.enable');
  // What the page is to find in its storage the first time, in a game that would otherwise ask for it.
  if (own.storage) await send('Page.addScriptToEvaluateOnNewDocument', { source: `if (location.protocol !== 'about:' && !localStorage.length) for (const [k, v] of ${JSON.stringify(await own.storage())}) localStorage.setItem(k, v)` });
  await send('Emulation.setDeviceMetricsOverride', { width: 1024, height: 832, deviceScaleFactor: 2, mobile: false });
  const js = async expression => {
    const r = await send('Runtime.evaluate', { expression, awaitPromise: true, returnByValue: true, userGesture: true });
    if (r.exceptionDetails) throw new Error(r.exceptionDetails.exception?.description ?? 'script failed');
    return r.result.value;
  };
  const open = async () => {
    await send('Page.navigate', { url: page });
    for (let i = 0; i < 200; i++) { await sleep(50); if (await js('!!window.webGame || /Sorry/.test(document.body.innerText)')) break; }
    if (!(await js('!!window.webGame'))) throw new Error('did not start: ' + await js('document.body.innerText') + ' ' + problems.join(' | '));
  };
  const state = async () => { const s = await js('[0,1,2,3,4,5,6,7].map(i => webGame.game.test_state(i))');
    return { score: s[0], lives: s[1], wave: s[2], aliens: s[3], phase: s[4], display: s[5], paused: s[6], x: s[7] }; };
  const key = async (code, key, down) => send('Input.dispatchKeyEvent', { type: down ? 'keyDown' : 'keyUp', code, key,
    windowsVirtualKeyCode: key.length === 1 ? key.toUpperCase().charCodeAt(0) : 0, ...(down && key.length === 1 ? { text: key } : {}) });
  const tap = async (code, k) => { await key(code, k, true); await sleep(50); await key(code, k, false); await sleep(60); };
  const click = async (x, y) => { for (const type of ['mousePressed', 'mouseReleased']) await send('Input.dispatchMouseEvent', { type, x, y, button: 'left', clickCount: 1 }); await sleep(80); };
  // Whether the game takes a letter while Ctrl is held, and so keeps it from the browser.
  const ctrlLetter = () => js(`(() => { const send = type => { const e = new KeyboardEvent(type, { code: 'KeyD', key: 'd', ctrlKey: true, bubbles: true, cancelable: true }); document.body.dispatchEvent(e); return e.defaultPrevented; };
    const taken = send('keydown'); send('keyup'); window.dispatchEvent(new KeyboardEvent('keyup', { key: 'Control', code: 'ControlLeft' })); return taken; })()`);
  const shoot = async (name, before = 'webGame.step(0)') => {
    const d = await js(`(() => { ${before}; return document.getElementById('screen').toDataURL('image/png'); })()`);
    await writeFile(path.join(out, name + '.png'), Buffer.from(d.split(',')[1], 'base64'));
  };

  // 1. The same pictures as the Mac's --snapshot.
  await open();
  check('starts in the BBC picture', (await state()).display === 2);
  say('     first load ' + Math.round(await js('webGame.stats.loadMs')) + ' ms');
  const [setting, hiRes] = own.hiRes ?? ['displayMode', 'i:0'];
  await js('window.testHold = true');
  if (setting === 'F12') await js('webGame.game.game_key(111, 1, 0); webGame.step(1/30); webGame.game.game_key(111, 0, 0)');        // it keeps its settings in a file
  else await js(`localStorage.setItem(document.body.dataset.game + '.setting.${setting}', '${hiRes}')`);
  await open();
  check('remembers Hi-Res', (await state()).display === 0);
  await js('window.testHold = true; for (let i = 0; i < 180; i++) webGame.step(1/60)');
  const f = n => `webGame.game.game_key([122,120,99,118,96,97,98,100,101,109,103,111][${n - 1}],1,0); webGame.step(1/30); webGame.game.game_key([122,120,99,118,96,97,98,100,101,109,103,111][${n - 1}],0,0)`;
  await shoot('00_title');
  await shoot('10_title_micro', f(12));
  if (own.titlePages !== false) {
    await shoot('scoring_micro', f(7));
    await shoot('05_scoring', f(12));
    await shoot('01_high_scores', f(5));
    await shoot('controls', f(6));
  } else await js(f(12));

  // 2. A real game, on the keyboard, in real time.
  await open();
  await js('window.testHold = false');
  if (own.begin) await js(own.begin); else await tap('Space', ' ');
  await sleep(400);
  check(own.begin ? 'a game starts' : 'Space starts a game', (await state()).phase !== 0);
  await sleep(2500);
  let x0, x1;
  for (let tries = 0; tries < 3; tries++) {        // the ship may be hit just then
    if (tries) await sleep(4000);
    if (own.keysSteady) await js(own.steady);
    x0 = (await state()).x;
    await key('ArrowRight', 'ArrowRight', true); await sleep(500); await key('ArrowRight', 'ArrowRight', false);
    x1 = (await state()).x;
    if (x1 > x0 + own.stepRight) break;
  }
  check('right arrow moves the ship', x1 > x0 + own.stepRight, x0 + ' to ' + x1);
  const usesCtrl = await js("'ctrl' in document.body.dataset");
  check('Ctrl with a letter is ' + (usesCtrl ? 'the game\'s in play' : 'the browser\'s'), await ctrlLetter() === usesCtrl);
  if (own.play) await own.play({ js, key, tap, click, shoot, state, check, open, sleep });
  else {
    if (own.beforeFiring) await js(own.beforeFiring);
    await key(...FIRE, true);
    for (let i = 0; i < 6; i++) { const k = i % 2 ? 'ArrowRight' : 'ArrowLeft'; await key(k, k, true); await sleep(900); await key(k, k, false); }
    await key(...FIRE, false);
    const s = await state();
    check('firing scores points', s.score > 0, JSON.stringify(s));
  }
  await js('window.testHold = true');
  await shoot('play_hires');
  await js('window.testHold = false');
  for (const [name, code, k, which, before] of own.numberKeys ?? []) {
    if (before) await js(before);
    const n = await js(`webGame.game.test_state(${which})`);
    await tap(code, k);
    check(name, (await js(`webGame.game.test_state(${which})`)) < n);
  }
  if (own.steady) await js(own.steady);
  if (own.pause) await js(own.pause); else if (own.numberKeys) await tap('KeyP', 'p'); else await tap('Digit2', '2');
  check(own.pause ? 'its own key pauses' : own.numberKeys ? 'P pauses' : '2 pauses, as F2', (await state()).paused === 1);
  await js('window.testHold = true'); await shoot('paused'); await js('window.testHold = false');
  const carryOn = own.resume ?? ['F2', 'F2'];
  if (own.resume) await sleep(2500);         // its page may take a moment to come up, and to go
  await tap(...carryOn);
  if (own.resume) await sleep(2500);
  check(carryOn[0] + ' carries on', (await state()).paused === 0);
  await click(1024 * 11.5 / 12, 800); await sleep(100);
  check('clicking F12 on the strip changes the picture', (await state()).display === 2);
  await js('window.testHold = true'); await shoot('play_bbc'); await js('window.testHold = false');
  await js("window.dispatchEvent(new Event('blur'))");
  await sleep(100);
  check('leaving the page pauses', (await state()).paused === 1);
  await tap('F1', 'F1');

  // 3. Sound: is it running, heard, and unbroken?
  const heard = await js(`(async () => {
    const c = webGame.sound(); if (!c) return null;
    let peak = 0;
    ${own.loud ?? ''}
    const [k, ch] = ${JSON.stringify(own.noise ?? [49, 32])};        // the key that makes a noise
    webGame.game.game_key(k, 1, ch);
    for (let i = 0; i < 400; i++) { if (i % 40 === 0) { webGame.game.game_key(k, 0, 0); webGame.game.game_key(k, 1, ch); } webGame.step(1 / 100); const p = webGame.game.audio_render(480); const a = new Float32Array(webGame.game.memory.buffer, p, 960); for (const v of a) peak = Math.max(peak, Math.abs(v)); }
    webGame.game.game_key(k, 0, 0);
    await new Promise(d => setTimeout(d, 500));          // that burst holds up the page's own sound
    const m0 = webGame.stats.soundMissed; await new Promise(d => setTimeout(d, 3000));
    return { state: c.state, rate: c.sampleRate, peak, missed: webGame.stats.soundMissed - m0, delay: Math.round(1000 * (c.baseLatency + (c.outputLatency || 0) + 0.05)) };
  })()`);
  check('sound is running', heard?.state === 'running' && heard.peak > 0.01, JSON.stringify(heard));

  // 4. A high score, in games that have them: played to the end, typed, saved and still there after reloading.
  if (own.goodScore) {
    await js('window.testHold = true');
    await js(own.goodScore);
    for (let i = 0; i < 600 && (await state()).phase !== 2; i++) await js('for (let i = 0; i < 60; i++) webGame.step(1/60)');
    check('a good score asks for initials', (await state()).phase === 2, JSON.stringify(await state()));
    await js('window.testHold = true'); await shoot('initials'); await js('window.testHold = false');
    for (const c of 'M4K') await tap(c === '4' ? 'Digit4' : 'Key' + c, c.toLowerCase());
    await tap('Enter', 'Enter');
    await sleep(200);
    const saved = await js(`localStorage.getItem(document.body.dataset.game + './saves/' + ${own.saves ? JSON.stringify(own.saves) : 'document.title'} + '/${own.scores ?? 'highscores'}.json')`);
    check('the initials are saved, digits and all', /"M4K"/i.test(saved ?? ''), (saved ?? 'nothing').slice(0, 120));
  }
  await open();
  await js('window.testHold = true'); await shoot('after_reload', f(5)); await js('window.testHold = false');

  // 5. Speed, in Hi-Res with the title running, then in play.
  if ((await state()).display === 2) await tap('F12', 'F12');
  if (own.begin) await js(own.begin); else await tap('F1', 'F1');
  await sleep(1500);
  await js('Object.assign(webGame.stats, { frames: 0, work: 0, worst: 0 })');
  await key(...FIRE, true); await sleep(6000); await key(...FIRE, false);
  const st = await js('({ ...webGame.stats })');
  say('     Hi-Res play: ' + (st.frames / 6).toFixed(0) + ' frames a second, ' + (st.work / st.frames).toFixed(2) + ' ms of work each, worst ' + st.worst.toFixed(1) + ' ms');
  say('     graphics: ' + await js("(() => { const g = webGame.renderer.gl; if (!g) return 'a 2D canvas'; const e = g.getExtension('WEBGL_debug_renderer_info'); return g.getParameter(e.UNMASKED_RENDERER_WEBGL) + ', GL error ' + g.getError(); })()"));

  // 6. The mouse, in games that have one, then a pretend controller.
  if (own.goHome) await own.goHome({ js, tap, sleep }); else await tap(...own.home ?? ['F11', 'F11']);
  await click(512, 400);
  check('with KEYS a click does not start a game', (await state()).phase === 0);
  check('Ctrl with a letter is the browser\'s on the title page', !(await ctrlLetter()));
  if (own.mouse !== false) {
    await tap('F8', 'F8');
    await js('window.testHold = true'); await shoot('title_mouse'); await shoot('title_mouse_other', f(12)); await js(f(12)); await js('window.testHold = false');
    await tap('F5', 'F5');
    await click(512, 400);
    check('with MOUSE a click closes a page', (await state()).phase === 0);
    await click(512, 400);
    check('with MOUSE a click starts a game', (await state()).phase !== 0);
    await sleep(2600);
    await send('Input.dispatchMouseEvent', { type: 'mouseMoved', x: 400, y: own.mouseY ?? 500 });
    await send('Input.dispatchMouseEvent', { type: 'mouseMoved', x: 300, y: own.mouseY ?? 500 });
    if (own.mouseSteady) await js(own.steady);
    await sleep(1000);
    const mx = (await state()).x;
    if (own.mouseSteady) await js(own.steady);
    await send('Input.dispatchMouseEvent', { type: 'mouseMoved', x: 700, y: own.mouseY ?? 500 });
    await sleep(own.mouseTurn ?? 1000);
    check('the ship follows the mouse', (await state()).x > mx + own.mouseRight, mx.toFixed(0) + ' to ' + (await state()).x.toFixed(0));
    await tap('F11', 'F11');
  }
  await js(`window.pad = { index: 0, connected: true, mapping: 'standard', id: 'DualSense Wireless Controller (Vendor: 054c)', axes: [0,0,0,0],
    buttons: Array.from({ length: 17 }, () => ({ value: 0 })), vibrationActuator: { playEffect: async () => { window.rumbles = (window.rumbles || 0) + 1; } } };
    navigator.getGamepads = () => [window.pad]`);
  await sleep(100);
  if (own.padKey !== false) await tap('F8', 'F8');
  await click(512, 400);
  check('with JOYSTICK a click does not start a game', (await state()).phase === 0);
  const press = async b => { await js('pad.buttons[' + b + '].value = 1'); await sleep(120); await js('pad.buttons[' + b + '].value = 0'); await sleep(120); };
  if (own.padStarts === false) { if (own.begin) await js(own.begin); else await tap('Space', ' '); }
  else { await press(0); check('the controller starts a game', (await state()).phase !== 0); }
  await sleep(2600);
  if (own.steady) await js(own.steady);
  const p0 = (await state()).x;
  await js('pad.axes[0] = 1; pad.buttons[7].value = ' + (own.stickAlone ? 0 : 1)); await sleep(700); await js('pad.axes[0] = 0; pad.buttons[7].value = 0');
  check('its stick moves the ship', (await state()).x > p0 + own.stickRight);
  if (own.rumbles !== false) {
    if (own.rumble) await js(own.rumble);
    // Not drawn, as that many frames at once would fill the graphics queue and hold up the presses that follow.
    await js(`window.testHold = true; window.realDraw = webGame.renderer.draw; webGame.renderer.draw = () => {}; pad.buttons[7].value = 1;
      for (let i = 0; i < 7200 && !window.rumbles; i++) webGame.step(1/60);
      pad.buttons[7].value = 0; webGame.renderer.draw = realDraw; window.testHold = false`);
    check('it rumbles', await js('window.rumbles > 0'));
    if (own.hums) {                           // an engine that is felt all the time: how to start it and, if it can be, stop it
      if ((await state()).phase !== 1) { await press(0); await sleep(500); }
      const h = await js(`(() => { const g = webGame.game, realDraw = webGame.renderer.draw, count = pad.vibrationActuator.playEffect, felt = [];
        let frame = 0; window.testHold = true; webGame.renderer.draw = () => {};
        pad.vibrationActuator.playEffect = async (_, e) => { felt.push([frame, Math.round(e.duration), e.strongMagnitude]); };
        const go = n => { for (let i = 0; i < n; i++) { webGame.step(1 / 60); frame++; } }, tap = b => { pad.buttons[b].value = 1; go(4); pad.buttons[b].value = 0; go(4); };
        const steady = () => felt.filter(f => f[1] === 250), quiet = n => { go(40); felt.length = 0; go(n); return steady().length; };
        const gaps = n => { felt.length = 0; let left = 0, out = 0; const from = frame; go(n); for (let f = from, k = 0; f < frame; f++) {
          while (k < felt.length && felt[k][0] <= f) left = felt[k++][1] / 1000; if (f > from + 7 && left <= 0) out++; left -= 1 / 60; } return out; };
        const comes = () => { felt.length = 0; for (let i = 0; i < 400 && !steady().length; i++) go(1); return steady().length; };
        // Again if the ship was shot down just then: it has no engine until the next one comes
        let alone, one, strength; const tries = [];
        for (let i = 0; i < 6; i++) { ${own.hums.on}; go(30); const lives = g.test_state(1); comes(); alone = gaps(120); one = steady(); strength = Math.max(0, ...one.map(f => f[2]));
          tries.push([alone, lives, g.test_state(1)]); if (alone === 0 && one.length > 15) break; }
        pad.buttons[7].value = 1; const firing = gaps(120), kicks = felt.length - steady().length, among = steady().length; pad.buttons[7].value = 0;
        const off = ${own.hums.off ? 'true' : 'false'} ? (() => { ${own.hums.off ?? ''}; const n = quiet(60); ${own.hums.on}; return n; })() : 0;
        go(30); tap(9); const paused = g.test_state(6), held = quiet(60); tap(9); go(30);
        const back = comes(), key = c => { g.game_key(c, 1, 0); go(3); g.game_key(c, 0, 0); go(3); };      // F8 is for the title page and the pause
        key(120); key(100); key(122); g.game_key(124, 1, 0); const playing = g.test_state(6) === 0, keys = quiet(60); g.game_key(124, 0, 0);
        key(120); key(100); key(100); key(122); const again = comes();
        ${own.hums.off ?? ''}; pad.vibrationActuator.playEffect = count; webGame.renderer.draw = realDraw; window.testHold = false;
        return { tries, alone, asked: one.length, strength, firing, kicks, among, off, paused, held, back, playing, keys, again, phase: g.test_state(4) }; })()`);
      check('its engine is felt all the time, faintly', h.asked > 15 && h.alone === 0 && h.strength > 0.03 && h.strength < 0.2, JSON.stringify(h));
      check('and with the shots', h.kicks > 0 && h.among > 5 && h.firing === 0);
      check('but not when it is still, paused or played with the keys', h.off === 0 && h.paused === 1 && h.held === 0 && h.back > 0 && h.playing && h.keys === 0 && h.again > 0);
    }
  }
  if (own.steady) await js(own.steady);
  if (own.padPause !== false) {              // in games that pause from the controller
    await press(own.padPause ?? 9);
    check(own.padPause ? 'its button pauses' : 'Options pauses', (await state()).paused === 1);
    if (own.padPause) await sleep(2500);     // its page may take a moment to come up
    await press(own.padResume ?? 9);
    if (own.padPause) await sleep(2500);
    check('and carries on', (await state()).paused === 0);
  }
  await js('navigator.getGamepads = () => []'); await sleep(200);
  check('unplugging it pauses the game', (await state()).paused === 1);

  // 7. Forty minutes of play at full tilt, in both pictures, to find any rare crash. One minute at a time, drawing one
  // frame in sixty: drawing them all with no pause for the screen fills the graphics queue, which real play never does. A game
  // that waits for each picture to be shown (drawAll) would stand still, so it draws them all, with a pause after each minute.
  await tap('F1', 'F1');
  await js(`window.testHold = true; window.soak = { i: 0, wave: 0, games: 1, phases: {} };
    window.realDraw = webGame.renderer.draw; webGame.renderer.draw = (...a) => { if (soak.i % ${own.drawAll ? 1 : 60} === 0) realDraw(...a); };
    window.minute = () => {
      const g = webGame.game, press = c => { g.game_key(c, 1, 0); webGame.step(1 / 60); g.game_key(c, 0, 0); };
      for (const end = soak.i + 3600; soak.i < end; soak.i++) {
        const i = soak.i;
        if (i % 90 === 0) { g.game_key(i % 180 ? 123 : 124, 1, 0); g.game_key(i % 180 ? 124 : 123, 0, 0); g.game_key(49, 0, 0); g.game_key(49, 1, 32); }
        ${own.keepGoing}
        if (i % 20000 === 19999) press(111);
        webGame.step(1 / 60);
        soak.wave = Math.max(soak.wave, g.test_state(2)); soak.phases[g.test_state(4)] = 1;
        if (g.test_state(4) === 2) press(36);
        if (g.test_state(4) === 0) { press(122); soak.games++; }
      }
      return g.memory.buffer.byteLength / 1048576;
    }`);
  const before = Date.now(), memory = [];
  for (let m = 0; m < 40; m++) { memory.push(await js('minute()')); if (own.drawAll) await sleep(150); }
  await js('webGame.renderer.draw = realDraw; window.testHold = false');
  check('forty minutes of play without a crash', await js('soak.i === 144000'), JSON.stringify({ ...(await js('({ ...soak, phases: Object.keys(soak.phases).join() })')),
    memoryMB: [memory[0], memory[20], memory[39]], seconds: Math.round((Date.now() - before) / 1000) }));
  check('and games were finished in them', await js('soak.games > 1'));
  check('no errors in the page', problems.length === 0, problems.slice(0, 5).join(' | '));
} catch (e) {
  say('FAIL ' + e.stack + '\n' + problems.slice(0, 5).join('\n'));
} finally {
  if (logs.length) console.log('logs: ' + logs.slice(0, 5).join(' | '));
  ws.close(); chrome.kill(); server.close();
  process.exit(results.some(r => r.startsWith('FAIL')) ? 1 : 0);
}
