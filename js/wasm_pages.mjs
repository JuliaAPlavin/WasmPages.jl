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

const describe = (err) => String(err);

function setStatus(text) {
  const el = globalThis.document?.getElementById('status');
  if (el) el.textContent = text;
}

// a failure: the page's first only (page.error, #status), and on the console
function report(what, err) {
  const page = globalThis.wasmPages;
  if (page) {
    if (page.error != null) return;
    page.error = `${what}: ${describe(err)}`;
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

async function open(name, { imports = () => ({}), onError = (what, err) => {} } = {}) {
  const url = new URL(`${name}.json`, import.meta.url);
  const response = await get(url);
  if (!response.ok) throw new Error(`${url}: ${response.status} ${response.statusText}`);
  const manifest = await response.json();
  if (manifest.jspi && typeof WebAssembly.Suspending !== 'function')
    throw new Error(`module ${name} needs WebAssembly JavaScript Promise Integration (WebAssembly.Suspending), which ` +
                    'this browser lacks: Chrome 137, Firefox 153, Safari 27 or later have it');
  const parts = await Promise.all(manifest.js.map((f) => import(new URL(f, url))));
  const libraries = await Promise.all(manifest.libraries.map(async (l) => ({ ...l, module: await import(new URL(l.file, url)) })));

  let failed = false;
  const ctx = {
    name, page: globalThis.wasmPages, host: null, C: null, exports: null, jspi: manifest.jspi,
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
          const f = raw[n] ?? ctx.C['_' + n] ?? page[n];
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
  return { ctx, parts };
}

/** Load module `name` (manifest next to this file). Resolves to ctx. */
export async function load(name, options = {}) {
  return (await open(name, options)).ctx;
}

/** The page: load `name`, run its driver (the one js part exporting `run`), status and test hooks. */
export async function start(name) {
  const page = globalThis.wasmPages = { ready: false, error: null, modules: {} };
  try {
    const { ctx, parts } = await open(name);
    const drivers = parts.filter((p) => typeof p.run === 'function');
    if (drivers.length !== 1) throw new Error(`module ${name} has ${drivers.length} JS parts exporting run, not one`);
    page.modules[name] = ctx;
    await drivers[0].run(ctx);
    if (page.error == null) {
      setStatus('');
      page.ready = true;
    }
  } catch (e) {
    report('Could not start', e);
  }
}
