# The parts a module is assembled from, and their merging. C libraries, JS parts and JS libraries are equal when their
# fields are: made separately for one module (e.g. by two calls of a package's function), they are merged once.

"""
    JLLRecipe(jll::Module, patch)

Yggdrasil's recipe directory the JLL package `jll` was built from ([`recipe_source`](@ref)), with `patch` (a unified
diff, `-p1`, of that directory) applied, which turns its `build_tarballs.jl` into the form `build_recipe` runs (no
`using BinaryBuilder`, platforms, products, dependencies, `build_tarballs` call) and may add files such as
`bundled/patches/*.patch`.
"""
struct JLLRecipe
    jll::Module
    patch::String

    function JLLRecipe(jll::Module, patch::AbstractString)
        isfile(patch) || throw(ArgumentError("JLLRecipe: no patch file $patch"))
        new(jll, abspath(patch))
    end
end

"""
    OwnRecipe(dir)

A recipe directory of one's own, holding a `build_tarballs.jl` in the form `build_recipe` runs.
"""
struct OwnRecipe
    dir::String

    function OwnRecipe(dir::AbstractString)
        file = joinpath(abspath(dir), "build_tarballs.jl")
        isfile(file) || throw(ArgumentError("OwnRecipe: no build_tarballs.jl in $dir"))
        new(dirname(file))
    end
end

"""
    CLibrary(; source, archives, ldflags = [], libraries)

A C library linked into a module's C module, built for wasm64 by [`c_library_prefix`](@ref) from `source`, a
[`JLLRecipe`](@ref) or an [`OwnRecipe`](@ref). `archives`: the static libraries linked, relative to the install prefix
(`"lib/libfoo.a"`); `ldflags`: what they need of Emscripten at link time (`-sUSE_GLFW=3`), also settings of the C
module that change `link_c_module`'s (`-sSTACK_SIZE=4MB`); `libraries`: the identities of the libraries whose `ccall`s
go to the C module (as in `WasmCodegen.CLinkage(libraries)`).
"""
Base.@kwdef struct CLibrary
    source::Union{JLLRecipe,OwnRecipe}
    archives::Vector{String}
    ldflags::Vector{String} = String[]
    libraries::Vector{Union{String,Symbol,LazyLibrary}}

    function CLibrary(source, archives, ldflags, libraries)
        isempty(archives) && throw(ArgumentError("CLibrary: no archives"))
        any(isabspath, archives) && throw(ArgumentError("CLibrary: archives are relative to the prefix: $archives"))
        isempty(libraries) && throw(ArgumentError("CLibrary: no libraries"))
        new(source, archives, ldflags, libraries)
    end
end
@struct_hash_equal CLibrary

"""
    JSPart(; file, import_libraries = [], c_functions = [], suspending = false)

A JavaScript module written to WasmPages' contract (optional exports `cOptions(ctx)`, `imports(ctx)`, `run(ctx)`,
and of the driver of a Web Worker's module `fail(what, err)`).
`import_libraries`: the import modules its `imports(ctx)` gives (added to `Config(import_libraries)`);
`c_functions`: the functions it gives to `"c"` as page functions (left out of the C module's exports); `suspending`:
some of its imports are `WebAssembly.Suspending`, which makes the module a JavaScript Promise Integration one (its
exports return promises).
"""
Base.@kwdef struct JSPart
    file::String
    import_libraries::Vector{String} = String[]
    c_functions::Vector{String} = String[]
    suspending::Bool = false

    function JSPart(file, import_libraries, c_functions, suspending)
        isfile(file) || throw(ArgumentError("JSPart: no file $file"))
        new(abspath(file), import_libraries, c_functions, suspending)
    end
end
@struct_hash_equal JSPart

"""
    JSLibrary(; name, file, export_name, suspending = false)

An import library not written to WasmPages' contract: the loader sets the imports `name` to
`module[export_name](host)` of the JavaScript module `file`. `suspending`: it has suspending imports, which makes the
module a JavaScript Promise Integration one (its exports return promises).
"""
Base.@kwdef struct JSLibrary
    name::String
    file::String
    export_name::String
    suspending::Bool = false

    function JSLibrary(name, file, export_name, suspending)
        isempty(name) && throw(ArgumentError("JSLibrary: an empty name"))
        isempty(export_name) && throw(ArgumentError("JSLibrary: an empty export_name"))
        isfile(file) || throw(ArgumentError("JSLibrary: no file $file"))
        new(name, abspath(file), export_name, suspending)
    end
end
@struct_hash_equal JSLibrary

"""
    Part(; entries, config, c_libraries, js, js_libraries, html_head, html_body, files)

A piece of a [`WasmModule`](@ref), all fields optional: entry points (`WasmCodegen.Entry`s), `config` (keyword
arguments of `WasmCodegen.Config` but `c_linkage`, which comes from the C libraries), C libraries ([`CLibrary`](@ref)),
JavaScript parts ([`JSPart`](@ref)) and foreign import libraries ([`JSLibrary`](@ref)), and, of a page's main module
only, HTML for the page's head and body and `files` (output name => source path) copied next to it.
"""
Base.@kwdef struct Part
    entries::Vector{WasmCodegen.Entry} = WasmCodegen.Entry[]
    config::NamedTuple = (;)
    c_libraries::Vector{CLibrary} = CLibrary[]
    js::Vector{JSPart} = JSPart[]
    js_libraries::Vector{JSLibrary} = JSLibrary[]
    html_head::String = ""
    html_body::String = ""
    files::Vector{Pair{String,String}} = Pair{String,String}[]

    function Part(entries, config, c_libraries, js, js_libraries, html_head, html_body, files)
        haskey(config, :c_linkage) &&
            throw(ArgumentError("Part: config.c_linkage is derived from the parts' c_libraries"))
        for k in keys(config)
            hasfield(WasmCodegen.Config, k) || throw(ArgumentError("Part: config.$k is no field of WasmCodegen.Config"))
        end
        WasmCodegen.Config(; config...)   # the values' types
        for (name, source) in files
            name == basename(name) && !isempty(name) ||
                throw(ArgumentError("Part: output file name $(repr(name)) is not a plain file name"))
            isfile(source) || throw(ArgumentError("Part: no file $source"))
        end
        new(entries, config, c_libraries, js, js_libraries, html_head, html_body,
            [name => abspath(source) for (name, source) in files])
    end
end

"""
    WasmModule(name::AbstractString, parts::Part...)

A Wasm module of a page: entry points and their configuration, the C libraries linked into its one C module, and the
JavaScript that supplies its imports. Output files: `<name>.wasm`, `<name>.json` (manifest), and with C libraries
`<name>.c.mjs`/`<name>.c.wasm`; so `name` is at most [`MAX_NAME`](@ref) bytes.
"""
struct WasmModule
    name::String
    parts::Vector{Part}

    function WasmModule(name, parts)
        occursin(r"^[A-Za-z0-9_][A-Za-z0-9_.-]*$", name) ||
            throw(ArgumentError("WasmModule: name $(repr(name)) is not a file name of letters, digits, `_`, `.`, `-`"))
        ncodeunits(name) <= MAX_NAME ||
            throw(ArgumentError("WasmModule: name $(repr(name)) is longer than $MAX_NAME bytes"))
        new(name, parts)
    end
end

"The longest name of a module: its files' names, with the longest suffix (`.c.wasm`), fit 255 bytes."
const MAX_NAME = 255 - maximum(ncodeunits, MODULE_SUFFIXES)
WasmModule(name::AbstractString, parts::Part...) = WasmModule(String(name), collect(Part, parts))

"""
    merge_parts(m::WasmModule)

The parts of `m` merged, in order: entries, config (`WasmCodegen.Config` keyword arguments, without `c_linkage`), C
libraries, JS parts and libraries (repeats removed), HTML and files. Vector-valued config fields are concatenated
without repeats, with `import_libraries` also those of the JS parts and libraries; scalar ones must agree.
"""
function merge_parts(m::WasmModule)
    entries = mapreduce(p -> p.entries, vcat, m.parts; init = WasmCodegen.Entry[])
    for name in unique(e.name for e in entries)
        count(e -> e.name == name, entries) > 1 &&
            throw(ArgumentError("module $(m.name): two entry points are exported as $(repr(name))"))
    end
    js = unique(mapreduce(p -> p.js, vcat, m.parts; init = JSPart[]))
    js_libraries = unique(mapreduce(p -> p.js_libraries, vcat, m.parts; init = JSLibrary[]))
    for name in unique(l.name for l in js_libraries)
        count(l -> l.name == name, js_libraries) > 1 &&
            throw(ArgumentError("module $(m.name): two JS libraries are named $(repr(name))"))
    end
    configs = [map(p -> p.config, m.parts);
               (; import_libraries = [mapreduce(j -> j.import_libraries, vcat, js; init = String[]);
                                      [l.name for l in js_libraries]])]
    (; entries, config = merge_configs(m.name, configs),
       c_libraries = unique(mapreduce(p -> p.c_libraries, vcat, m.parts; init = CLibrary[])),
       js, js_libraries,
       html_head = join(p.html_head for p in m.parts), html_body = join(p.html_body for p in m.parts),
       files = mapreduce(p -> p.files, vcat, m.parts; init = Pair{String,String}[]))
end

function merge_configs(name::String, configs)
    ks = unique(Iterators.flatten(keys.(configs)))
    NamedTuple(map(ks) do k
        values = [c[k] for c in configs if haskey(c, k)]
        k => if fieldtype(WasmCodegen.Config, k) <: AbstractVector
            merged = unique(reduce(vcat, values))
            k === :patch_bindings && for b in unique(first.(merged))
                count(p -> first(p) == b, merged) > 1 &&
                    throw(ArgumentError("module $name: patch_bindings give $b different values"))
            end
            merged
        else
            all(v -> v === first(values), values) ||
                throw(ArgumentError("module $name: parts give config.$k different values: $(join(unique(repr.(values)), ", "))"))
            first(values)
        end
    end)
end
