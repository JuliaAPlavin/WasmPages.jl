# WasmPages.jl

Web pages of Julia programs compiled to WebAssembly by [WasmCodegen.jl](https://github.com/aplavin/WasmCodegen.jl):
their modules, the C libraries they call (built for wasm64 with Emscripten from Yggdrasil-format recipes), the
JavaScript that loads them, and `index.html`.

```julia
using WasmPages
WasmPages.build("dist", WasmModule("main", part_a, part_b), WasmModule("worker", part_c); title = "My app")
```

Tests: `julia --project=test test/runtests.jl` (browser tests need Chromium: env `CHROME`, else `chromium` on `PATH`).

On macOS, building C libraries needs bash and GNU tools: run Julia in `nix-shell` with this package's `shell.nix`.
