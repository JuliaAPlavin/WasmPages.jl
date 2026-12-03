# The C module: a module's C libraries linked by Emscripten into one ES module and its Wasm.

"The `\"c\"` imports of `c` (a `WasmCodegen.Compilation`), sorted."
c_imports(c::WasmCodegen.Compilation) =
    sort!(unique(f.imported[2] for f in c.cgm.mod.funcs if f.imported !== nothing && f.imported[1] == "c"))

"""
    link_c_module(out, inputs; exports, ldflags = String[], assertions = false) -> out

Link `inputs` (wasm64 archives) into `<out>.mjs` and `<out>.wasm`, exporting `exports`, `malloc`, `free`. `ldflags`
come after the defaults, so may override them.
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
