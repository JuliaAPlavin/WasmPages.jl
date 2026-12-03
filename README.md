# WasmPages.jl

Build static web pages from Julia programs compiled to WebAssembly by
[WasmCodegen.jl](https://github.com/aplavin/WasmCodegen.jl).

A page is made of `WasmModule`s: the main one, plus any Web Workers. Each module is assembled from `Part`s, which
packages can provide and users can combine. A part can hold Julia entry points, C libraries that the Julia code
`ccall`s, JavaScript, and HTML. `build` compiles the modules and links their C libraries with Emscripten. It writes a
directory that is ready to serve: the Wasm files, the JavaScript that loads and connects them, and `index.html`.

```julia
using WasmPages
using WasmPages.WasmCodegen: Entry

main = WasmModule("main", Part(entries = [Entry(f, (Int,))], js = [JSPart(file = "driver.mjs")]))
WasmPages.build("dist", main; title = "My app")
```

`driver.mjs` exports `run(ctx)`, which starts the page; `ctx.exports` holds the compiled Julia functions.

**Status:** experimental. Much of the package is a stopgap for tooling that does not exist upstream yet, mostly
building C libraries for WebAssembly. It will shrink as upstream support arrives.

## Development

Tests: `julia --project=test test/runtests.jl`. Browser tests need Chromium: set `CHROME` for its path.

On macOS, building C libraries needs bash and GNU tools: run Julia inside `nix-shell` with this package's `shell.nix`.
