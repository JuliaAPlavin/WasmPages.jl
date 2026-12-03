# WasmPages.jl

Web pages of Julia programs compiled to WebAssembly by [WasmCodegen.jl](https://github.com/aplavin/WasmCodegen.jl):
a page's modules (the page's own and its workers'), assembled from typed parts; the C libraries they call, built for
wasm64 with Emscripten from Yggdrasil-format recipes and linked into one C module per module; the JavaScript that loads
them; `index.html`. Deploying the result is left to the app.

```julia
using WasmPages
WasmPages.build("dist", WasmModule("main", part_a, part_b), WasmModule("worker", part_c); title = "My app")
```

- `build(out, ...)` owns `out`: it replaces the whole directory, so no file of an earlier build stays. It writes the
  marker `.wasm-pages-build` there and refuses (before compiling) a directory with files but no marker. The page is
  built next to `out` and replaces it once complete: a failed build leaves `out` as it was.
- `Part(; entries, config, c_libraries, js, js_libraries, html_head, html_body, files)`: a piece of a module.
  Parts of one module merge in order (entries concatenated; `WasmCodegen.Config` keyword arguments: vectors
  concatenated without repeats, scalars must agree; `c_linkage` comes from the C libraries).
- `CLibrary(; source, archives, ldflags, libraries)`: `source` a `JLLRecipe(jll, patch)`, Yggdrasil's recipe of a JLL
  (the commit its README records) with a patch turning it into a runnable wasm64 recipe, or an `OwnRecipe(dir)`, a
  recipe directory of one's own. Built on first use with Emscripten_jll, cached in a scratch space
  (`WasmPages.c_library_prefix`). `ldflags` may also change the C module's settings (`-O2`, `-sSTACK_SIZE=1MB`,
  `-sMAXIMUM_MEMORY=16GB`): Emscripten's later setting wins.
- `JSPart(; file, import_libraries, c_functions, suspending)`: JavaScript written to WasmPages' contract (optional
  exports `cOptions(ctx)`, `imports(ctx)`, `run(ctx)`, and of a worker's driver `fail(what, err)`); `JSLibrary(; name, file, export_name, suspending)`: an import
  library written to another contract. `suspending`: some of its imports are `WebAssembly.Suspending`, which makes the
  module a JavaScript Promise Integration (JSPI) one: its exports return promises, and loading it in a browser without
  JSPI (before Chrome 137, Firefox 153, Safari 27) fails with an error saying so.
- `js/wasm_pages.mjs`: `load(name, { imports, onError })` (in browsers, their workers and Node), `start(name)` (the
  page: `index.html` starts its main module) and `startWorker()` (a Web Worker of a module of the page: `new
  Worker(new URL('wasm_pages_worker.mjs', import.meta.url), { type: 'module', name })` loads module `name` and runs its
  driver, which gets every message sent to the worker if it listens before its first `await`; failures outside its
  `run` go to its `fail(what, err)`, else are the worker's errors). A
  `"c"` import is the C module's Wasm export, else Emscripten's JavaScript function of that name, else the page's.
  A loaded module's `ctx`: `exports` (the module's), `C` (Emscripten's module object of its C module), `cExports` (the
  C module's Wasm exports, unwrapped: `memory`, `malloc`, `free`, the C functions), `host` (WasmCodegen's), `page`.
- `WasmPages.BROWSER_HARNESS`: headless Chromium over the DevTools protocol with a static server, for browser tests
  (env `CHROME`, default `chromium` on `PATH`). Run it with `WasmPages.browser_node(NodeJS_24_jll.node())`: the browser
  then gets the environment without what the JLL's wrapper changed (its libraries' path, its `PATH`).

## Building C libraries on macOS

Recipes are written for BinaryBuilder's Linux build environment: bash and GNU tools. Linux has them; on macOS, run
Julia in `nix-shell` with this package's `shell.nix`, which provides them.

## Dependencies

WasmCodegen comes from GitHub (`[sources]`, branch `c-libraries`). Emscripten_jll is not registered yet: its
`[sources]` entry is the path of a development checkout next to this one (`../Emscripten_jll`), the one non-portable
source until it is registered; a project adding WasmPages by URL gives its own `[sources]` entry for Emscripten_jll.

## Tests

`julia --project=test test/runtests.jl`; the browser tests need Chromium (env `CHROME` or `chromium` on `PATH`).
