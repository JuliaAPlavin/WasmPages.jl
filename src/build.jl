# A page's directory: its modules, their C modules and manifests, the JavaScript and index.html.

"The file `build` writes into its output directory: the directory is its own, replaced whole by the next build."
const MARKER = ".wasm-pages-build"

"""
    build(out, main::WasmModule, others::WasmModule...; title, assertions = false) -> out

Compile every module (`WasmCodegen.compile` with merged entries and `Config(; config..., c_linkage)`, where
`c_linkage = CLinkage(libraries = union of the c_libraries' identities)`, or `nothing` without C libraries), build or
reuse its C libraries ([`c_library_prefix`](@ref)) and link its C module (exports: the module's `"c"` imports minus the
JS parts' `c_functions`; ldflags: union), and make `out` a directory (flat) of: every module's files, `julia.mjs`
(`WasmCodegen.JS_HOST`), `wasm_pages.mjs`, `wasm_pages_worker.mjs` (the script of Web Workers running a
module of the page), each JS file by basename, the main module's `files`, `index.html`
(titled `title`) starting `main`, and the marker `$MARKER`. `assertions`: Emscripten's `-sASSERTIONS=1` in the C
modules.

`out` is the build's own: it replaces the whole directory, so no file of an earlier build stays. `out` must not exist,
be empty or have the marker (an earlier build's output); else, and for any other invalid argument, an `ArgumentError`
before compiling. The page is built in a new directory next to `out`, which replaces `out` once complete: a failed build
leaves `out` as it was.
"""
function build(out::AbstractString, main::WasmModule, others::WasmModule...; title::AbstractString,
               assertions::Bool = false)
    modules = [main; others...]
    allunique(m.name for m in modules) || throw(ArgumentError("two modules have one name: $(map(m -> m.name, modules))"))
    merged = map(merge_parts, modules)
    for (m, p) in zip(others, merged[2:end])
        isempty(p.html_head) && isempty(p.html_body) && isempty(p.files) ||
            throw(ArgumentError("module $(m.name): HTML and files are the main module's only"))
    end
    for (m, p) in zip(modules, merged)
        isempty(p.c_libraries) && any(j -> !isempty(j.c_functions), p.js) &&
            throw(ArgumentError("module $(m.name): JS parts give c_functions, but it has no C libraries"))
    end
    js_files = unique([[j.file for p in merged for j in p.js]; [l.file for p in merged for l in p.js_libraries]])
    outputs = [[MARKER, "index.html", "julia.mjs", "wasm_pages.mjs", "wasm_pages_worker.mjs"];
               [f for (m, p) in zip(modules, merged) for f in module_files(m.name, p)];
               basename.(js_files); first.(merged[1].files)]
    for name in unique(outputs)
        count(==(name), outputs) > 1 && throw(ArgumentError("two output files are named $name"))
    end
    check_output(out)

    target = dirname(joinpath(normpath(abspath(out)), ""))   # without a trailing separator
    mkpath(dirname(target))
    # (of the default permissions, unlike `mktempdir`'s)
    dir = mkdir(tempname(dirname(target); cleanup = false))
    try
        write(joinpath(dir, MARKER), "The output of WasmPages.build, which replaces this directory whole.\n")
        for (m, p) in zip(modules, merged)
            build_module(dir, m.name, p; assertions)
        end
        cp(WasmCodegen.JS_HOST, joinpath(dir, "julia.mjs"))
        for f in ("wasm_pages.mjs", "wasm_pages_worker.mjs")
            cp(joinpath(JS_DIR, f), joinpath(dir, f))
        end
        for f in js_files
            cp(f, joinpath(dir, basename(f)))
        end
        for (name, source) in merged[1].files
            cp(source, joinpath(dir, name))
        end
        write(joinpath(dir, "index.html"),
              replace(read(joinpath(JS_DIR, "index.html"), String),
                      "{{title}}" => escape_html(title), "{{head}}" => merged[1].html_head,
                      "{{body}}" => merged[1].html_body, "{{main}}" => main.name))
    catch
        rm(dir; recursive = true)
        rethrow()
    end
    ispath(target) && rm(target; recursive = true)
    mv(dir, target)
    out
end

"`out` may be replaced by `build`: it does not exist, or is a directory that is empty or has the `MARKER`."
function check_output(out::AbstractString)
    ispath(out) || return
    isdir(out) || throw(ArgumentError("build: the output $out is not a directory"))
    isempty(readdir(out)) || isfile(joinpath(out, MARKER)) ||
        throw(ArgumentError(string("build: the output directory $out has files but no $MARKER (it is not the output ",
                                   "of a build): not replaced")))
    nothing
end

module_files(name, p) = [name * suffix for suffix in (isempty(p.c_libraries) ? MODULE_SUFFIXES[1:2] : MODULE_SUFFIXES)]

escape_html(s) = replace(s, '&' => "&amp;", '<' => "&lt;", '>' => "&gt;", '"' => "&quot;", '\'' => "&#39;")

"Compile the module `name` of merged parts `p`, link its C module, write its manifest."
function build_module(out, name, p; assertions)
    c_linkage = isempty(p.c_libraries) ? nothing :
        WasmCodegen.CLinkage(; libraries = unique(mapreduce(l -> l.libraries, vcat, p.c_libraries)))
    c = WasmCodegen.compile(p.entries; config = WasmCodegen.Config(; p.config..., c_linkage))
    write(joinpath(out, "$name.wasm"), c.bytes)
    if !isnothing(c_linkage)
        page_functions = mapreduce(j -> j.c_functions, vcat, p.js; init = String[])
        link_c_module(joinpath(out, "$name.c"),
                      [joinpath(c_library_prefix(l), a) for l in p.c_libraries for a in l.archives];
                      exports = setdiff(c_imports(c), page_functions),
                      ldflags = unique(mapreduce(l -> l.ldflags, vcat, p.c_libraries)), assertions)
    end
    manifest = (; wasm = "$name.wasm", c = isnothing(c_linkage) ? nothing : (; js = "$name.c.mjs", wasm = "$name.c.wasm"),
                js = [basename(j.file) for j in p.js],
                libraries = [NamedTuple{(:name, :file, :export)}((l.name, basename(l.file), l.export_name))
                             for l in p.js_libraries],
                jspi = any(l -> l.suspending, p.js_libraries) || any(j -> j.suspending, p.js))
    write(joinpath(out, "$name.json"), JSON.json(manifest))
end
