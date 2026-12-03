// The browser test harness of WasmPages (`WasmPages.BROWSER_HARNESS`): headless Chromium over the DevTools protocol
// without npm packages, and a static server in this process (`.wasm` as application/wasm).
// Env CHROME: the browser binary (default: `chromium` on PATH). Env WASM_PAGES_BROWSER_ENV: JSON of the variables whose
// values the browser gets instead of this process's, a string or null (unset) (`WasmPages.browser_node`: undoing what a
// JLL's wrapper of Node added to its environment).
import { spawn, execSync } from 'node:child_process';
import { mkdtempSync, mkdirSync, writeFileSync, rmSync, readFile } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, extname, resolve } from 'node:path';
import http from 'node:http';

const TYPES = { '.html': 'text/html', '.mjs': 'text/javascript', '.js': 'text/javascript', '.wasm': 'application/wasm' };

function serve(root) {
  const server = http.createServer((req, res) => {
    const file = join(root, decodeURIComponent(req.url.split('?')[0]));
    readFile(file, (err, data) => {
      if (err) { res.writeHead(404); res.end(); return; }
      res.writeHead(200, { 'content-type': TYPES[extname(file)] ?? 'application/octet-stream', 'cache-control': 'no-store' });
      res.end(data);
    });
  });
  return new Promise(r => server.listen(0, '127.0.0.1', () => r(server)));
}

function rpc(ws) {
  let id = 0; const pending = new Map(); const handlers = [];
  ws.onmessage = ev => {
    const m = JSON.parse(ev.data);
    if (m.id !== undefined && pending.has(m.id)) {
      const { res, rej } = pending.get(m.id); pending.delete(m.id);
      (m.error ? rej(new Error(JSON.stringify(m.error) + ' ' + (m.message ?? ''))) : res(m.result));
    } else handlers.forEach(h => h(m));
  };
  return {
    send: (method, params = {}, extra = {}) => new Promise((res, rej) => {
      const i = ++id; pending.set(i, { res, rej }); ws.send(JSON.stringify({ id: i, method, params, ...extra }));
    }),
    on: h => handlers.push(h),
  };
}

// This process's environment as the browser's: with WASM_PAGES_BROWSER_ENV's values, without it.
function browserEnv() {
  const env = { ...process.env };
  delete env.WASM_PAGES_BROWSER_ENV;
  for (const [k, v] of Object.entries(JSON.parse(process.env.WASM_PAGES_BROWSER_ENV ?? '{}'))) {
    if (v === null) delete env[k]; else env[k] = v;
  }
  return env;
}

// The browser in a process group of its own, with its helpers (which may outlive it); its temporary files in `tmp`.
// `closed`: resolves when the process and the helpers sharing its output are gone. `kill(sig)`: kills the group.
function launch(bin, args, tmp, re) {
  const proc = spawn(bin, args, { stdio: ['ignore', 'pipe', 'pipe'], detached: true, env: { ...browserEnv(), TMPDIR: tmp } });
  const closed = new Promise(r => proc.once('close', r));
  const kill = sig => {
    if (proc.pid === undefined) return;   // (not started)
    try { process.kill(-proc.pid, sig); } catch (e) { if (e.code !== 'ESRCH') throw e; }
  };
  const ready = new Promise((res, rej) => {
    let buf = '';
    const onData = d => { buf += d; const m = buf.match(re); if (m) res(m[1]); };
    proc.stdout.on('data', onData); proc.stderr.on('data', onData);
    proc.once('exit', c => rej(new Error(`${bin} exited ${c}: ${buf.slice(-2000)}`)));
  });
  return { proc, closed, kill, ready };
}

// The sessions not closed yet: closed when the process ends otherwise, by a signal or an exit, so that no browser or
// profile outlives it.
const sessions = new Set();
const SIGNALS = ['SIGINT', 'SIGTERM', 'SIGHUP'];
async function onSignal(sig) {
  await Promise.allSettled([...sessions].map(s => s.close()));
  // (then the signal ends the process, as without this listener, unless another listener handles it)
  if (process.listenerCount(sig) === 0) process.kill(process.pid, sig);
}
// at an exit, nothing can be awaited
const onExit = () => sessions.forEach(s => s.closeNow());
function track(s) {
  if (sessions.size === 0) { SIGNALS.forEach(sig => process.on(sig, onSignal)); process.on('exit', onExit); }
  sessions.add(s);
}
function untrack(s) {
  if (!sessions.delete(s) || sessions.size > 0) return;
  SIGNALS.forEach(sig => process.off(sig, onSignal)); process.off('exit', onExit);
}

const sleep = ms => new Promise(r => setTimeout(r, ms));
// key descriptions for CDP: printable characters and named keys
const NAMED = { Backspace: 8, Enter: 13, Escape: 27 };
function keyInfo(k) {
  if (k in NAMED) return { key: k, code: k, windowsVirtualKeyCode: NAMED[k] };
  const up = k.toUpperCase();
  const code = /[a-z]/i.test(k) ? 'Key' + up : /[0-9]/.test(k) ? 'Digit' + k : k === ' ' ? 'Space' : '';
  return { key: k, code, text: k, unmodifiedText: k, windowsVirtualKeyCode: up.charCodeAt(0) };
}
const MODS = { Alt: 1, Control: 2, Meta: 4, Shift: 8 };

/**
 * Open index.html of the directory `root`, served from this process, or the page at `url`, in headless Chromium with a
 * viewport of the given size, and wait until the WasmPages page started or failed (`wasmPages.ready`, `.error`).
 * `args`: more command-line arguments of Chromium. Returns the session: evaluation, input, screenshots, the console
 * log. Its browser (all its processes) and its directory (profile, temporary files) are removed by `close()`, when
 * opening fails, and when the process ends without closing it (a signal, an exit).
 */
export async function openPage({ root, url, width = 1280, height = 800, timeout = 60000, args = [] }) {
  const dir = mkdtempSync(join(tmpdir(), 'wasm-pages-browser-'));
  const profile = join(dir, 'profile'), tmp = join(dir, 'tmp');
  mkdirSync(tmp);
  const logs = [];
  let server = null, proc = null, closed = null, kill = null, ws = null, closing = null, s;
  // closing the session, however it ends: the browser, then its directory
  const removeDir = () => rmSync(dir, { recursive: true, force: true, maxRetries: 5, retryDelay: 200 });
  const life = {
    close: () => closing ??= (async () => {
      try {
        ws?.close();
        proc?.kill();   // (the browser shuts down, then its helpers)
        await closed;
        kill?.('SIGKILL');   // (helpers that outlive it)
        server?.close();
        removeDir();
      } finally { untrack(life); }
    })(),
    // (at an exit, nothing can wait for the browser to shut down: its processes are killed at once, before its helpers
    // write to the profile on noticing that the browser is gone)
    closeNow() {
      try {
        kill?.('SIGKILL');
        removeDir();
      } finally { untrack(life); }
    },
  };
  track(life);
  try {
    if (url === undefined) {
      server = await serve(resolve(root));
      url = `http://127.0.0.1:${server.address().port}/index.html`;
    }
    const bin = process.env.CHROME ?? execSync('which chromium').toString().trim();
    // headless Chromium on Linux: WebGPU on a hardware adapter through the GPU's Vulkan, and WebGL with it
    const gpu = process.platform === 'linux' ? ['--use-angle=vulkan', '--enable-features=Vulkan'] : [];
    const l = launch(bin, ['--headless=new', ...gpu, '--enable-unsafe-webgpu',
      '--remote-debugging-port=0', `--user-data-dir=${profile}`, `--window-size=${width},${height}`, '--no-first-run',
      '--password-store=basic',   // a throwaway profile: not the desktop keyring, which a page load would wait for
      '--disable-background-timer-throttling', '--disable-renderer-backgrounding', ...args, 'about:blank'],
      tmp, /DevTools listening on (ws:\S+)/);
    ({ proc, closed, kill } = l);
    ws = new WebSocket(await l.ready); await new Promise(r => ws.onopen = r);
    const c = rpc(ws);
    let chooser = null;
    c.on(m => {
      if (m.method === 'Runtime.consoleAPICalled') logs.push(`[${m.params.type}] ` + m.params.args.map(a => a.value ?? a.description).join(' '));
      else if (m.method === 'Runtime.exceptionThrown') logs.push('[exception] ' + (m.params.exceptionDetails.exception?.description ?? m.params.exceptionDetails.text));
      else if (m.method === 'Page.fileChooserOpened') chooser = m.params;
    });
    const { targetId } = await c.send('Target.createTarget', { url: 'about:blank' });
    const { sessionId } = await c.send('Target.attachToTarget', { targetId, flatten: true });
    const t = (method, params) => c.send(method, params, { sessionId });
    await t('Runtime.enable'); await t('Page.enable'); await t('DOM.enable');
    await t('Emulation.setDeviceMetricsOverride', { width, height, deviceScaleFactor: 1, mobile: false });
    await t('Page.setInterceptFileChooserDialog', { enabled: true });
    let buttons = 0, mods = 0, mx = 0, my = 0;
    const mouse = (type, x, y, extra = {}) => t('Input.dispatchMouseEvent', { type, x, y, modifiers: mods, buttons, ...extra });
    s = {
      logs,
      async eval(expression) {
        const r = await t('Runtime.evaluate', { expression, returnByValue: true, awaitPromise: true });
        if (r.exceptionDetails) throw new Error('page: ' + (r.exceptionDetails.exception?.description ?? r.exceptionDetails.text));
        return r.result.value;
      },
      async move(x, y) { mx = x; my = y; await mouse('mouseMoved', x, y); },
      async down(button = 'left') { buttons |= button === 'left' ? 1 : button === 'right' ? 2 : 4; await mouse('mousePressed', mx, my, { button, clickCount: 1 }); },
      async up(button = 'left') { buttons &= ~(button === 'left' ? 1 : button === 'right' ? 2 : 4); await mouse('mouseReleased', mx, my, { button, clickCount: 1 }); },
      async modifier(name, down) {
        mods = down ? mods | MODS[name] : mods & ~MODS[name];
        await t('Input.dispatchKeyEvent', { type: down ? 'rawKeyDown' : 'keyUp', key: name, code: name + 'Left',
          windowsVirtualKeyCode: { Control: 17, Shift: 16, Alt: 18, Meta: 91 }[name], modifiers: mods });
      },
      async key(k) {
        const info = keyInfo(k);
        await t('Input.dispatchKeyEvent', { type: info.text ? 'keyDown' : 'rawKeyDown', modifiers: mods, ...info });
        await t('Input.dispatchKeyEvent', { type: 'keyUp', modifiers: mods, ...info, text: undefined, unmodifiedText: undefined });
      },
      async screenshot(path) {
        const { data } = await t('Page.captureScreenshot', { format: 'png' });
        writeFileSync(path, Buffer.from(data, 'base64'));
      },
      async chooseFile(path, wait = 10000) {
        const t0 = Date.now();
        while (!chooser && Date.now() - t0 < wait) await sleep(50);
        if (!chooser) throw new Error('no file chooser opened');
        const { backendNodeId } = chooser; chooser = null;
        await t('DOM.setFileInputFiles', { files: [resolve(path)], backendNodeId });
      },
      // `expr` evaluated until truthy; on a timeout, the error its last evaluation threw (if it threw) is reported
      async waitFor(expr, ms = timeout) {
        const t0 = Date.now();
        for (;;) {
          let v, error = null;
          try { v = await s.eval(expr); } catch (e) { error = e; }
          if (v) return v;
          if (Date.now() - t0 > ms)
            throw new Error(`timeout waiting for ${expr}` + (error ? `; its last evaluation threw: ${error.message}` : '') +
                            '\n' + logs.slice(-20).join('\n'));
          await sleep(100);
        }
      },
      // wait until the page has drawn `n` more frames
      frames(n = 2) {
        return s.eval(`new Promise(r => { let k = ${n}; const f = () => (--k > 0 ? requestAnimationFrame(f) : r(true)); requestAnimationFrame(f); })`);
      },
      close: life.close,
    };
    await t('Page.navigate', { url });
    await s.waitFor('window.wasmPages?.ready === true || window.wasmPages?.error != null');
  } catch (e) {
    await life.close(); throw e;
  }
  return s;
}
