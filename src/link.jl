# The C module: the C libraries (archives, objects) linked by Emscripten into one ES module (`<out>.mjs`) and its
# Wasm (`<out>.wasm`), whose exports are the C functions a program compiled by WasmCodegen with
# `Config(c_linkage = CLinkage(...))` imports.

"The JavaScript that keeps the module's exports unwrapped (`js/raw_exports.pre.js`)."
const RAW_EXPORTS_JS = normpath(joinpath(@__DIR__, "..", "js", "raw_exports.pre.js"))

"""
    compile_c(src, obj; flags = ["-O2", "-DNDEBUG"]) -> obj

Compile the C file `src` for wasm64 into the object `obj`.
"""
function compile_c(src::AbstractString, obj::AbstractString; flags::Vector{String} = ["-O2", "-DNDEBUG"])
    run(`$(Emscripten_jll.emcc()) -c -m64 $flags $src -o $obj`)
    obj
end

"The functions `c` (a `WasmCodegen.Compilation`) imports of the C module (`CLinkage(import_module)`), sorted."
c_imports(c::WasmCodegen.Compilation; import_module::String = "c") =
    sort!(unique(f.imported[2] for f in c.cgm.mod.funcs if f.imported !== nothing && f.imported[1] == import_module))

"""
    link_c_module(out, inputs; exports, ldflags = String[], assertions = false,
                  stack_size = "1MB", maximum_memory = "16GB") -> out

Link `inputs` (wasm64 archives and objects) into `<out>.mjs` (an ES module whose default export instantiates it, for
browsers and Node) and `<out>.wasm`, exporting the C functions `exports` (and `malloc`, `free`). `ldflags`: what the
libraries need of Emscripten at link time (e.g. `-sUSE_GLFW=3`). Its exports are given unwrapped as
`Module.wasmRawExports`, the imports of the program's module.
"""
function link_c_module(out::AbstractString, inputs::Vector{String}; exports::Vector{String},
                       ldflags::Vector{String} = String[], assertions::Bool = false,
                       stack_size::String = "1MB", maximum_memory::String = "16GB")
    funcs = join(("_" * f for f in sort!(unique([exports; "malloc"; "free"]))), ',')
    mkpath(dirname(abspath(out)))
    run(`$(Emscripten_jll.empp()) -m64 -O2
         -sMODULARIZE=1 -sEXPORT_ES6=1 -sENVIRONMENT=web,node
         -sALLOW_MEMORY_GROWTH=1 -sMAXIMUM_MEMORY=$maximum_memory -sSTACK_SIZE=$stack_size
         -sEXPORTED_FUNCTIONS=$funcs
         -sEXPORTED_RUNTIME_METHODS=wasmExports,wasmMemory,stackSave,stackRestore,stackAlloc
         --pre-js $RAW_EXPORTS_JS -sASSERTIONS=$(Int(assertions))
         $ldflags $inputs -o $out.mjs`)
    out
end
