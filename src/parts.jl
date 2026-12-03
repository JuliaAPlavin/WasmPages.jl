# The parts a module is assembled from, and their merging. Equal C libraries and JS parts/libraries merge into one.

"""
    JLLRecipe(jll::Module, patch)

Yggdrasil's recipe of the JLL `jll`, with `patch` (`-p1`) turning it into the form `build_recipe` runs.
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

A recipe directory with a `build_tarballs.jl` in the form `build_recipe` runs.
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

A C library of a module, built from `source` ([`JLLRecipe`](@ref) or [`OwnRecipe`](@ref)). `archives`: relative to the
install prefix; `ldflags`: Emscripten link flags; `libraries`: those whose `ccall`s go to it (`WasmCodegen.CLinkage`).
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

A JavaScript module with optional exports `cOptions(ctx)`, `imports(ctx)`, `run(ctx)` and, in a worker, `fail(what, err)`.
`import_libraries`: the import modules `imports(ctx)` gives; `c_functions`: the `"c"` imports it gives instead of the C
module; `suspending`: some imports are `WebAssembly.Suspending` (the module then needs JSPI).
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

Import module `name` given by `module[export_name](host)` of the JavaScript module `file`. `suspending` as in
[`JSPart`](@ref).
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

A piece of a [`WasmModule`](@ref); all fields optional. `config`: `WasmCodegen.Config` keywords but `c_linkage`.
`html_head`, `html_body`, `files` (output name => source path): of the main module only.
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

A Wasm module of a page, from its parts merged in order.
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

"The longest module name: its file names fit 255 bytes."
const MAX_NAME = 255 - maximum(ncodeunits, MODULE_SUFFIXES)
WasmModule(name::AbstractString, parts::Part...) = WasmModule(String(name), collect(Part, parts))

"The parts of `m` merged: vectors concatenated without repeats; scalar config values must agree."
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
