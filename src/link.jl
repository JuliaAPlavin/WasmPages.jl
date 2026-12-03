# The C module: the C libraries (archives) linked by Emscripten into one ES module (`<out>.mjs`) and its Wasm
# (`<out>.wasm`), whose exports are the C functions a module compiled by WasmCodegen with
# `Config(c_linkage = CLinkage(...))` imports.

"The functions `c` (a `WasmCodegen.Compilation`) imports of the C module (`CLinkage(import_module)`), sorted."
c_imports(c::WasmCodegen.Compilation; import_module::String = "c") =
    sort!(unique(f.imported[2] for f in c.cgm.mod.funcs if f.imported !== nothing && f.imported[1] == import_module))

"""
    link_c_module(out, inputs; exports, ldflags = String[], assertions = false) -> out

Link `inputs` (wasm64 archives and objects) into `<out>.mjs` (an ES module whose default export instantiates it, for
browsers, workers and Node) and `<out>.wasm`, exporting the C functions `exports` (and `malloc`, `free`). Settings:
`-O2`, a 1 MB C stack, memory growing up to 16 GB, then `ldflags`, which may change them (Emscripten's later setting
wins), and what the libraries need of Emscripten at link time (e.g. `-sUSE_GLFW=3`). WasmPages' loader instantiates
its Wasm (Emscripten's `instantiateWasm`), whose exports, unwrapped, are imports of the program's module.
"""
function link_c_module(out::AbstractString, inputs::Vector{String}; exports::Vector{String},
                       ldflags::Vector{String} = String[], assertions::Bool = false)
    funcs = join(("_" * f for f in sort!(unique([exports; "malloc"; "free"]))), ',')
    mkpath(dirname(abspath(out)))
    run(`$(empp()) -m64 -O2
         -sMODULARIZE=1 -sEXPORT_ES6=1 -sENVIRONMENT=web,worker,node
         -sALLOW_MEMORY_GROWTH=1 -sMAXIMUM_MEMORY=16GB -sSTACK_SIZE=1MB
         -sEXPORTED_FUNCTIONS=$funcs -sASSERTIONS=$(Int(assertions))
         $ldflags $inputs -o $out.mjs`)
    out
end
