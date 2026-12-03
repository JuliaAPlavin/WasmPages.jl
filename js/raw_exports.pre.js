// With memory64, Module.wasmExports wraps emscripten's pointer-typed exports (malloc, free, stack helpers) in
// Number converters, which cannot be imports of another wasm module. Module.wasmRawExports keeps the unwrapped ones.
// Uses emscripten 6.0.9 loader internals.
if (!Module['instantiateWasm']) {
  Module['instantiateWasm'] = (imports, done) => {
    wasmBinaryFile ??= findWasmBinary();
    instantiateAsync(wasmBinary, wasmBinaryFile, imports).then(result => {
      Module['wasmRawExports'] = result.instance.exports;
      done(result.instance, result.module);
    }, abort);
    return {};
  };
}
