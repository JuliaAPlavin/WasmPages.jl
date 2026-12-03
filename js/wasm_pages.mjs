// The loader of the modules WasmPages builds. A module `name` is described by its manifest `<name>.json` next to this
// file: its Wasm, its C module (Emscripten's ES module and its Wasm, or null), its JS parts (WasmPages' contract: optional exports
// `cOptions(ctx)`, `imports(ctx)`, `run(ctx)`) and its foreign import libraries, and whether it uses JavaScript
// Promise Integration. Loads in browsers, their workers and Node.
import { instantiate } from './julia.mjs';

// `url` fetched; in Node, whose fetch has no file: URLs, a file: URL read from the file system
async function get(url) {
  if (url.protocol !== 'file:' || !globalThis.process?.versions?.node) return fetch(url);
  const { readFile } = await import('node:fs/promises');
  return new Response(await readFile(url),
                      { headers: { 'content-type': url.pathname.endsWith('.wasm') ? 'application/wasm' : 'application/json' } });
}

function setStatus(text) {
  const el = globalThis.document?.getElementById('status');
  if (el) el.textContent = text;
}

// a failure: the page's first only (page.error, #status), and on the console
function report(what, err) {
  const page = globalThis.wasmPages;
  if (page) {
    if (page.error != null) return;
    page.error = `${what}: ${err}`;
    setStatus(page.error);
  }
  console.error(`${what}:`, err);
}

// imports `from` ({ [module]: { [name]: value } }) added to `into`; a name given twice is an error
function addImports(into, from) {
  for (const [module, funcs] of Object.entries(from)) {
    const m = (into[module] ??= {});
    for (const [name, f] of Object.entries(funcs)) {
      if (Object.hasOwn(m, name)) throw new Error(`import ${module}.${name} given twice`);
      m[name] = f;
    }
  }
}

// module `name`: its manifest, JS parts and libraries
async function fetchModule(name) {
  const url = new URL(`${name}.json`, import.meta.url);
  const response = await get(url);
  if (!response.ok) throw new Error(`${url}: ${response.status} ${response.statusText}`);
  const manifest = await response.json();
  if (manifest.jspi && typeof WebAssembly.Suspending !== 'function')
    throw new Error(`module ${name} needs WebAssembly JavaScript Promise Integration (WebAssembly.Suspending), which ` +
                    'this browser lacks: Chrome 137, Firefox 153, Safari 27 or later have it');
  const parts = await Promise.all(manifest.js.map((f) => import(new URL(f, url))));
  const libraries = await Promise.all(manifest.libraries.map(async (l) => ({ ...l, module: await import(new URL(l.file, url)) })));
  return { name, url, manifest, parts, libraries };
}

// the driver of a fetched module: its one JS part exporting `run`
function driverOf({ name, parts }) {
  const drivers = parts.filter((p) => typeof p.run === 'function');
  if (drivers.length !== 1) throw new Error(`module ${name} has ${drivers.length} JS parts exporting run, not one`);
  return drivers[0];
}

// a fetched module instantiated: its ctx
async function instantiateModule({ name, url, manifest, parts, libraries }, { imports = () => ({}), onError = (what, err) => {} } = {}) {
  let failed = false;
  const ctx = {
    name, page: globalThis.wasmPages, host: null, C: null, cExports: null, exports: null, jspi: manifest.jspi,
    fail(what, err) {
      if (failed) return;
      failed = true;
      onError(what, err);
      report(what, err);
    },
  };

  if (manifest.c !== null) {
    const { default: createC } = await import(new URL(manifest.c.js, url));
    // the C module's Wasm instantiated here (Emscripten's `instantiateWasm`), for its exports unwrapped: Emscripten wraps
    // those of memory64 (pointers as Numbers), which cannot be imports of another Wasm module then
    let instantiating;
    const instantiated = new Promise((resolve) => { instantiating = resolve; });
    const instantiateWasm = (imports, receive) => {
      const p = WebAssembly.instantiateStreaming(get(new URL(manifest.c.wasm, url)), imports);
      instantiating(p);
      p.then(({ instance, module }) => receive(instance, module), () => {});   // (a failure: rejects `instantiated`)
      return {};
    };
    const [C, { instance: cInstance }] = await Promise.all([
      createC({
        ...Object.assign({}, ...parts.map((p) => p.cOptions?.(ctx))),
        print: (s) => console.log(s), printErr: (s) => console.error(s), onAbort: (e) => ctx.fail('Stopped', e),
        instantiateWasm,
      }),
      instantiated,
    ]);
    ctx.C = C;
    ctx.cExports = cInstance.exports;
  }
  const module = await WebAssembly.compileStreaming(get(new URL(manifest.wasm, url)));
  const { instance } = await instantiate(module, {
    imports: (host) => {
      ctx.host = host;
      const given = {};
      for (const p of parts) addImports(given, p.imports?.(ctx) ?? {});
      for (const l of libraries) addImports(given, { [l.name]: l.module[l.export](host) });
      addImports(given, imports(host));
      // "c": the C module's Wasm export, else Emscripten's JavaScript function, else the page's
      const page = given.c ?? {};
      if (ctx.C) {
        const raw = ctx.cExports;
        given.c = { memory: raw.memory };
        for (const { module: m, name: n } of WebAssembly.Module.imports(module)) {
          if (m !== 'c' || n === 'memory') continue;
          const c = raw[n] ?? ctx.C['_' + n];
          if (c !== undefined && page[n] !== undefined) throw new Error(`import c.${n}: both the C module's and a page function`);
          const f = c ?? page[n];
          if (f !== undefined) given.c[n] = f;
        }
      }
      const missing = WebAssembly.Module.imports(module).filter(({ module: m, name: n }) =>
        m !== 'julia' && m !== 'wasi_snapshot_preview1' && !(Object.hasOwn(given, m) && Object.hasOwn(given[m], n)));
      if (missing.length) throw new Error('missing imports: ' + missing.map(({ module: m, name: n }) => `${m}.${n}`).join(' '));
      return given;
    },
  });
  ctx.exports = !ctx.jspi ? instance.exports : Object.fromEntries(Object.entries(instance.exports).map(([k, v]) =>
    [k, typeof v === 'function' ? WebAssembly.promising(v) : v]));
  return ctx;
}

/** Load module `name` (manifest next to this file). Resolves to ctx. */
export async function load(name, options = {}) {
  return instantiateModule(await fetchModule(name), options);
}

/** The page: load `name`, run its driver (the one js part exporting `run`), status and test hooks. */
export async function start(name) {
  const page = globalThis.wasmPages = { ready: false, error: null, modules: {} };
  try {
    const m = await fetchModule(name);
    const driver = driverOf(m);
    const ctx = await instantiateModule(m);
    page.modules[name] = ctx;
    await driver.run(ctx);
    if (page.error == null) {
      setStatus('');
      page.ready = true;
    }
  } catch (e) {
    report('Could not start', e);
  }
}

/**
 * A Web Worker of module `self.name` (`wasm_pages_worker.mjs`, a worker script of every page): load it and run its
 * driver (the one JS part exporting `run`). The worker's messages are kept until then and dispatched again right after
 * `run(ctx)` began, so that the driver gets them all, in order, if it listens before its first `await`. Failures
 * outside `run`, loading the module (`'Could not load'`) or the module's own (`ctx.fail`), go to the driver's
 * `fail(what, err)`; other failures, and all where the driver has no `fail`, are the worker's uncaught errors (its error
 * event).
 */
export async function startWorker() {
  const kept = [];
  const keep = (e) => kept.push(e);
  addEventListener('message', keep);
  try {
    const m = await fetchModule(self.name);
    const driver = driverOf(m);
    const fail = (what, err) => (typeof driver.fail === 'function' ? driver.fail(what, err) : reportError(err));
    let ctx;
    try {
      ctx = await instantiateModule(m, { onError: fail });
    } catch (e) {
      fail('Could not load', e);
      return;
    }
    const running = driver.run(ctx);
    removeEventListener('message', keep);
    for (const e of kept) dispatchEvent(new MessageEvent('message', { data: e.data, ports: [...e.ports] }));
    await running;
  } catch (e) {
    reportError(e);
  }
}
