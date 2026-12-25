import { createServer } from 'node:http';
import { readFile, writeFile, mkdir, mkdtemp, rm, cp } from 'node:fs/promises';
import { build } from 'esbuild';
import { resolve, extname, join } from 'node:path';
import { tmpdir } from 'node:os';
import { spawn } from 'node:child_process';
import { setTimeout as delay } from 'node:timers/promises';
import assert from 'node:assert/strict';
import { androidPageChecks } from './android-page-checks.mjs';

const root = process.cwd();
await mkdir('.artifacts/auth-browser/site', {recursive:true});
await cp('web/app.css', '.artifacts/auth-browser/site/app.css');
await cp('web/images', '.artifacts/auth-browser/site/images', {recursive:true});
await writeFile('.artifacts/auth-browser/site/index.html', '<!doctype html><meta name="viewport" content="width=device-width,initial-scale=1"><link rel="stylesheet" href="app.css"><button id="account-button" hidden>Sign in to sync</button><span id="fixture-count"></span><dialog id="account-dialog" class="manual-dialog account-dialog"><div id="account-body"></div></dialog><script type="module" src="fixture.js"></script>');
await build({entryPoints:['Tests/auth/browser-fixture.js'],bundle:true,format:'esm',outfile:'.artifacts/auth-browser/site/fixture.js'});
const out = resolve('.artifacts/auth-browser');
await mkdir(out, { recursive: true });
// The page as the Android app bundles it, under /app/, with the policy its activity serves it with.
await rm('.artifacts/auth-browser/site/app', {recursive:true,force:true});
await cp('web', '.artifacts/auth-browser/site/app', {recursive:true});
await writeFile('.artifacts/auth-browser/site/app/auth-config.json', JSON.stringify({enabled:true,firebase:{apiKey:'demo',authDomain:'localhost',projectId:'demo-chakra',appId:'demo'}}));
await build({entryPoints:['Tests/auth/android-account.js'],bundle:true,format:'esm',outfile:'.artifacts/auth-browser/site/app/account.js'});
const activity = await readFile('android/app/src/main/java/com/swadarshan/chakra/MainActivity.kt', 'utf8');
const appPolicy = [...activity.match(/private val policy =([\s\S]*?)\n\n/)[1].matchAll(/"([^"]*)"/g)].map(m => m[1]).join('');
const hosting = JSON.parse(await readFile('firebase.json', 'utf8')).hosting;
const headers = Object.fromEntries(hosting.headers.find(h => h.source === '**').headers.map(h => [h.key, h.value]));
headers['Content-Security-Policy'] = headers['Content-Security-Policy'].replace("connect-src 'self'", "connect-src 'self' http://127.0.0.1:9099 http://127.0.0.1:8080");
const types = { '.html': 'text/html', '.js': 'text/javascript', '.json': 'application/json', '.css': 'text/css', '.png': 'image/png', '.webp': 'image/webp', '.jpg': 'image/jpeg' };
const server = createServer(async (req, res) => {
  try {
    const path = new URL(req.url, 'http://localhost').pathname;
    const file = resolve(root, '.artifacts/auth-browser/site', path.endsWith('/') ? '.' + path + 'index.html' : '.' + path);
    if (!file.startsWith(resolve(root, '.artifacts/auth-browser/site') + '/')) throw new Error('bad path');
    res.writeHead(200, { ...headers, ...(path.startsWith('/app/') && {'Content-Security-Policy': appPolicy}), 'Content-Type': types[extname(file)] || 'application/octet-stream' });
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
const errors = [], questions = [];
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
    } else if (msg.method === 'Page.javascriptDialogOpening') {
      questions.push(msg.params.message); void send('Page.handleJavaScriptDialog', {accept:true}, msg.sessionId);
    } else if (msg.method === 'Runtime.exceptionThrown') errors.push(msg.params.exceptionDetails.text);
    else if (msg.method === 'Log.entryAdded' && msg.params.entry.level === 'error') errors.push((msg.params.entry.url || '') + ' ' + msg.params.entry.text);
  };
  const send = (method, params = {}, sessionId) => new Promise((resolve, reject) => {
    const requestId = ++id;
    pending.set(requestId, { resolve, reject, method, stack:new Error('Request '+method+' '+JSON.stringify(params).slice(0,200)) });
    socket.send(JSON.stringify({ id: requestId, method, params, sessionId }));
  });
  const { targetId } = await send('Target.createTarget', {url:'about:blank'});
  const { sessionId } = await send('Target.attachToTarget', {targetId, flatten:true});
  const call = (method, params={}) => send(method, params, sessionId);
  await call('Runtime.enable'); await call('Log.enable'); await call('Page.enable');
  const evaluate = async expression => {
    const result = await call('Runtime.evaluate',{expression,returnByValue:true,awaitPromise:true});
    if(result.exceptionDetails) throw new Error(JSON.stringify(result.exceptionDetails));
    return result.result.value;
  };
  const until = async expression => { for(let i=0;i<200;i++){ if(await evaluate(expression)) return; await delay(50); } throw new Error('Timed out: '+expression); };
  const capture = async name => call('Page.captureScreenshot',{format:'png'}).then(r=>writeFile(join(out, name+'.png'),Buffer.from(r.data,'base64')));
  await call('Page.navigate',{url});
  await until('!!window.qa');
  check(await evaluate('qa.records.length === 1'), 'guest history remains');
  await evaluate("document.querySelector('#account-button').click()");
  check(await evaluate("document.querySelector('#account-dialog').open"), 'account dialog opens');
  check(await evaluate("!!document.querySelector('.google-button img')"), 'official Google button');
  await capture('welcome-desktop');
  await call('Emulation.setDeviceMetricsOverride',{width:390,height:844,deviceScaleFactor:1,mobile:true});
  await capture('welcome-phone');
  await call('Emulation.setDeviceMetricsOverride',{width:1100,height:900,deviceScaleFactor:1,mobile:false});
  await evaluate("qa.login('alice-browser')");
  await until("qa.uid && document.querySelector('.account-status').textContent === 'Synced'");
  const alice = await evaluate('qa.uid');
  check(await evaluate('qa.records.length === 0'), 'guest history is not uploaded automatically');
  await capture('migration-desktop');
  await evaluate("document.querySelector('.account-practice input').click()");
  await evaluate("[...document.querySelectorAll('#account-body button')].find(b=>b.textContent==='Sync now').click()");
  await until("document.querySelector('.account-status').textContent === 'Synced'");
  check(await evaluate("!document.querySelector('.account-practice input').checked"), 'sync refresh preserves a deselected guest practice');
  check(await evaluate("[...document.querySelectorAll('#account-body button')].find(b=>b.textContent==='Add selected practices').disabled"), 'empty migration selection cannot be submitted');
  await call('Emulation.setDeviceMetricsOverride',{width:320,height:640,deviceScaleFactor:1,mobile:true});
  check(await evaluate('document.documentElement.scrollWidth <= innerWidth'), 'migration fits a narrow phone');
  await capture('migration-phone');
  await call('Emulation.setDeviceMetricsOverride',{width:1100,height:900,deviceScaleFactor:1,mobile:false});
  await evaluate("[...document.querySelectorAll('#account-body button')].find(b=>b.textContent==='Keep guest history on this device').click()");
  await delay(100);
  await evaluate('qa.add()');
  await until("qa.records.length === 1 && document.querySelector('.account-status').textContent === 'Synced'");
  check(true,'manual practice syncs and is acknowledged');
  await capture('synced-desktop');
  await evaluate("document.querySelector('.account-settings summary').click()");
  await until("document.querySelector('.account-settings').open");
  await capture('settings-desktop');
  await evaluate('qa.active(true)');
  await evaluate("qa.login('bob-browser')"); await delay(300);
  check(await evaluate(`qa.uid === ${JSON.stringify(alice)}`),'account change waits for active practice');
  await evaluate('qa.active(false)');
  await until(`qa.uid !== ${JSON.stringify(alice)} && qa.records.length === 0`);
  check(true,'account B is isolated');
  await evaluate("qa.login('alice-browser')");
  await until(`qa.uid === ${JSON.stringify(alice)} && qa.records.length === 1`);
  check(true,'account A history returns');
  await evaluate('qa.markDeleted()');
  await until('qa.records.length === 0');
  check(true,'remote deletion clears local cached practices');
  await evaluate('qa.signOut()');
  await until('qa.uid === null && qa.records.length === 1');
  check(true,'sign out restores separate guest history');
  await call('Emulation.setDeviceMetricsOverride',{width:390,height:844,deviceScaleFactor:1,mobile:true});
  check(await evaluate('document.documentElement.scrollWidth <= innerWidth'),'account dialog fits mobile viewport');
  await call('Page.captureScreenshot',{format:'png'}).then(r=>writeFile(join(out,'account.png'),Buffer.from(r.data,'base64')));
  await androidPageChecks({ send, url, out, check, questions, website: { evaluate, until } });
  // Firestore retries HTTP 409 when deletion races the account-provision transaction; the phone was offline once,
  // when Firestore looks for the network with a picture of Google's, which the page's policy keeps out; and one
  // deletion was confirmed with another account.
  const unexpected=errors.filter(e=>!(e.includes('http://127.0.0.1:8080/') && (e.includes('403 (Forbidden)') || e.includes('409 (Conflict)')))
    && !e.includes('ERR_INTERNET_DISCONNECTED') && !e.includes('https://www.google.com/images/cleardot.gif') && !(e.includes('http://127.0.0.1:9099/') && e.includes('400 (Bad Request)')));
  check(unexpected.length===0,'no unexpected browser errors: '+unexpected.join('; '));
  console.log(`${checks} account browser checks passed`);
} finally {
  socket?.close(); child.kill(); server.close(); await rm(profile,{recursive:true,force:true});
}
