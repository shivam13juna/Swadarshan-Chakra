// The page as the Android app runs it, signing in and syncing beside the website, which stands for the
// practitioner's other device. browser-checks.mjs runs these against the Firebase emulators. The app's activity
// is played by a stand-in: the phone's account picker answers with Google's token, or why there is none.
import { writeFile } from 'node:fs/promises';
import { join } from 'node:path';
import { setTimeout as delay } from 'node:timers/promises';

const activity = `
  const encode = x => btoa(JSON.stringify(x)).replaceAll('+', '-').replaceAll('/', '_').replaceAll('=', '');
  const now = () => Math.floor(Date.now() / 1000);
  window.__app = { account: null, answer: 'cancelled', signIns: 0, signOuts: 0, saved: [] };
  const token = name => encode({ alg: 'none', typ: 'JWT' }) + '.' + encode({ sub: name, email: name + '@example.test', email_verified: true,
    iss: 'https://accounts.google.com', aud: 'fixture', iat: now(), exp: now() + 3600 }) + '.';
  window.SwadarshanAndroid = {
    insets: () => '{"top":40,"right":0,"bottom":24,"left":0}',
    setPracticing: () => {},
    setOrientation: () => {},
    saveBackup: (name, text) => { __app.saved.push({ name, practices: JSON.parse(text).practices.length }); },
    signIn: () => { __app.signIns += 1; setTimeout(() => window.androidSignedIn(__app.account
      ? { status: 'signed-in', token: token(__app.account) } : { status: __app.answer }), 60); },
    signOut: () => { __app.signOuts += 1; },
  };
  if (!localStorage.getItem('practiceHistory')) localStorage.setItem('practiceHistory', JSON.stringify({ format: 'swadarshan-chakra-history', version: 1,
    exported: '2026-12-02T06:00:00Z', practices: [{ id: 'phone-guest', start: '2026-12-01T06:00:00Z', seconds: 300, cycles: 1, planned: 1, timing: 'freestyle' }] }));
`;

export async function androidPageChecks({ send, url, out, check, questions, website }) {
  const { browserContextId } = await send('Target.createBrowserContext');
  const { targetId } = await send('Target.createTarget', { url: 'about:blank', browserContextId });
  const { sessionId } = await send('Target.attachToTarget', { targetId, flatten: true });
  const call = (method, params = {}) => send(method, params, sessionId);
  const evaluate = async expression => {
    const result = await call('Runtime.evaluate', { expression, returnByValue: true, awaitPromise: true });
    if (result.exceptionDetails) throw new Error(`${expression.slice(0, 160)} · ${JSON.stringify(result.exceptionDetails.exception?.description ?? result.exceptionDetails)}`);
    return result.result.value;
  };
  const status = "(document.querySelector('.account-status')?.textContent ?? '')";
  const until = async (expression, what) => {
    for (let i = 0; i < 240; i++) { if (await evaluate(expression)) return; await delay(50); }
    throw new Error(`Timed out on the phone: ${what ?? expression} · ${await evaluate(status)}`);
  };
  const picture = async name => writeFile(join(out, `${name}.png`), Buffer.from((await call('Page.captureScreenshot', { format: 'png' })).data, 'base64'));
  const press = label => evaluate(`(() => { const named = ${JSON.stringify(label)};
    const button = [...document.querySelectorAll('#account-body button')].find(b => (b.getAttribute('aria-label') ?? b.textContent) === named);
    if (!button || button.disabled) throw new Error('Cannot press ' + named); button.click(); })()`);
  const text = "document.querySelector('#account-body').textContent";
  const practices = "[...document.querySelector('#sessions-list').children].filter(row => row.offsetParent).length";
  const guests = "JSON.parse(localStorage.getItem('practiceHistory')).practices.length";
  const account = `new Promise((resolve, reject) => { const open = indexedDB.open('chakra-accounts', 1); open.onerror = () => reject(open.error);
    open.onsuccess = () => { const all = open.result.transaction('profiles').objectStore('profiles').getAll();
      all.onsuccess = () => { open.result.close(); resolve(all.result.map(p => ({ kept: Object.keys(p.documents).length, waiting: Object.keys(p.pending).length }))[0] ?? null); }; }; })`;
  const offline = value => call('Network.emulateNetworkConditions', { offline: value, latency: 0, downloadThroughput: -1, uploadThroughput: -1 });
  const load = async () => { await call('Page.navigate', { url: `${url}app/index.html` }); await until("document.querySelector('#account-button')?.hidden === false", 'the page opens'); };
  /// One cycle in freestyle, stepped through with the volume keys.
  const practice = async () => {
    await until("!document.querySelector('#begin-button').disabled");
    await evaluate("document.querySelector('#begin-button').click()");
    for (let i = 0; i < 30 && !await evaluate("document.querySelector('#app').dataset.phase === 'complete'"); i++) { await evaluate("window.androidStep('next', false)"); await delay(120); }
    await until("document.querySelector('#app').dataset.phase === 'complete'", 'the practice completes');
  };

  await Promise.all(['Page', 'Runtime', 'Log', 'Network'].map(domain => call(`${domain}.enable`)));
  await call('Emulation.setFocusEmulationEnabled', { enabled: true });
  await call('Emulation.setDeviceMetricsOverride', { width: 412, height: 915, deviceScaleFactor: 2, mobile: true });
  await call('Page.addScriptToEvaluateOnNewDocument', { source: activity });

  await load();
  check(await evaluate(`performance.getEntriesByType('resource').every(entry => new URL(entry.name).origin === location.origin) && ${practices} === 1`), 'phone: signed out, nothing leaves it');
  await picture('phone-setup');
  await evaluate("document.querySelector('#account-button').click()");
  check(await evaluate(`document.querySelectorAll('.google-button').length === 1 && !${text}.includes('this tab')`), 'phone: one way to sign in');
  await picture('phone-welcome');
  await press('Sign in with Google');
  await until("__app.signIns === 1 && !document.querySelector('.google-button').disabled");
  check(await evaluate(`${status} === 'Sign-in cancelled. Your history is unchanged.' && ${practices} === 1`), 'phone: closing the account picker changes nothing');
  for (const [answer, words, what] of [
    ['refused', 'Google did not accept the sign-in. Check this phone’s connection, then try again. Your history is unchanged.', "a refusal by Google isn't called a cancellation"],
    ['test-copy', 'This is a test copy of the app, which Google does not sign in. Install the released app instead.', "a debug build says why it can't sign in"],
  ]) {
    await evaluate(`__app.answer = '${answer}'`); await press('Sign in with Google');
    await until("!document.querySelector('.google-button').disabled");
    check(await evaluate(`${status} === ${JSON.stringify(words)} && ${practices} === 1`), `phone: ${what}`);
  }

  await evaluate("__app.account = 'dana-phone'"); await press('Sign in with Google');
  await until(`${status} === 'Synced'`);
  check(await evaluate(`${text}.includes('dana-phone@example.test') && ${text}.includes('Your guest history stays here as it is.') && !${text}.includes('downloaded')`), "phone: signs in with the picker's account and offers this phone's practices");
  check(await evaluate(`${practices} === 0`), 'phone: guest history is not added by itself');
  await picture('phone-migration');
  await press('Add selected practices');
  await until(`!document.querySelector('.account-migration') && ${status} === 'Synced'`);
  check(await evaluate(`__app.saved.length === 0 && ${practices} === 1 && ${guests} === 1`), "phone: added without a file to save, and kept among the guest's");
  await picture('phone-synced');

  await website.evaluate("qa.login('dana-phone')");
  await website.until("qa.uid && qa.records.length === 1 && qa.records[0].id === 'phone-guest'");
  check(true, "phone: its practices reach the other device");
  await website.evaluate('qa.add()'); await until(`${practices} === 2`, "the other device's practice arrives");
  check(true, "phone: the other device's practices reach it");

  await evaluate("document.querySelector('#account-dialog').close()");
  await practice();
  await website.until("qa.records.some(record => record.device === 'Android' && record.cycles === 1)");
  check(await evaluate(`${guests} === 1`), 'phone: a practice there reaches the other device, marked Android, and no guest history');

  await offline(true);
  await evaluate("document.querySelector('[data-action=\"home\"]').click()");
  await practice();
  await until(`${account}.then(a => a.kept === 4 && a.waiting === 1)`, 'the practice is kept offline');
  await delay(400);
  check(await website.evaluate('qa.records.length === 3'), 'phone: offline, a practice is kept on the phone and waits');
  await offline(false);
  await website.until('qa.records.length === 4');
  await until(`${account}.then(a => a.waiting === 0)`, 'nothing waits');
  check(true, 'phone: back online, it syncs by itself');

  await load();
  await until("document.querySelector('#account-button').textContent === 'Synced · Account'", 'the sign-in is remembered');
  check(await evaluate(`__app.signIns === 0 && ${practices} === 4`), 'phone: opened again, it is still signed in');
  await evaluate("document.querySelector('#account-button').click()");
  await press('Export history');
  check(await evaluate("__app.saved.length === 1 && __app.saved[0].practices === 4 && __app.saved[0].name === 'Swadarshan Chakra backup.json'"), 'phone: the history is saved where the practitioner chooses');
  await press('Sign out');
  await until(`document.querySelector('.google-button') && ${practices} === 1`, "the guest's history returns");
  check(await evaluate('__app.signOuts === 1'), 'phone: signed out, the picker forgets the account');

  await evaluate("__app.account = 'dana-phone'"); await press('Sign in with Google');
  await until(`${status} === 'Synced' && ${practices} === 4`);
  await evaluate("__app.account = 'erin-phone'"); await press('Delete account and cloud history');
  await until(`${status}.startsWith('That is another Google account.')`);
  check(await evaluate(`${practices} === 4`) && questions.at(-1).includes('from the cloud and this phone?'), 'phone: another account cannot confirm deleting this one');
  await evaluate("__app.account = 'dana-phone'"); await press('Delete account and cloud history');
  await until("document.querySelector('.google-button')", 'the account is deleted');
  await website.until('qa.records.length === 0');
  check(await evaluate(`${account}.then(a => a === null && ${practices} === 1 && ${guests} === 1)`), "phone: deleting asks for the account again, clears the cloud and this phone's copy, and keeps the guest history");
  await send('Target.disposeBrowserContext', { browserContextId });
}
