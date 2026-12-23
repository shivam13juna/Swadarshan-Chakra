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
    res.writeHead(200, { ...headers, 'Content-Type': types[extname(file)] || 'application/octet-stream' });
    res.end(await readFile(file));
  } catch { res.writeHead(404); res.end(); }
});
await new Promise(r => server.listen(0, '127.0.0.1', r));
const url = `http://127.0.0.1:${server.address().port}/`;
const profile = await mkdtemp(join(tmpdir(), 'chakra-check-'));
const child = spawn(process.env.CHROME_BIN ?? resolve('.artifacts/history-layout/browser/chrome-headless-shell-mac-arm64/chrome-headless-shell'), [
  '--headless=new', '--disable-gpu', '--no-first-run', '--no-default-browser-check', '--disable-extensions',
  '--disable-background-networking', '--remote-debugging-port=0', `--user-data-dir=${profile}`, 'about:blank',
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
    else if (msg.method === 'Log.entryAdded' && msg.params.entry.level === 'error') errors.push(msg.params.entry.text);
  };
  const send = (method, params = {}, sessionId) => new Promise((resolve, reject) => {
    const requestId = ++id;
    pending.set(requestId, { resolve, reject, method, stack:new Error('Request '+method+' '+JSON.stringify(params).slice(0,200)) });
    socket.send(JSON.stringify({ id: requestId, method, params, sessionId }));
  });
  async function page(width = 1440, height = 900) {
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
    await call('Emulation.setDeviceMetricsOverride', { width, height, deviceScaleFactor: 2, mobile: false });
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
    await call('Page.navigate', { url });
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
  const phase = p => p.evaluate(`document.querySelector('#app').dataset.phase`);
  const records = p => p.evaluate(`JSON.parse(localStorage.getItem('practiceHistory') || '{"practices":[]}').practices`);
  const space = async p => { await p.key(' ', 'Space', 32); await delay(35); };
  const esc = async p => { await p.key('Escape', 'Escape', 27); await delay(35); };
  async function spaces(p, count) { for(let i=0;i<count;i++) await space(p); }
  const action = (p, name) => click(p, `.view.is-visible [data-action="${name}"]`);
  const waitFor = async (p, expression) => {
    for(let i=0;i<150;i++) { if(await p.evaluate(expression)) return; await delay(50); }
    throw new Error('Timed out: '+expression);
  };

  const hidden = p => p.evaluate("document.querySelector('#app').classList.contains('practice-ui-hidden')");
  const toggle = p => p.key('s', 'KeyS', 83);
  for (const mode of ['perStep', 'total', 'freestyle']) {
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
  }
  for (const [width,height] of [[1024,640],[390,844],[844,390]]) {
    const p = await page(width,height); await p.begin('freestyle'); await space(p);
    await p.screenshot('visible-'+width);
    check(await p.evaluate("(()=>{const r=document.querySelector('#stage .practice-ui-hint').getBoundingClientRect();return r.left>=0 && r.right<=innerWidth && r.bottom<=innerHeight;})()"), 'S hint fits '+width);
    check(await p.evaluate("document.querySelector('#running-controls').getBoundingClientRect().bottom <= document.querySelector('#stage .practice-ui-hint').getBoundingClientRect().top"), 'S hint does not overlap other shortcuts at '+width);
    await toggle(p); await p.screenshot('hidden-'+width);
    await esc(p); await p.screenshot('paused-'+width);
    check(!await hidden(p), 'pause controls return at '+width);
    await p.close();
  }
  // The screen stays on from Begin until the practice ends, paused or not, while the page is in front.
  {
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
    await action(p, 'practice-again');
    await p.begin('perStep');
    await waitFor(p, 'window.__wake.held === 1');
    await esc(p); await action(p, 'end'); await click(p, '#confirm-button');
    check(await phase(p) === 'ready' && await held() === 0, 'wake lock: let go when a practice is ended early');
    await p.close();
  }
  // History: a practice step by step, cycle by cycle; one kept before that, all its cycles together; and the
  // trend's three charts, in time or in cycles.
  for (const [width, height] of [[1440, 900], [390, 844]]) {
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
    const trend = () => p.evaluate(`({ eyebrow: document.querySelector('#trend-eyebrow').textContent, detail: document.querySelector('#trend-detail').textContent,
      titles: [...document.querySelectorAll('.trend-series-title')].map(t => t.textContent), bars: [...document.querySelectorAll('.trend-chart')].map(c => c.children.length),
      days: [...document.querySelectorAll('.trend-series[data-scale="days"] .trend-stats dd')].map(d => d.textContent),
      pressed: [...document.querySelectorAll('[data-action="trend-measure"]')].map(b => b.getAttribute('aria-pressed')) })`);
    const time = await trend();
    check(time.eyebrow === 'Trend · time practiced' && time.titles.join('|') === 'Each day · last 30 days|Each week · last 12 weeks|Each month · last 12 months'
      && time.bars.join() === '30,12,12' && time.days.join('|') === '23 min|8 min|15 min|2 of 3' && time.pressed.join() === 'true,false',
      `history ${width}: the trend says what it counts, by day, week and month (${JSON.stringify(time)})`);
    await click(p, '[data-action="trend-measure"][data-measure="cycles"]');
    const cycles = await trend();
    check(cycles.eyebrow === 'Trend · cycles completed' && cycles.days.join('|') === '5 cycles|1.7 cycles|3 cycles|2 of 3' && cycles.pressed.join() === 'false,true'
      && cycles.detail === '5 cycles completed in the last 4 weeks, and none in the 4 weeks before. Keep going, and your trend will show here.',
      `history ${width}: the trend counts cycles instead (${JSON.stringify(cycles)})`);
    if (width < 500) check(await p.evaluate("document.querySelector('#trend').getBoundingClientRect().right <= innerWidth"), 'history 390: the trend card fits a phone');
    await p.close();
  }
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
