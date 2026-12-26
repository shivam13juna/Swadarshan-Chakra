import { createServer } from 'node:http';
import { readFile, writeFile, mkdir, mkdtemp, rm } from 'node:fs/promises';
import { resolve, extname, join } from 'node:path';
import { tmpdir } from 'node:os';
import { spawn } from 'node:child_process';
import { setTimeout as delay } from 'node:timers/promises';
import assert from 'node:assert/strict';

const root = process.cwd();
const out = resolve('.artifacts/quiet-ui/web');
await mkdir(out, { recursive: true });
const hosting = JSON.parse(await readFile('firebase.json', 'utf8')).hosting;
const headers = Object.fromEntries(hosting.headers.find(h => h.source === '**').headers.map(h => [h.key, h.value]));
const types = { '.html': 'text/html', '.js': 'text/javascript', '.css': 'text/css', '.png': 'image/png', '.webp': 'image/webp', '.jpg': 'image/jpeg' };
const server = createServer(async (req, res) => {
  try {
    const path = new URL(req.url, 'http://localhost').pathname;
    if (path === '/auth-config.json') { res.writeHead(200, {...headers, 'Content-Type':'application/json'}); res.end('{"enabled":false}'); return; }
    const file = resolve(root, 'web', path === '/' ? 'index.html' : '.' + path);
    if (!file.startsWith(resolve(root, 'web') + '/')) throw new Error('bad path');
    const body = await readFile(file);
    if (path === '/app.js' && req.headers.referer?.endsWith('?slow')) await delay(400);
    res.writeHead(200, { ...headers, 'Content-Type': types[extname(file)] || 'application/octet-stream', 'Content-Length': body.length });
    res.end(body);
  } catch { res.writeHead(404); res.end(); }
});
await new Promise(r => server.listen(0, '127.0.0.1', r));
const url = `http://127.0.0.1:${server.address().port}/`;
const profile = await mkdtemp(join(tmpdir(), 'chakra-check-'));
// Scroll bars that take no width, as on a phone: a Mac's take some only while a mouse is connected to it.
const child = spawn(process.env.CHROME_BIN ?? resolve('.artifacts/history-layout/browser/chrome-headless-shell-mac-arm64/chrome-headless-shell'), [
  '--headless=new', '--disable-gpu', '--no-first-run', '--no-default-browser-check', '--disable-extensions',
  '--disable-background-networking', '--hide-scrollbars', '--remote-debugging-port=0', `--user-data-dir=${profile}`, 'about:blank',
], { stdio: ['ignore', 'ignore', 'pipe'] });
let socket;
let browserLog = '';
child.stderr.on('data', bytes => { browserLog += bytes; });
const errors = [];
let checks = 0;
const check = (value, message) => { assert.ok(value, message); checks++; };
try {
  const endpoint = await new Promise((resolve, reject) => {
    const timeout = setTimeout(() => reject(new Error('Browser startup timed out')), 20000);
    let log = '';
    child.stderr.on('data', bytes => {
      log += bytes;
      const match = log.match(/DevTools listening on (ws:\/\/\S+)/);
      if (match) { clearTimeout(timeout); resolve(match[1]); }
    });
    child.once('exit', code => reject(new Error(`Browser exited ${code}`)));
  });
  socket = new WebSocket(endpoint);
  await new Promise((resolve, reject) => { socket.onopen = resolve; socket.onerror = reject; });
  let id = 0;
  const pending = new Map();
  socket.onclose = () => { for(const request of pending.values()) request.reject(new Error('Browser disconnected: '+browserLog.slice(-4000),{cause:request.stack})); };
  socket.onmessage = event => {
    const msg = JSON.parse(event.data);
    if (msg.id) {
      const request = pending.get(msg.id);
      pending.delete(msg.id);
      if (msg.error) request.reject(new Error(request.method+': '+JSON.stringify(msg.error), {cause:request.stack}));
      else request.resolve(msg.result);
    } else if (msg.method === 'Runtime.exceptionThrown') errors.push(msg.params.exceptionDetails.text);
    else if (msg.method === 'Log.entryAdded' && msg.params.entry.level === 'error') errors.push([msg.params.entry.text, msg.params.entry.url].filter(Boolean).join(' '));
  };
  const send = (method, params = {}, sessionId) => new Promise((resolve, reject) => {
    const requestId = ++id;
    pending.set(requestId, { resolve, reject, method, stack:new Error('Request '+method+' '+JSON.stringify(params).slice(0,200)) });
    socket.send(JSON.stringify({ id: requestId, method, params, sessionId }));
  });
  /// `phone` runs the page as the Android app does: touched, not clicked, with a stand-in for its activity that
  /// records what the page asks for. `touch` is the website on a screen worked by touch, as an iPad's. `slow` holds
  /// the page's code back, and notes each frame's look until it's there.
  async function page(width = 1440, height = 900, { phone = false, touch = phone, slow = false } = {}) {
    const { browserContextId } = await send('Target.createBrowserContext');
    const { targetId } = await send('Target.createTarget', { url: 'about:blank', browserContextId });
    const { sessionId } = await send('Target.attachToTarget', { targetId, flatten: true });
    const call = (method, params) => send(method, params, sessionId);
    await call('Page.enable');
    await call('Runtime.enable');
    await call('Log.enable');
    await call('Emulation.setTimezoneOverride', {timezoneId: 'Asia/Kolkata'});
    await call('Emulation.setFocusEmulationEnabled', { enabled: true });
    await call('Emulation.setEmulatedMedia', {features:[{name:'prefers-reduced-motion',value:'reduce'}]});
    await call('Emulation.setDeviceMetricsOverride', { width, height, deviceScaleFactor: 2, mobile: touch });
    if (touch) await call('Emulation.setTouchEmulationEnabled', { enabled: true });
    if (phone) {
      await call('Page.addScriptToEvaluateOnNewDocument', { source: `window.__asked = [];
        window.SwadarshanAndroid = { insets: () => '{"top":52,"right":0,"bottom":24,"left":0}', setPracticing: on => window.__asked.push(on ? 'begin' : 'end'),
          setOrientation: way => window.__asked.push(way), saveBackup: () => {}, signIn: () => {}, signOut: () => {} };` });
    }
    await call('Page.addScriptToEvaluateOnNewDocument', { source: `
      const RealDate = Date;
      window.Date = class extends RealDate { constructor(...args) { super(...(args.length ? args : [1795003200000])); } static now() { return 1795003200000; } };
      window.__keys = [];
      document.addEventListener('keydown', event => window.__keys.push({key: event.key, time: performance.now() / 1000}));
      window.addEventListener('securitypolicyviolation', event => console.error('CSP: ' + event.violatedDirective));
      // The screen wake lock, recorded: how many locks are held, and how often one was asked for.
      window.__wake = { held: 0, requests: 0 };
      Object.defineProperty(navigator, 'wakeLock', { configurable: true, value: { request: async () => {
        window.__wake.requests++; window.__wake.held++;
        const listeners = [];
        const lock = { released: false, addEventListener: (name, listener) => { if (name === 'release') listeners.push(listener); },
          release: async () => { if (lock.released) return; lock.released = true; window.__wake.held--; listeners.forEach(listener => listener()); } };
        window.__wakeLocks = [...(window.__wakeLocks ?? []), lock];
        return lock;
      } } });
    ` });
    const evaluate = async expression => {
      const result = await call('Runtime.evaluate', { expression, returnByValue: true, awaitPromise: true });
      if (result.exceptionDetails) throw new Error(JSON.stringify(result.exceptionDetails));
      return result.result.value;
    };
    if (slow) await call('Page.addScriptToEvaluateOnNewDocument', { source: `window.__frames = []; (function look() {
      const app = document.querySelector('#app'), placed = document.querySelectorAll('.stage-card').length === 5 && document.querySelector('#orbit-chakra').style.left !== '';
      if (app) window.__frames.push((getComputedStyle(app).opacity === '1' ? 'shown' : 'hidden') + (placed ? ' laid out' : ''));
      requestAnimationFrame(look); })();` });
    await call('Page.navigate', { url: url + (slow ? '?slow' : '') });
    for (let i = 0; i < 100; i++) {
      if (await evaluate(`document.querySelector('#begin-button')?.disabled === false && document.querySelector('#setup-note')?.textContent.length > 0 && document.querySelector('#cycle-chakra')?.complete`)) break;
      await delay(50);
      if (i === 99) throw new Error('App did not load');
    }
    async function begin(mode, stepSeconds = 60) {
      await evaluate(`(() => {
        const set = (id, value, type = 'input') => { const input = document.getElementById(id); input.value = value; input.dispatchEvent(new Event(type, {bubbles:true})); };
        const full = document.getElementById('opens-full-screen'); full.checked = false; full.dispatchEvent(new Event('change', {bubbles:true}));
        set('cycles-input', '3'); set('timing-mode', ${JSON.stringify(mode)}, 'change');
        if (${JSON.stringify(mode)} !== 'freestyle') { set('minutes-input', ${JSON.stringify(mode === 'total' ? String(Math.floor(stepSeconds * 15 / 60)) : String(Math.floor(stepSeconds / 60)))}); set('seconds-input', ${JSON.stringify(mode === 'total' ? String(stepSeconds * 15 % 60) : String(stepSeconds % 60))}); }
        document.getElementById('begin-button').click();
      })()`);
      check(await evaluate(`document.getElementById('app').dataset.phase === 'running'`), `${mode}: begins`);
    }
    async function key(key, code, keyCode) {
      await call('Input.dispatchKeyEvent', { type: 'keyDown', key, code, windowsVirtualKeyCode: keyCode, nativeVirtualKeyCode: keyCode, ...(key === 'Enter' ? {text:'\r',unmodifiedText:'\r'} : {}) });
      await call('Input.dispatchKeyEvent', { type: 'keyUp', key, code, windowsVirtualKeyCode: keyCode, nativeVirtualKeyCode: keyCode });
    }
    const screenshot = async name => {
      const { data } = await call('Page.captureScreenshot', { format: 'png' });
      await writeFile(join(out, `${name}.png`), Buffer.from(data, 'base64'));
    };
    return { call, evaluate, begin, key, screenshot, close: () => send('Target.disposeBrowserContext', {browserContextId}) };
  }


  async function click(p, selector) {
    const point = await p.evaluate(`(async () => { const el=document.querySelector(${JSON.stringify(selector)}); if(!el) throw new Error('Missing '+${JSON.stringify(selector)}); el.scrollIntoView({block:'center',behavior:'instant'}); await new Promise(resolve=>requestAnimationFrame(()=>requestAnimationFrame(resolve))); const r=el.getBoundingClientRect(); return {x:r.x+r.width/2,y:r.y+r.height/2}; })()`);
    await p.call('Input.dispatchMouseEvent', {type:'mousePressed',button:'left',clickCount:1,...point});
    await p.call('Input.dispatchMouseEvent', {type:'mouseReleased',button:'left',clickCount:1,...point});
    await delay(80);
  }
  /// Real touches on a page of this size: a `finger` down and up, perhaps moving or resting, a `tap` at a share of the
  /// page's width and height, and `now`, the screen on view, its step, whether its text is hidden, and the phase.
  /// Each touch carries its own times, as a real one does, so a busy computer doesn't turn a tap into a long press.
  /// `meanwhile` runs while the finger is down.
  const fingers = (p, width, height) => {
    const touches = (type, points, at = Date.now() / 1000) => p.call('Input.dispatchTouchEvent', { type, timestamp: at, touchPoints: points.map(([x, y]) => ({ x: Math.round(x), y: Math.round(y) })) });
    const finger = async (from, to = from, hold = 40, meanwhile) => {
      const at = Date.now() / 1000; await touches('touchStart', [from], at);
      if (to !== from) for (const share of [0.3, 0.6, 1]) await touches('touchMove', [[from[0] + (to[0] - from[0]) * share, from[1] + (to[1] - from[1]) * share]], at + hold / 1000 * share);
      await delay(hold); await meanwhile?.(); await touches('touchEnd', [], at + hold / 1000); await delay(90);
    };
    const tap = (x, y = 0.4) => finger([width * x, height * y]);
    const press = async selector => { const point = await p.evaluate(`(() => { const n = document.querySelector('${selector}'); n.scrollIntoView({ block: 'center', behavior: 'instant' }); const r = n.getBoundingClientRect(); return [r.x + r.width / 2, r.y + r.height / 2]; })()`); await finger(point); };
    const now = () => p.evaluate("[document.querySelector('.view.is-visible').id, document.querySelector('.view.is-visible').id === 'stage' ? document.querySelector('#step-text').textContent.slice(5, 7) : '', document.querySelector('#app').classList.contains('practice-ui-hidden') ? 'quiet' : '', document.querySelector('#app').dataset.phase].filter(Boolean).join(' ')");
    return { touches, finger, tap, press, now };
  };
  /// Cards stay until a touch, a click or a key moves on, all of them or only the ones with the dial: a busy computer
  /// can take longer to deliver one than the three seconds a card lasts.
  const holdCards = (p, which = 'isIntroducing') => p.evaluate(`(async () => { const { SessionEngine: { prototype } } = await import('./engine.js'), usual = prototype.tick;
    prototype.tick = function (now, ...all) { if (!this.${which}) return usual.call(this, now, ...all); this.lastSample = now; return false; }; })()`);
  const phase = p => p.evaluate(`document.querySelector('#app').dataset.phase`);
  const records = p => p.evaluate(`JSON.parse(localStorage.getItem('practiceHistory') || '{"practices":[]}').practices`);
  const space = async p => { await p.key(' ', 'Space', 32); await delay(35); };
  const esc = async p => { await p.key('Escape', 'Escape', 27); await delay(35); };
  async function spaces(p, count) { for(let i=0;i<count;i++) await space(p); }
  const action = (p, name) => click(p, `.view.is-visible [data-action="${name}"]`);
  /// A page that is just reloading has no answer yet: it is asked again.
  const waitFor = async (p, expression) => {
    for(let i=0;i<150;i++) {
      if(await p.evaluate(expression).catch(error => { if(!/navigated or closed|Cannot find.*context/.test(error.message)) throw error; })) return;
      await delay(50);
    }
    throw new Error('Timed out: '+expression);
  };

  const hidden = p => p.evaluate("document.querySelector('#app').classList.contains('practice-ui-hidden')");
  const toggle = p => p.key('s', 'KeyS', 83);
  const modes = async mode => {
    const p = await page();
    await toggle(p);
    check(!await hidden(p), mode + ': S leaves setup visible');
    await p.begin(mode);
    await toggle(p);
    check(!await hidden(p) && await p.evaluate("getComputedStyle(document.querySelector('#cycle-card-title')).visibility === 'visible' && document.querySelector('#cycle-card-title').textContent === 'Cycle 1'"), mode + ': S leaves the cycle introduction and number visible');
    check(await p.evaluate("getComputedStyle(document.querySelector('#cycle-chakra')).visibility === 'visible'"), mode + ': chakra remains visible');
    await waitFor(p, "document.querySelector('#dial-card').classList.contains('is-visible')");
    await toggle(p);
    check(!await hidden(p), mode + ': S leaves the ages dial visible');
    await space(p);
    check(!await hidden(p), mode + ': S on introductory cards did not change the step preference');
    await toggle(p);
    check(await hidden(p) && await phase(p) === 'running', mode + ': S hides a running step UI');
    await p.call('Input.dispatchKeyEvent', {type:'keyDown',key:'s',code:'KeyS',windowsVirtualKeyCode:83,autoRepeat:true});
    await p.call('Input.dispatchKeyEvent', {type:'keyUp',key:'s',code:'KeyS',windowsVirtualKeyCode:83});
    check(await hidden(p), mode + ': holding S does not repeatedly toggle');
    check(await p.evaluate("getComputedStyle(document.querySelector('.stage-overlay')).visibility === 'hidden' && document.querySelector('.stage-overlay').inert && getComputedStyle(document.querySelector('#stage-art')).visibility === 'visible'"), mode + ': only artwork and input zones remain');
    const remaining = await p.evaluate("document.querySelector('#remaining-time').textContent");
    await delay(1250);
    if (mode !== 'freestyle') check(await p.evaluate("document.querySelector('#remaining-time').textContent") !== remaining, mode + ': timer continues while UI is hidden');
    if (mode === 'perStep') await p.screenshot('quiet-step');
    await space(p); await toggle(p);
    check(!await hidden(p) && await p.evaluate("document.querySelector('#dial-card').classList.contains('is-visible') && !document.querySelector('#dial-card [data-action=\"end-after-cycle\"]').inert"), mode + ': between-step cards stay visible after hidden artwork and ignore S');
    if (mode === 'perStep') await p.screenshot('quiet-dial');
    await space(p);
    check(await hidden(p), mode + ': next artwork step restores the hidden-UI choice');
    await spaces(p, 7); await toggle(p);
    check(!await hidden(p) && await p.evaluate("document.querySelector('#cycle-card').classList.contains('is-visible') && document.querySelector('#cycle-card-title').textContent === 'Cycle 2' && getComputedStyle(document.querySelector('#cycle-card-title')).visibility === 'visible'"), mode + ': Cycle 2 stays visible after a hidden cycle and ignores S');
    if (mode === 'perStep') await p.screenshot('quiet-cycle-intro');
    await space(p);
    check(await hidden(p), mode + ': first artwork of the next cycle restores the hidden-UI choice');
    await esc(p);
    check(await phase(p) === 'paused' && !await hidden(p), mode + ': Escape reveals pause controls');
    await esc(p);
    check(await phase(p) === 'running' && await hidden(p), mode + ': resume restores the hidden-UI choice');
    await esc(p);
    await action(p, 'end');
    check(await phase(p) === 'confirming' && !await p.evaluate("document.querySelector('#confirmation').hidden"), mode + ': confirmation remains visible');
    await click(p, '#keep-practicing');
    await esc(p);
    await toggle(p);
    check(!await hidden(p), mode + ': another S restores all controls');
    if (mode === 'perStep') await p.screenshot('visible-step');
    await toggle(p); await esc(p);
    await action(p, 'restart'); await click(p, '#confirm-button');
    check(!await hidden(p) && await phase(p) === 'running', mode + ': restarting resets UI visibility');
    await action(p, 'end-after-cycle'); await space(p); await toggle(p); await spaces(p, 9);
    const saved = await records(p);
    check(await phase(p) === 'complete' && !await hidden(p) && saved.length === 2 && saved.every(r => r.cycles === 1), mode + ': hidden UI preserves completed cycles before and after restarting');
    check(saved.every(r => Array.isArray(r.cycleSteps) && r.cycleSteps.length === 5 && r.cycleSteps.every(Number.isInteger)), mode + ': each cycle\'s step times are kept, five a cycle');
    await p.close();
  };
  const hints = async ([width, height]) => {
    const p = await page(width,height); await p.begin('freestyle'); await space(p);
    await p.screenshot('visible-'+width);
    check(await p.evaluate("(()=>{const r=document.querySelector('#stage .practice-ui-hint').getBoundingClientRect();return r.left>=0 && r.right<=innerWidth && r.bottom<=innerHeight;})()"), 'S hint fits '+width);
    check(await p.evaluate("(() => { const hints = document.querySelector('#running-controls .hints').getBoundingClientRect(); return hints.height > 0 && hints.bottom <= document.querySelector('#stage .practice-ui-hint').getBoundingClientRect().top; })()"), 'S hint does not overlap other shortcuts at '+width);
    await toggle(p); await p.screenshot('hidden-'+width);
    await esc(p); await p.screenshot('paused-'+width);
    check(!await hidden(p), 'pause controls return at '+width);
    await p.close();
  };
  // Setup: the cycle card's chakra in the middle of the five forms, clear of them all, at every size.
  const orbit = async ([width, height, phone]) => {
    const p = await page(width, height, { phone });
    const seen = await p.evaluate(`(() => { const box = n => n.getBoundingClientRect(), chakra = box(document.querySelector('#orbit-chakra')), middle = { x: chakra.x + chakra.width / 2, y: chakra.y + chakra.height / 2 };
      const away = [...document.querySelectorAll('.stage-card')].map(card => box(card)).map(r => Math.hypot(Math.max(0, r.left - middle.x, middle.x - r.right), Math.max(0, r.top - middle.y, middle.y - r.bottom)));
      const panel = box(document.querySelector('#setup')), outer = [...document.querySelectorAll('.stage-card')].map(box);
      return { size: Math.round(chakra.width), clear: Math.min(...away) / (chakra.width / 2), first: away[0], foot: away[2], left: Math.min(...outer.map(r => r.left)) - panel.left, right: panel.right - Math.max(...outer.map(r => r.right)),
        header: box(document.querySelector('.brand-mark')).top, wide: document.documentElement.scrollWidth, pictures: document.querySelectorAll('#orbit .stage-card img').length, others: document.querySelectorAll('#orbit img').length }; })()`);
    check(seen.size >= (width < 360 ? 64 : 80) && seen.size <= 300 && seen.clear > 1.2 && Math.abs(seen.first - seen.foot) < 1 && seen.pictures === 5 && seen.others === 6 && seen.wide <= width, `setup ${width}: the chakra stands in the middle, clear of the five forms (${JSON.stringify(seen)})`);
    if (width < 760) check(Math.abs(seen.left) < 1.5 && Math.abs(seen.right) < 1.5 && seen.header >= (phone ? 52 : 0) + 20, `setup ${width}: the outer forms line up with the panel, and the header has room above it (${JSON.stringify(seen)})`);
    await p.screenshot('setup-'+width);
    // On a phone the account button comes a moment after the page. Before it and with it, the name stands on one
    // line above today's button, clear of both, and nothing below moves.
    if (width < 480) {
      const header = await p.evaluate(`(() => { const box = selector => document.querySelector(selector).getBoundingClientRect(), button = document.querySelector('#account-button'), text = document.createRange();
        text.selectNodeContents(document.querySelector('.brand-hindi'));
        const rows = () => { const name = text.getBoundingClientRect(), today = box('#today-button'); return { lines: text.getClientRects().length, under: Math.round(today.top - box('.brand-text').bottom), today: today.top, circle: box('#orbit').top,
          beside: button.hidden ? null : Math.round(box('#account-button').left - name.right), inside: Math.max(today.right, box('#account-button').right) <= innerWidth - 19 }; };
        const alone = rows(); button.textContent = 'Synced · Account'; button.hidden = false; return { alone, both: rows() }; })()`);
      check([header.alone, header.both].every(rows => rows.lines === 1 && rows.under >= 18 && rows.inside) && header.both.beside >= 6 && Math.abs(header.both.today - header.alone.today) < 0.5 && Math.abs(header.both.circle - header.alone.circle) < 0.5,
        `setup ${width}: the header's two rows, before the account button and with it (${JSON.stringify(header)})`);
    }
    await p.close();
  };
  // Nothing shows until the page's code has laid it out: not the chakra in a corner, nor a header without its room.
  const starting = async ([width, height, phone]) => {
    const p = await page(width, height, { phone, slow: true }); await delay(100);
    const looks = await p.evaluate('window.__frames'), order = looks.filter((look, index) => look !== looks[index - 1]);
    check(order.join(' > ') === 'hidden > shown laid out' && looks.filter(look => look === 'hidden').length > 3, `starting ${width}: the page shows once it is laid out (${JSON.stringify(order)})`);
    await p.close();
  };
  // The screen stays on from Begin until the practice ends, paused or not, while the page is in front.
  const wakeLock = async () => {
    const p = await page();
    const held = () => p.evaluate('window.__wake.held');
    const setHidden = hidden => p.evaluate(`Object.defineProperty(document, 'hidden', {configurable: true, get: () => ${hidden}}); document.dispatchEvent(new Event('visibilitychange'))`);
    check(await held() === 0, 'wake lock: none on setup');
    await p.begin('freestyle');
    await waitFor(p, 'window.__wake.held === 1');
    check(await p.evaluate("document.querySelector('#cycle-card').classList.contains('is-visible')"), 'wake lock: held from the first card');
    await space(p); await esc(p);
    check(await phase(p) === 'paused' && await held() === 1, 'wake lock: still held while paused');
    await action(p, 'end');
    check(await phase(p) === 'confirming' && await held() === 1, 'wake lock: still held while End now asks first');
    await click(p, '#keep-practicing');
    await setHidden(true);
    check(await held() === 0, 'wake lock: let go while the page is hidden');
    await setHidden(false);
    await waitFor(p, 'window.__wake.held === 1');
    check(await phase(p) === 'paused', 'wake lock: asked for again on return, the practice still paused');
    await p.evaluate("window.__wakeLocks.at(-1).release()");
    await waitFor(p, 'window.__wake.held === 1');
    check(await p.evaluate('window.__wake.requests') === 3, 'wake lock: asked for again when the browser lets it go');
    await esc(p);
    await action(p, 'end-after-cycle'); await spaces(p, 9);
    await waitFor(p, "document.querySelector('#app').dataset.phase === 'complete'");
    check(await held() === 0, 'wake lock: let go once the practice is complete');
    await action(p, 'home');
    await p.begin('perStep');
    await waitFor(p, 'window.__wake.held === 1');
    await esc(p); await action(p, 'end'); await click(p, '#confirm-button');
    check(await phase(p) === 'ready' && await held() === 0, 'wake lock: let go when a practice is ended early');
    await p.close();
  };
  // Freestyle cycles: one after another, until End after this cycle or, on the cards that open another, End now.
  const freestyleCycles = async ([width, height]) => {
    const p = await page(width, height), at = `freestyle cycles ${width}`;
    const set = (id, value, type = 'change') => p.evaluate(`(() => { const input = document.getElementById('${id}'); input.value = '${value}'; input.dispatchEvent(new Event('${type}', {bubbles:true})); })()`);
    const text = selector => p.evaluate(`document.querySelector('${selector}').innerText.replace(/\\s+/g, ' ').trim()`);
    const shown = selector => p.evaluate(`[...document.querySelectorAll('.view.is-visible ${selector}')].some(n => n.getClientRects().length > 0)`);
    const kept = async () => (await records(p)).map(r => `${r.cycles}/${r.planned}`).sort().join(' ');
    check(await text('#cycles-hint') === '1–108 rounds' && await shown('#cycles-box'), at + ': a number of cycles at first');
    await set('timing-mode', 'total'); await set('cycles-input', '3', 'input'); await set('minutes-input', '10', 'input'); await set('seconds-input', '00', 'input');
    await set('cycles-mode', 'freestyle');
    check(await p.evaluate("document.querySelector('#timing-mode').value + ' ' + document.querySelector('#minutes-input').value + ':' + document.querySelector('#seconds-input').value + ' ' + document.querySelector('#timing-mode [value=total]').disabled") === 'perStep 0:40 true',
      at + ': a total becomes the same pace per step, and none can be chosen');
    check(!await shown('#cycles-box') && await text('#cycles-hint') === 'As many as you like. End after any cycle.' && await text('.setup-panel .summary') === 'PER CYCLE 3 min 20 sec IN ALL Up to you', at + ': no number to enter, nor a planned time');
    check(await p.evaluate("(() => { const panel = document.querySelector('#setup').getBoundingClientRect(); return [...document.querySelectorAll('#setup *')].every(n => n.getBoundingClientRect().right <= panel.right) && document.documentElement.scrollWidth <= innerWidth; })()"), at + ': setup keeps its width');
    await set('cycles-input', '0', 'input');
    check(!await p.evaluate("document.querySelector('#begin-button').disabled"), at + ': the number waiting in its field does not matter');
    await p.screenshot('open-setup-'+width);
    await p.begin('freestyle');
    check(await text('#card-cycle-counter span') === 'CYCLE 01' && await shown('[data-action="end-after-cycle"]') && !await shown('[data-action="end-between-cycles"]'), at + ': the first card has no total, and nothing yet to end with');
    await spaces(p, 10);
    check(await text('#cycle-card-title') === 'Cycle 2' && await shown('[data-action="end-between-cycles"]') && !await shown('[data-action="end-after-cycle"]') && await kept() === '1/1', at + ': the next card offers to end now, with the cycle kept');
    await p.screenshot('open-card-'+width);
    await space(p);
    check(await text('#stage-cycle-counter span') === 'CYCLE 02' && await text('#cycles-completed') === '1 cycle completed' && await shown('[data-action="end-after-cycle"]') && !await shown('[data-action="end-between-cycles"]'), at + ': on its steps, End after this cycle');
    await action(p, 'end-after-cycle');
    check(await text('#stage .cycle-end-label') === 'Ending after cycle 2', at + ': the end is announced');
    await action(p, 'cancel-cycle-end'); await spaces(p, 10);
    check(await phase(p) === 'running' && await text('#cycles-completed') === '2 cycles completed' && await kept() === '2/2', at + ': cancelled, the cycles go on');
    await action(p, 'end-after-cycle'); await p.screenshot('open-ending-'+width); await spaces(p, 9);
    check(await text('.completion-buttons .gold-button') === 'Back to home screen' && await text('#footer-shortcut') === 'Return Back to home screen', at + ': the way back says where it leads');
    check(await phase(p) === 'complete' && await text('#completed-cycles') === '3 cycles completed this session' && !await shown('#planned-summary') && await kept() === '3/3', at + ': the practice ends after its third cycle, none of it planned');
    await action(p, 'home');
    check(await p.evaluate("document.querySelector('#cycles-mode').value") === 'freestyle', at + ': setup keeps the choice');
    await p.begin('perStep'); await spaces(p, 10); await action(p, 'end-between-cycles');
    check(await phase(p) === 'complete' && await text('#completed-cycles') === '1 cycle completed this session' && !await shown('#planned-summary') && await kept() === '1/1 3/3', at + ': End now, on the card, finishes with what is complete');
    check(await p.evaluate("[...document.querySelectorAll('#session-rows tr')].filter(row => row.innerText.trim()).length") === 1, at + ': no row for the cycle not begun');
    // The page as it was answers until the new one replaces it, so it is marked first.
    await p.evaluate('window.__before = true'); await p.call('Page.reload');
    await waitFor(p, "!window.__before && document.querySelector('#setup-note')?.textContent.length > 0 && document.querySelector('#cycles-mode').value === 'freestyle'");
    await set('cycles-mode', 'number');
    check(await shown('#cycles-box') && await p.evaluate("document.querySelector('#cycles-input').value + ' ' + document.querySelector('#timing-mode [value=total]').disabled") === '3 false', at + ': remembered on the next visit, with the number last entered');
    await p.close();
  };
  // History: a practice step by step, cycle by cycle; one kept before that, all its cycles together; the trend,
  // over the days, weeks or months chosen, in time, cycles or time per cycle; and the bests and step times.
  const pastPractices = async ([width, height]) => {
    const p = await page(width, height);
    const practices = [
      { id: 'older', start: '2026-11-16T06:00:00+05:30', seconds: 900, cycles: 3, planned: 3, timing: 'perStep', steps: [180, 180, 180, 180, 180], device: 'mac' },
      { id: 'detailed', start: '2026-11-18T06:00:00+05:30', seconds: 491, cycles: 2, planned: 3, timing: 'freestyle', steps: [119, 102, 97, 112, 61], cycleSteps: [61, 52, 48, 57, 30, 58, 50, 49, 55, 31], device: 'web' },
    ];
    await p.evaluate(`localStorage.setItem('practiceHistory', ${JSON.stringify(JSON.stringify({ format: 'swadarshan-chakra-history', version: 1, practices }))}); location.reload()`);
    await waitFor(p, "document.querySelectorAll('#sessions-list details').length === 2");
    const table = (index) => p.evaluate(`(() => { const row = document.querySelectorAll('#sessions-list details')[${index}]; row.open = true;
      const table = row.querySelector('table.cycle-table');
      return table && { titles: table.querySelectorAll('thead th').length, rows: [...table.querySelectorAll('tbody tr')].map(r => r.innerText.replace(/\\s+/g, ' ')),
        all: table.querySelector('tfoot tr')?.innerText.replace(/\\s+/g, ' '), note: row.querySelector('.session-detail').textContent }; })()`);
    const detailed = await table(0);
    check(detailed?.titles === 8 && detailed.rows.length === 2 && detailed.rows[0] === '01 1:01 0:52 0:48 0:57 0:30 0:49 4:08'
      && detailed.all === 'ALL 1:59 1:42 1:37 1:52 1:01 0:49 8:11', `history ${width}: a practice shows each cycle by step, then all together (${JSON.stringify(detailed)})`);
    const older = await table(1);
    check(older?.rows.length === 0 && older.all === 'ALL 3:00 3:00 3:00 3:00 3:00 1:00 15:00' && older.note.includes('Each cycle’s own times weren’t kept'),
      `history ${width}: a practice kept before shows all its cycles together (${JSON.stringify(older)})`);
    check(await p.evaluate("(() => { const heads = [...document.querySelector('#sessions-list details[open] thead tr').children].map(th => th.getBoundingClientRect()); return heads.every((r, i) => i === 0 || r.left >= heads[i - 1].right - 0.5); })()"),
      `history ${width}: the table's columns stay apart`);
    if (width < 500) check(await p.evaluate("getComputedStyle(document.querySelector('#sessions-list details[open] .title-long')).display === 'none' && getComputedStyle(document.querySelector('#step-summary .title-long')).display !== 'none'"),
      'history 390: on a phone the last column is simply Total, the completion screen unchanged');
    const trend = () => p.evaluate(`(() => { const chart = document.querySelector('#trend-chart').getBoundingClientRect();
      const now = document.querySelector('.trend-now')?.getBoundingClientRect();
      return { eyebrow: document.querySelector('#trend-eyebrow').textContent, title: document.querySelector('#trend-title').textContent,
        detail: document.querySelector('#trend-detail').textContent, span: document.querySelector('#trend-span').value,
        bars: document.querySelectorAll('.trend-slot').length, ticks: [...document.querySelectorAll('.trend-tick')].map(t => t.innerText.replace(/\\s+/g, ' ').trim()),
        numbers: [...document.querySelectorAll('#trend-stats dd')].map(d => d.textContent), line: document.querySelectorAll('#trend-chart .chart-lines path').length,
        now: now && now.right <= chart.right + 6 && now.top >= chart.top - 6 && now.bottom <= chart.bottom + 6,
        pressed: [...document.querySelectorAll('#trend-measure button')].map(b => b.getAttribute('aria-pressed')) }; })()`);
    const show = span => p.evaluate(`(() => { const s = document.querySelector('#trend-span'); s.value = ${JSON.stringify(span)}; s.dispatchEvent(new Event('change', { bubbles: true })); })()`);
    const week = await trend();
    check(week.eyebrow === 'Trend · time practiced' && week.span === '7-days' && week.bars === 7 && week.ticks.join('|') === 'Thu 12 Nov|Fri 13 Nov|Sat 14 Nov|Sun 15 Nov|Mon 16 Nov 15m|Tue 17 Nov|Today 18 Nov 8m'
      && week.numbers.join('|') === '23 min|8 min|15 min|2 of 3' && week.pressed.join() === 'true,false,false',
      `history ${width}: the trend opens on the last 7 days, every bar dated (${JSON.stringify(week)})`);
    check(week.title === 'Beginning' && week.detail === '7 min a day so far. Keep going, and your trend will show here.' && week.line === 2 && week.now === true,
      `history ${width}: its trend line starts with the first practice (${JSON.stringify(week)})`);
    await click(p, '#trend-measure [data-value="cycles"]');
    const cycles = await trend();
    check(cycles.eyebrow === 'Trend · cycles completed' && cycles.numbers.join('|') === '5 cycles|1.7 cycles|3 cycles|2 of 3' && cycles.pressed.join() === 'false,true,false',
      `history ${width}: the trend counts cycles instead (${JSON.stringify(cycles)})`);
    // This browser's region begins its weeks on Sundays; the history begins them on Mondays all the same.
    const spans = [];
    for (const span of ['30-days', '7-weeks', '12-weeks', '7-months', '12-months']) { await show(span); const now = await trend(); spans.push(`${now.bars} ${now.ticks.at(-1)}`); }
    check(spans.join('|') === `30 18|7 16 Nov 5|12 16 Nov${width < 500 ? '' : ' 5'}|7 Nov 5|12 Nov${width < 500 ? '' : ' 5'}`, `history ${width}: the drop-down shows days, weeks or months (${spans.join('|')})`);
    await click(p, '#trend-measure [data-value="pace"]'); await show('7-days');
    const pace = await trend();
    check(pace.eyebrow === 'Trend · time per cycle' && pace.numbers.join('|') === '4:38|4:06|5:00|4:06' && pace.ticks[4] === 'Mon 16 Nov 5:00' && pace.pressed.join() === 'false,false,true',
      `history ${width}: the trend shows the time per cycle (${JSON.stringify(pace)})`);
    check(await p.evaluate("new Intl.Locale(navigator.language).getWeekInfo().firstDay === 7 && document.querySelector('#calendar-weekdays').firstElementChild.textContent === 'Mon' && document.querySelector('.heat-label').textContent === 'Mon'"),
      `history ${width}: weeks begin on Monday, whatever the browser's region`);
    const rest = await p.evaluate(`({ bests: [...document.querySelectorAll('#bests-list > div')].map(d => [...d.children].map(c => c.textContent).join(' ')), note: document.querySelector('#step-times-note').textContent,
      steps: [...document.querySelectorAll('#step-times-list li')].map(li => li.querySelector('.step-average').textContent + ' ' + li.querySelector('.step-share').textContent), source: document.querySelector('#step-times-source').textContent,
      widths: [...document.querySelectorAll('.step-bar')].map(b => b.getBoundingClientRect().width / b.parentElement.getBoundingClientRect().width), streak: document.querySelector('#history-streak').textContent })`);
    check(rest.bests.join('|') === 'Longest sitting 15 min 16 Nov 2026 · 3 cycles|Most in a sitting 3 cycles 16 Nov 2026 · 15 min|Best week 23 min This week so far · 5 cycles|Longest streak 1 day Since 18 Nov 2026, and still going'
      && rest.streak === 'Current streak: 1 day', `history ${width}: personal bests, each with when it was (${JSON.stringify(rest.bests)})`);
    check(rest.steps.join('|') === '1:00 21%|0:56 20%|0:55 20%|0:58 21%|0:48 17%' && rest.note === 'A cycle takes 4:38 on average. Step 1 gets the most of it, step 5 the least.' && rest.source === 'Averages over 5 cycles.'
      && Math.abs(rest.widths[0] - 1) < 0.01 && Math.abs(rest.widths[4] - 241 / 299) < 0.02, `history ${width}: where the time goes, step by step (${JSON.stringify(rest)})`);
    check(await p.evaluate("[...document.querySelectorAll('.patterns .journey-card')].every(card => card.getBoundingClientRect().right <= innerWidth + 0.5) && document.documentElement.scrollWidth <= innerWidth"),
      `history ${width}: every card fits the window`);
    await p.close();
  };
  // The history's other views, on the practices the core checks read: this month beside last month, and a lifetime;
  // the year at a glance; each step's time over the whole practice; and how long sittings run by part of the day.
  const fixture = await readFile('Tests/fixtures/history-v1.json', 'utf8');
  const views = async ([width, height]) => {
    const p = await page(width, height);
    await p.evaluate(`localStorage.setItem('practiceHistory', ${JSON.stringify(fixture)}); location.reload()`);
    await waitFor(p, "document.querySelector('#sessions-count')?.textContent.startsWith('5 of 19')");
    const show = span => p.evaluate(`(() => { const s = document.querySelector('#trend-span'); s.value = ${JSON.stringify(span)}; s.dispatchEvent(new Event('change', { bubbles: true })); })()`);
    const trend = () => p.evaluate(`(() => { const chart = document.querySelector('#trend-chart').getBoundingClientRect();
      const text = selector => [...document.querySelectorAll(selector)].filter(n => n.offsetParent).map(n => n.innerText.replace(/\\s+/g, ' ').trim());
      const dates = [...document.querySelectorAll('#trend-ticks .trend-date')].filter(n => n.offsetParent).map(n => n.getBoundingClientRect());
      return { eyebrow: document.querySelector('#trend-eyebrow').textContent, title: document.querySelector('#trend-title').textContent, detail: document.querySelector('#trend-detail').textContent,
        numbers: text('#trend-stats dd').join('|'), names: text('#trend-names li').join('|'), measures: text('#trend-measure button').join('|'), pressed: text('#trend-measure [aria-pressed="true"]').join('|'),
        dates: text('#trend-ticks .trend-date').join('|'), rules: text('.trend-rule').join('|'), lines: document.querySelectorAll('.running-now, .running-before').length, bars: document.querySelectorAll('.trend-bar').length,
        apart: dates.every((r, i) => i === 0 || r.left > dates[i - 1].right), ends: [...document.querySelectorAll('.running-dot')].every(d => { const r = d.getBoundingClientRect(); return r.left >= chart.left - 5 && r.right <= chart.right + 5 && r.top >= chart.top - 5 && r.bottom <= chart.bottom + 5; }) }; })()`);
    const groups = await p.evaluate("[...document.querySelectorAll('#trend-span optgroup')].map(g => g.label + ': ' + [...g.children].map(o => o.textContent).join(', ')).join(' | ')");
    check(groups === 'Trend: Last 7 days, Last 30 days, Last 7 weeks, Last 12 weeks, Last 7 months, Last 12 months | Running totals: This month and last, Lifetime',
      `views ${width}: the drop-down offers the trend and the running totals (${groups})`);
    await click(p, '#trend-measure [data-value="pace"]'); await show('this-month');
    const month = await trend();
    check(month.eyebrow === 'This month and last · time practiced' && month.title === '1 hr 43 min ahead' && month.detail === '2 hr 43 min so far in November, against 1 hr by 18 October.'
      && month.numbers === '2 hr 43 min|1 hr|1 hr 20 min|7 of 18' && month.names === 'November|October' && month.rules === '1 hr|2 hr', `views ${width}: this month beside last month (${JSON.stringify(month)})`);
    check(month.measures === 'Time|Cycles' && month.pressed === 'Time' && month.lines === 2 && month.bars === 0 && month.ends && month.apart
      && month.dates === Array.from({ length: 31 }, (_, day) => day + 1).filter(day => width > 500 || day % 2 === 0).join('|'), `views ${width}: two lines, every date that fits, and no time per cycle, which doesn't add up (${JSON.stringify(month)})`);
    await click(p, '#trend-measure [data-value="cycles"]'); await show('lifetime');
    const lifetime = await trend();
    check(lifetime.eyebrow === 'Lifetime · cycles completed' && lifetime.title === '59 cycles' && lifetime.detail === 'Since 1 November 2025: 19 practices on 18 days.' && lifetime.names === ''
      && lifetime.numbers === '35 cycles|3.1 cycles|19|18 of 383' && lifetime.lines === 1 && lifetime.rules === '20 cycles|40 cycles' && lifetime.ends && lifetime.apart && lifetime.dates.endsWith('Aug|Sep|Oct|Nov'),
      `views ${width}: a lifetime's cycles, one line (${JSON.stringify(lifetime)})`);
    await click(p, '#trend-measure [data-value="time"]'); await show('12-weeks');
    const back = await trend();
    check(back.measures === 'Time|Cycles|Time per cycle' && back.bars === 12 && back.lines === 0 && back.names === '' && back.rules === '' && back.apart, `views ${width}: back to the bars (${JSON.stringify(back)})`);

    const calendar = () => p.evaluate(`(() => { const card = document.querySelector('.calendar-card'); const shown = selector => [...document.querySelectorAll(selector)].filter(n => n.offsetParent);
      return { title: document.querySelector('#calendar-month').textContent, height: card.getBoundingClientRect().height, days: shown('.day:not(.is-blank)').length, months: shown('.year-month').map(n => n.innerText.replace(/\\s+/g, ' ').trim()).join('|'),
        summary: shown('#year-summary')[0]?.textContent, previous: document.querySelector('#previous-month').disabled, next: document.querySelector('#next-month').disabled, label: document.querySelector('#previous-month').title,
        shades: ['1', '2', '3', '4'].map(level => shown('.year-day[data-level="' + level + '"]').length).join(), open: shown('.year-month:not(:disabled)').length, sessions: document.querySelector('#sessions-title').textContent }; })()`);
    const november = await calendar();
    await click(p, '#calendar-view [data-value="year"]');
    const year = await calendar();
    check(year.title === 'Last 12 months' && year.months === 'Dec 2025|Jan 2026|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep 50m|Oct 1h20|Nov 2h43' && year.summary === '17 days practiced · 4 hr 53 min' && year.days === 0
      && year.open === 12 && year.next && !year.previous && year.label === 'Previous year', `views ${width}: a year at a glance (${JSON.stringify(year)})`);
    if (width > 500) check(Math.abs(year.height - november.height) < 1.5, `views ${width}: the card keeps its height (${november.height}, ${year.height})`);
    await click(p, '#year-measure [data-value="cycles"]');
    const cycles = await calendar();
    check(cycles.months.endsWith('Sep 10|Oct 16|Nov 31') && cycles.summary === '17 days practiced · 57 cycles' && cycles.shades === '1,10,4,2',
      `views ${width}: its days shaded by their cycles (${JSON.stringify(cycles)})`);
    await click(p, '#previous-month');
    const before = await calendar();
    check(before.title === 'Dec 2024 – Nov 2025' && before.summary === '1 day practiced · 2 cycles' && before.previous && !before.next && before.open === 1, `views ${width}: the year before (${JSON.stringify(before)})`);
    await click(p, '#next-month'); await click(p, '.year-month:nth-child(11)');
    const october = await calendar();
    check(october.title === 'October 2026' && october.days === 31 && october.sessions === 'Sunday, 25 October' && october.label === 'Previous month'
      && await p.evaluate("document.activeElement.textContent === 'Month' && document.activeElement.closest('#calendar-view') !== null"), `views ${width}: a month opens from the year (${JSON.stringify(october)})`);

    await click(p, '#step-times-view [data-value="over"]'); await click(p, '#rhythm-view [data-value="long"]');
    const habits = await p.evaluate(`(() => { const shown = selector => [...document.querySelectorAll(selector)].filter(n => n.offsetParent); const text = n => n.innerText.replace(/\\s+/g, ' ').trim();
      const tracks = shown('.step-line'); return { note: document.querySelector('#step-times-note').textContent, steps: shown('#step-times-list li').map(li => text(li.querySelector('.step-average')) + ' ' + text(li.querySelector('.step-share'))).join('|'),
        source: document.querySelector('#step-times-source').textContent, dots: tracks.map(t => t.querySelectorAll('.step-dot').length).join(), dates: shown('#step-ticks .trend-date').map(text).at(-1), bars: shown('#step-times-list .step-bar').length,
        inside: shown('.step-dot').every(d => { const r = d.getBoundingClientRect(), t = d.closest('li').getBoundingClientRect(); return r.top >= t.top - 1 && r.bottom <= t.bottom + 1; }),
        title: document.querySelector('#rhythm-title').textContent, sitting: document.querySelector('#sittings-note').textContent, rows: shown('#sittings-list li').map(text), from: document.querySelector('#sittings-source').textContent, heat: shown('#heat-map').length }; })()`);
    check(habits.note === 'Much the same since November 2025: a cycle took 5:00 then, and 5:11 in November.' && habits.steps === '1:02 +0:02|1:02 +0:02|1:02 +0:02|1:03 +0:03|1:02 +0:02' && habits.dots === '4,4,4,4,4'
      && habits.source === 'Average times in November, and the change since November 2025.' && habits.dates === 'Nov' && habits.bars === 0 && habits.inside, `views ${width}: each step's time over the whole practice (${JSON.stringify(habits)})`);
    check(habits.title === 'How long you sit · last 12 weeks' && habits.sitting === 'You sit 14 min on average in the early morning.' && habits.from === 'Averages over 18 sittings, by when each began.' && habits.heat === 0
      && habits.rows.join('|') === 'Early morning 4–7 am 14 min 11 sittings|Morning 7 am–noon 15 min 1 sitting|Afternoon noon–5 pm 5 min 1 sitting|Evening 5–9 pm 13 min 2 sittings|Night 9 pm–midnight 1 hr 1 sitting|Late night midnight–4 am 16 min 2 sittings',
      `views ${width}: how long sittings run in each part of the day (${JSON.stringify(habits)})`);
    check(await p.evaluate(`(() => { const inside = [...document.querySelectorAll('.journey-card *')].filter(n => n.offsetParent && !n.closest('svg')); return inside.every(n => n.getBoundingClientRect().right <= n.closest('.journey-card').getBoundingClientRect().right + 1)
      && document.documentElement.scrollWidth <= innerWidth; })()`), `views ${width}: nothing leaves its card`);
    await p.screenshot(`views-${width}`);
    await p.close();
  };

  // Every step's picture fills the screen, held upright too, where each keeps its own part in view and the text
  // over it stands within its shade.
  const pictures = async ([width, height]) => {
    const p = await page(width, height); await p.begin('freestyle');
    const upright = width <= height * 0.8, seen = [];
    for (let step = 1; step <= 5; step++) {
      for (let i = 0; i < 20 && !await p.evaluate("document.querySelector('#stage').classList.contains('is-visible')"); i++) await space(p);
      seen.push(await p.evaluate(`(() => { const layer = document.querySelector('.stage-layer.is-current'), images = [...layer.querySelectorAll('img')];
        const shade = document.querySelector('.stage-shade-bottom').getBoundingClientRect(), title = document.querySelector('#stage-title').getBoundingClientRect();
        return { step: [...document.querySelectorAll('.stage-layer')].indexOf(layer) + 1, images: images.length, shaded: shade.top + 40 < title.top && shade.bottom >= innerHeight - 1,
          filled: images.every(image => { const box = image.getBoundingClientRect(); return getComputedStyle(image).objectFit === 'cover' && box.left <= 0 && box.top <= 0 && box.right >= innerWidth && box.bottom >= innerHeight; }),
          zoom: Math.round(images[0].getBoundingClientRect().height / innerHeight * 100) / 100, focus: getComputedStyle(images[0]).objectPosition }; })()`));
      await space(p);
    }
    check(seen.every((s, i) => s.step === i + 1 && s.images === 2 && s.filled) && (width > 759 && !upright || seen.every(s => s.shaded)), `pictures ${width}: each fills the screen (${JSON.stringify(seen)})`);
    check(seen.map(s => s.zoom).join() === (upright ? '1,1.1,1,1,1' : '1,1,1,1,1') && seen.map(s => s.focus).join() === (upright ? '50% 50%,50% 50%,50% 50%,50% 50%,22% 50%' : Array(5).fill('50% 50%').join()),
      `pictures ${width}: the part in view (${JSON.stringify(seen)})`);
    await p.close();
  };

  // The two chakras are all that moves on setup, in small steps on a phone, so that its screen rests between them.
  // Behind a panel, whose blur would otherwise be drawn again at every turn, both hold still. The one in the middle
  // turns the same way as the cycle card's, which moves on by one form, a fifth of the way round, while its card is shown.
  const chakras = async ([width, height, steps]) => {
    const p = await page(width, height); await p.call('Emulation.setEmulatedMedia', {features:[{name:'prefers-reduced-motion',value:'no-preference'}]});
    const turning = () => p.evaluate(`document.getAnimations().filter(a => a.playState === 'running').map(a => { const time = a.effect.getTiming(); return [a.effect.target.parentElement.className || a.effect.target.className, time.duration / 1000, time.iterations, getComputedStyle(a.effect.target).animationTimingFunction].join(' '); }).sort().join(' | ')`);
    // The pictures load and fade in first.
    await waitFor(p, "[...document.querySelectorAll('.stage-large')].every(picture => picture.classList.contains('is-loaded') && picture.getAnimations().every(fade => fade.playState !== 'running'))");
    const before = await turning(), expected = `brand-mark 60 Infinity steps(900) | orbit-chakra 15 Infinity ${steps}`;
    await p.evaluate("document.querySelector('[data-action=\"add-practice\"]').click()"); await waitFor(p, "document.querySelector('dialog[open]') !== null"); await delay(400);
    const behind = await turning();
    await p.evaluate("document.querySelector('dialog[open]').close()"); await delay(100);
    const after = await turning();
    check(before === expected && behind === '' && after === expected, `chakras ${width}: they turn, and rest behind a panel (${JSON.stringify([before, behind, after])})`);
    const turn = selector => p.evaluate(`(() => { const [a] = document.querySelector('${selector}').getAnimations(); return a && [a.effect.getTiming().duration, ...a.effect.getKeyframes().map(k => k.transform)].join(' '); })()`);
    const middle = await turn('#orbit-chakra img'); await p.begin('freestyle');
    const card = await turn('#cycle-chakra');
    check(middle === '15000 rotate(0deg) scaleX(-1) rotate(360deg) scaleX(-1)' && card === '3000 rotate(0deg) scaleX(-1) rotate(72deg) scaleX(-1)', `chakras ${width}: the middle one turns the same way as the card's, which moves on by one form (${JSON.stringify([middle, card])})`);
    await p.close();
  };

  // The Android app: a tap on either side steps, one in the middle hides the text, and what isn't quite a tap, or
  // lands by a button, does nothing; the screen turns sideways for a practice only when setup says so.
  const androidApp = async ([width, height]) => {
    const p = await page(width, height, { phone: true }), at = `app ${width}`;
    const { touches, finger, tap, press, now } = fingers(p, width, height);
    const expect = async (expected, what) => { const seen = await now(); check(seen === expected, `${at}: ${what} (${seen}, not ${expected})`); };
    const asked = () => p.evaluate("window.__asked.splice(0).join(' ')");
    const begin = async () => { await p.evaluate("document.querySelector('#begin-button').click()"); await delay(60); };
    await holdCards(p);

    check(await asked() === '' && await p.evaluate("getComputedStyle(document.querySelector('label:has(#starts-in-landscape)')).display === 'flex' && !document.querySelector('#starts-in-landscape').checked"), at + ': the landscape option is there, and off');
    check(await p.evaluate("(() => { const o = document.querySelector('#overview'), band = () => o.classList.contains('is-scrolled'); return new Promise(done => { const before = band(); o.scrollTop = 300; setTimeout(() => { const down = band(); o.scrollTop = 0; setTimeout(() => done(!before && down && !band()), 120); }, 120); }); })()"), at + ': the band behind the status bar comes only with scrolling');
    await begin(); check(await asked() === 'begin', at + ': without it, the screen is left as the phone is held');
    await expect('cycle-card running', "the cycle's card"); await tap(0.5); await expect('cycle-card running', 'a tap in the middle of a card does nothing');
    await tap(0.85); await expect('stage 01 running', 'a tap on the right of a card begins the step');
    await tap(0.5); await expect('stage 01 quiet running', 'a tap in the middle hides the text'); await tap(0.5); await expect('stage 01 running', 'and brings it back');
    await tap(0.75); await expect('dial-card running', 'a tap on the right moves on'); await tap(0.75); await expect('stage 02 running', 'and begins the next step from its card');
    await tap(0.25); await expect('stage 01 running', 'a tap on the left goes back'); await tap(0.25); await expect('stage 01 running', 'though not from the first step');
    await finger([width * 0.85, height * 0.4], undefined, 750); await expect('stage 01 running', 'a finger resting there does nothing');
    await finger([4, height * 0.4]); await finger([width - 4, height * 0.4]); await expect('stage 01 running', "nor one on the phone's very edge");
    await finger([width * 0.85, height * 0.3], [width * 0.85, height * 0.6]); await expect('stage 01 running', 'nor an upward or downward drag');
    await touches('touchStart', [[width * 0.8, height * 0.4], [width * 0.6, height * 0.4]]); await delay(40); await touches('touchEnd', []); await delay(90); await expect('stage 01 running', 'nor two fingers');
    const button = await p.evaluate("(() => { const r = document.querySelector('#stage [data-cycle-end] button').getBoundingClientRect(); return [r.x, r.y, r.right, r.bottom]; })()");
    await finger([Math.min(button[0] + 20, width * 0.28), button[1] - 9]); await finger([(button[0] + button[2]) / 2, button[3] + 6]); await expect('stage 01 running', 'nor a tap that just misses a button'); check(await p.evaluate("document.querySelector('#stage .cycle-end-pending').hidden"), at + ': which presses nothing either');
    await finger([width * 0.75, height * 0.4], [width * 0.25, height * 0.42]); await expect('dial-card running', 'a swipe to the left still moves on'); await tap(0.85); await finger([width * 0.25, height * 0.4], [width * 0.75, height * 0.42]); await expect('stage 01 running', 'and one to the right goes back');
    await p.evaluate('window.androidBack()'); await expect('stage 01 paused', 'Back pauses'); await tap(0.15, 0.3); await tap(0.5, 0.3); await expect('stage 01 paused', 'paused, the left and the middle do nothing');
    await tap(0.85, 0.3); await expect('dial-card running', 'and the right resumes and moves on');
    await p.evaluate('window.androidBack()'); await press('#paused-controls [data-action="end"]'); await press('#confirm-button'); check(await phase(p) === 'ready' && await asked() === 'end', at + ': ended, the screen is still as the phone is held');

    await press('label:has(#starts-in-landscape)'); check(await asked() === 'portrait', at + ': ticked, setup stays upright');
    await begin(); check(await asked() === 'begin landscape', at + ': Begin turns the screen sideways');
    await tap(0.85); await p.evaluate('window.androidBack()'); await press('#paused-controls [data-action="restart"]'); await press('#confirm-button'); check(await phase(p) === 'running' && await asked() === '', at + ': paused, asked, and begun again, it stays so');
    const finish = async () => { for (let i = 0; i < 14 && await phase(p) !== 'complete'; i++) { await p.evaluate("window.androidStep('next', false)"); await delay(30); } };
    await finish(); check(await phase(p) === 'complete' && await asked() === 'end portrait', at + ': finished, upright again');
    await press('.completion-buttons [data-action="redo"]'); await expect('cycle-card running', 'Redo this session begins another'); check(await asked() === 'begin landscape', at + ': sideways again');
    await finish(); check(await phase(p) === 'complete' && await asked() === 'end portrait' && (await records(p)).length === 2, at + ': finished too, upright, and both are kept');
    await press('.completion-buttons [data-action="home"]'); check(await phase(p) === 'ready' && await asked() === '', at + ': Back to home screen leads to setup');
    await p.evaluate('window.__before = true'); await p.call('Page.reload'); await waitFor(p, "!window.__before && document.querySelector('#setup-note')?.textContent.length > 0");
    check(await asked() === 'portrait' && await p.evaluate("document.querySelector('#starts-in-landscape').checked"), at + ': remembered the next time');
    await press('label:has(#starts-in-landscape)'); check(await asked() === 'any', at + ': unticked, the screen follows the phone again');
    await p.close();
  };

  // The website on a screen worked by touch, as an iPad's: a tap goes by where it lands, as in the Android app, and one in
  // the middle hides the text. A mouse there keeps the two halves.
  const touchScreen = async ([width, height]) => {
    const p = await page(width, height, { touch: true }), at = `touch ${width}`;
    const { finger, tap, press, now } = fingers(p, width, height);
    const expect = async (expected, what) => { const seen = await now(); check(seen === expected, `${at}: ${what} (${seen}, not ${expected})`); };
    const mouse = async x => { for (const type of ['mousePressed', 'mouseReleased']) await p.call('Input.dispatchMouseEvent', { type, button: 'left', clickCount: 1, x: Math.round(width * x), y: Math.round(height * 0.4) }); await delay(90); };
    await holdCards(p);
    check((await p.evaluate("document.querySelector('#setup-note').textContent")).endsWith('A tap on the right moves to the next step.'), at + ': setup names the tap, not Space');
    await p.evaluate("window.__clicks = 0; document.addEventListener('click', event => { if (event.target.closest('.step-zone')) window.__clicks++; }); document.querySelector('#begin-button').click()"); await delay(60);
    await tap(0.5); await expect('cycle-card running', 'a tap in the middle of a card does nothing'); await tap(0.8); await expect('stage 01 running', 'one on the right begins the step');
    const hint = await p.evaluate(`(() => { const box = n => n.getBoundingClientRect(), hint = document.querySelector('#running-controls .touch-hint'), h = box(hint), name = box(document.querySelector('.stage-info'));
      return { text: hint.textContent, lines: Math.round(h.height / parseFloat(getComputedStyle(hint).lineHeight)), inside: h.left >= 0 && h.right <= innerWidth && h.bottom <= innerHeight, apart: h.left > name.right || h.top > name.bottom,
        keys: [...document.querySelectorAll('#stage .shortcut')].filter(n => n.getClientRects().length).length, cut: document.querySelector('#stage-title').scrollWidth > document.querySelector('#stage-title').clientWidth }; })()`);
    check(hint.text === 'Tap the right side for the next step, the left to go back, the middle to hide this text' && hint.lines <= (width < 360 ? 3 : 2) && hint.inside && hint.apart && hint.keys === 0 && !hint.cut, `${at}: the step says what a tap does (${JSON.stringify(hint)})`);
    await p.screenshot('touch-'+width);
    await tap(0.4); await expect('stage 01 quiet running', 'a tap in the middle hides the text, left of the centre too');
    check(await p.evaluate("getComputedStyle(document.querySelector('.stage-overlay')).visibility === 'hidden' && getComputedStyle(document.querySelector('#stage-art')).visibility === 'visible'"), at + ': only the picture is left');
    await tap(0.6); await expect('stage 01 running', 'one right of it brings it back');
    await tap(0.5); await tap(0.8); await expect('dial-card running', 'with the text hidden, the right side moves on'); await tap(0.8); await expect('stage 02 quiet running', 'to a step as quiet as the last');
    await tap(0.2); await expect('stage 01 quiet running', 'and the left side goes back'); await tap(0.5);
    check(await p.evaluate('window.__clicks') >= 5, at + ": the browser's own click after each tap was no second step");
    await finger([width * 0.85, height * 0.4], undefined, 750); await finger([4, height * 0.4]); await finger([width * 0.75, height * 0.4], [width * 0.25, height * 0.42]); await finger([width * 0.5, height * 0.3], [width * 0.5, height * 0.6]);
    await expect('stage 01 running', 'a resting finger, one on the edge, a swipe or a drag does nothing');
    await delay(820); await mouse(0.6); await expect('dial-card running', "a mouse's click just right of the centre still moves on"); await mouse(0.4); await expect('stage 01 running', 'and just left of it goes back');
    await press('#running-controls [data-action="pause"]'); await expect('stage 01 paused', 'Pause is still a button'); await tap(0.15, 0.3); await tap(0.5, 0.3); await expect('stage 01 paused', 'paused, the left and the middle do nothing');
    await tap(0.85, 0.3); await expect('dial-card running', 'and the right resumes and moves on');
    // Another window comes to the front, and the page back again with a tap.
    await p.evaluate("document.hasFocus = () => false; window.dispatchEvent(new Event('blur'))"); await delay(330); await expect('stage 02 paused', 'leaving the page pauses');
    await tap(0.85, 0.3); await expect('stage 02 paused', 'the tap that brings the page back is no step, if the focus comes after it');
    await finger([width * 0.85, height * 0.3], undefined, 40, () => p.evaluate("delete document.hasFocus; window.dispatchEvent(new Event('focus'))")); await expect('stage 02 paused', 'nor if it comes with it');
    await delay(520); await tap(0.85, 0.3); await expect('dial-card running', 'and the next one is');
    for (let i = 0; i < 12 && await phase(p) !== 'complete'; i++) await tap(0.85); check(await phase(p) === 'complete', at + ': tapped through to the end');
    await press('.completion-buttons [data-action="redo"]'); await expect('cycle-card running', 'and tapped into the same again');
    await p.close();
  };

  // The cycle of ages: three quarters of the window's shorter side, and more of a phone's width held upright, clear of
  // what stands in the corners. Its hand is fixed at the swastika's centre and turns to each step's place.
  const dial = async ([width, height]) => {
    const p = await page(width, height), at = `dial ${width}`, seen = [];
    const look = () => p.evaluate(`(() => { const box = n => n.getBoundingClientRect(), dial = document.querySelector('#yuga-dial'), d = box(dial), face = dial.querySelector('.yuga-dial-face'), hand = document.querySelector('#yuga-dial-hand'), css = getComputedStyle(hand), px = name => parseFloat(css[name]);
      const middle = { x: d.x + d.width / 2, y: d.y + d.height / 2 }, corners = [...document.querySelectorAll('#dial-card .capsule, #dial-card button:not(.step-zone), #dial-card .cycle-end-label')].filter(n => n.getClientRects().length).map(box);
      return { size: d.width, off: Math.hypot(middle.x - innerWidth / 2, middle.y - innerHeight / 2), picture: face.currentSrc.split('/').pop() + ' ' + face.naturalWidth, pin: [(px('left') + px('width') / 2) / d.width, (px('top') + px('height') * 0.9659) / d.width],
        reach: px('height') * (0.9659 - 33 / 2172) / d.width, turn: hand.style.transform, corners: corners.length, clear: Math.min(...corners.map(r => Math.hypot(Math.max(0, r.left - middle.x, middle.x - r.right), Math.max(0, r.top - middle.y, middle.y - r.bottom)))) - d.width / 2 }; })()`);
    await holdCards(p, 'isIntroducingStage'); await p.begin('freestyle'); await waitFor(p, "document.querySelector('#dial-card').classList.contains('is-visible')"); seen.push(await look());
    for (let step = 2; step <= 5; step++) { await spaces(p, 2); if (step === 2) await p.screenshot('dial-'+width); seen.push(await look()); }
    const size = Math.max(Math.min(width, height) * 0.75, Math.min(330, width - 32, height * 0.75));
    check(seen.every(s => Math.abs(s.size - size) < 0.6 && s.off < 1 && s.picture === 'yuga-chakra-v3.webp 1254'), `${at}: ${Math.round(size)}px, in the middle (${JSON.stringify(seen[0])})`);
    check(seen.every(s => Math.abs(s.pin[0] - 628.9 / 1254) < 0.001 && Math.abs(s.pin[1] - 625.7 / 1254) < 0.001 && Math.abs(s.reach - 0.26) < 0.002) && seen.map(s => s.turn).join() === [0, 45, 225, 348, 356].map(turn => `rotate(${turn}deg)`).join(), `${at}: its hand turns about the swastika's centre to each step's place (${JSON.stringify(seen.map(s => [s.pin, s.turn]))})`);
    await action(p, 'end-after-cycle'); const ending = await look();
    check(seen.every(s => s.clear > 8 && s.corners === 3) && ending.clear > 8 && ending.corners === 4, `${at}: clear of the corners, a scheduled end among them (${seen.map(s => Math.round(s.clear))}, ${JSON.stringify(ending)})`);
    await p.close();
  };

  // Redo this session: from the finished screen straight into another, with the same cycles and time.
  const redoing = async ([width, height]) => {
    const p = await page(width, height), at = `redo ${width}`, r = () => p.key('r', 'KeyR', 82).then(() => delay(60));
    const text = selector => p.evaluate(`document.querySelector('${selector}').innerText.replace(/\\s+/g, ' ').trim()`);
    const begun = async (cycles, what) => check(await phase(p) === 'running' && await p.evaluate("document.querySelector('#cycle-card').classList.contains('is-visible')") && await text('#card-cycle-counter span') === cycles
      && await p.evaluate("!document.querySelector('#cycle-card [data-action=\"end-after-cycle\"]').hidden && document.querySelector('#cycle-card .cycle-end-pending').hidden"), `${at}: ${what} (${await text('#card-cycle-counter span')})`);
    await holdCards(p); await p.begin('perStep', 45); await space(p); await action(p, 'end-after-cycle'); await toggle(p); await spaces(p, 9);
    const buttons = await p.evaluate(`(() => { const panel = document.querySelector('#time-summary').getBoundingClientRect(), all = [...document.querySelectorAll('.completion-buttons button')].map(n => [n.textContent, n.getBoundingClientRect()]);
      return { names: all.map(([name]) => name).join('|'), inside: all.every(([, b]) => b.left >= panel.left + 17 && b.right <= panel.right - 17), apart: all.every(([, a], i) => all.slice(i + 1).every(([, b]) => b.left >= a.right + 9 || b.top >= a.bottom + 9)), rows: new Set(all.map(([, b]) => Math.round(b.top / 12))).size, wide: document.documentElement.scrollWidth <= innerWidth }; })()`);
    check(await phase(p) === 'complete' && buttons.names === 'Back to home screen|Redo this session|View history' && buttons.inside && buttons.apart && buttons.wide && buttons.rows === (width > 479 ? 1 : 2), `${at}: offered beside the way home (${JSON.stringify(buttons)})`);
    await p.screenshot('redo-'+width);
    await action(p, 'redo'); await begun('CYCLE 01 / 03', 'the whole three cycles again, though the last practice ended after one'); await space(p);
    check(!await hidden(p) && await text('#remaining-time') === '00:45' && await text('#cycles-completed') === '0 / 3 cycles completed', `${at}: from the start, with the same 45 seconds a step and its text shown (${await text('#remaining-time')})`);
    await r(); check(await phase(p) === 'running', at + ': R does nothing during a step'); await spaces(p, 29);
    const kept = await records(p), rows = await p.evaluate("[...document.querySelectorAll('#today-rows tr:not(.filler)')].map(row => row.children[2].textContent + (row.classList.contains('is-current') ? ' this one' : '')).sort().join('|')");
    check(await phase(p) === 'complete' && kept.length === 2 && new Set(kept.map(k => k.id)).size === 2 && kept.map(k => `${k.cycles}/${k.planned} ${k.timing}`).sort().join('|') === '1/3 perStep|3/3 perStep' && rows === '1 of 3|3 this one', `${at}: both are kept, the second marked as this session (${rows})`);
    const scroller = width > 759 ? '#overview-scroll' : '#overview', down = await p.evaluate(`(() => { const n = document.querySelector('${scroller}'); n.scrollTop = 40; return n.scrollTop; })()`);
    await r(); await begun('CYCLE 01 / 03', 'R does the same'); await spaces(p, 30); const top = await p.evaluate(`document.querySelector('${scroller}').scrollTop`);
    check(await phase(p) === 'complete' && down === 40 && top === 0, `${at}: pressed further down the page, its finished screen still opens at the top (${down}, ${top})`);
    await r(); await space(p); await esc(p); await r();
    check(await phase(p) === 'confirming' && await text('#confirm-title') === 'Begin this practice again?', at + ': and from a pause still asks to restart');
    await click(p, '#confirm-button'); await spaces(p, 10);
    if (width > 759) {
      // Nothing begins over a practice that couldn't be kept, as with Begin.
      await p.evaluate("window.__set = Storage.prototype.setItem; Storage.prototype.setItem = function (key, value) { if (key === 'practiceHistory') throw new Error('full'); return window.__set.call(this, key, value); }");
      await action(p, 'end-after-cycle'); await spaces(p, 10); await r(); check(await phase(p) === 'complete', at + ': it waits while the last practice is not yet saved');
      await p.evaluate('Storage.prototype.setItem = window.__set'); await waitFor(p, "JSON.parse(localStorage.getItem('practiceHistory')).practices.some(practice => practice.cycles === 2)"); await r(); await begun('CYCLE 01 / 03', 'and works once it is');
    }
    await p.close();
  };

  // Each opens its own page in its own browser context, so they run side by side, ten at a time: a card shows for
  // three seconds, which a busier browser can take to answer. The longest go first.
  const jobs = [
    ...[[412, 915], [915, 412]].map(size => () => androidApp(size)), ...[[820, 1180], [1180, 820], [390, 844], [320, 568]].map(size => () => touchScreen(size)), ...[[1440, 900], [390, 844]].map(size => () => redoing(size)), ...['perStep', 'total', 'freestyle'].map(mode => () => modes(mode)),
    ...[[1440, 900], [390, 844]].flatMap(size => [views, freestyleCycles, pastPractices].map(job => () => job(size))),
    ...[[412, 915], [768, 1024], [1440, 900]].map(size => () => pictures(size)), wakeLock,
    ...[[390, 844, 'steps(450)'], [1440, 900, 'linear']].map(size => () => chakras(size)),
    ...[[1024, 640], [390, 844], [844, 390]].map(size => () => hints(size)),
    ...[[2560, 1440], [1440, 900], [1024, 640], [820, 1180], [412, 915], [320, 568], [844, 390], [667, 375]].map(size => () => dial(size)),
    ...[[320, 640], [360, 740, true], [390, 844], [412, 915, true], [430, 932], [768, 1024], [1024, 640], [1440, 900], [2560, 1440]].map(size => () => orbit(size)),
    ...[[412, 915, true], [390, 844], [1440, 900]].map(size => () => starting(size)),
  ];
  await Promise.all(Array.from({ length: 10 }, async () => { while (jobs.length) await jobs.shift()(); }));
  check(errors.length===0, 'no browser or CSP errors: '+errors.join('; '));
  console.log(`${checks} practice UI browser checks passed`);
} finally {
  socket?.close();
  if (child.exitCode === null && child.signalCode === null) {
    const exited = new Promise(resolve => child.once('exit', resolve));
    child.kill(); await exited;
  }
  server.close(); await rm(profile,{recursive:true,force:true,maxRetries:5,retryDelay:100});
}
