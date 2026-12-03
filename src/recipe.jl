# Recipes in Yggdrasil's format (`name`, `version`, `sources`, `script`), run as BinaryBuilder runs them, with
# Emscripten (wasm64) as the target toolchain. A stand-in until BinaryBuilder has a WebAssembly platform: the recipe
# files stay diffable against Yggdrasil's.

"A git repository at a commit, cloned into `srcdir` under its name, as BinaryBuilder's `GitSource`."
struct GitSource
    url::String
    hash::String
end

"A directory next to the recipe whose contents are copied into `srcdir`, as BinaryBuilder's `DirectorySource`."
struct DirectorySource
    path::String
end

fetch_source(s::GitSource, srcdir, _) = let dir = joinpath(srcdir, replace(basename(s.url), r"\.git$" => ""))
    run(`$(Git.git()) clone -q $(s.url) $dir`)
    run(`$(Git.git()) -C $dir checkout -q --detach $(s.hash)`)
end
fetch_source(s::DirectorySource, srcdir, recipe_dir) = let from = joinpath(recipe_dir, s.path)
    for f in readdir(from)
        cp(joinpath(from, f), joinpath(srcdir, f))
    end
end

# BinaryBuilder's script helpers that recipes call.
const HELPERS = raw"""
atomic_patch() {
    local p="${@: -1}"; set -- "${@:1:$#-1}"
    patch --dry-run --forward --batch "$@" -i "$p" >/dev/null && patch --forward --batch "$@" -i "$p"
}
install_license() {
    local f; for f in "$@"; do install -Dvm 644 "$f" "${prefix}/share/licenses/${SRC_NAME}/$(basename "$f")"; done
}
"""

"""
    build_recipe(file, prefix) -> prefix

Run the recipe `file` (Yggdrasil's `build_tarballs.jl` format, without `using BinaryBuilder` and `build_tarballs`)
for wasm64 with Emscripten: its sources are fetched into a fresh workspace and its `script` runs in bash with
BinaryBuilder's variables (`WORKSPACE`, `prefix`, `nproc`, `CMAKE_TARGET_TOOLCHAIN`, `SRC_NAME`). The products are
installed into `prefix`, which must not exist yet.
"""
function build_recipe(file::AbstractString, prefix::AbstractString)
    ispath(prefix) && throw(ArgumentError("prefix $prefix exists"))
    recipe = Module(:Recipe)
    Core.eval(recipe, :(const GitSource = $GitSource; const DirectorySource = $DirectorySource))
    Base.include(recipe, file)
    get(name) = Base.invokelatest(getglobal, recipe, name)   # bindings of a newer world
    workspace = mktempdir(dirname(abspath(prefix)); prefix = "workspace-")
    try
        srcdir = mkpath(joinpath(workspace, "srcdir"))
        foreach(s -> fetch_source(s, srcdir, dirname(abspath(file))), get(:sources))
        mkpath(prefix)
        # Emscripten's environment, with Git.jl's git (Git_jll, its libraries and CA roots) for the script's git: the
        # system's would load the libraries of Emscripten_jll's library path
        git = withenv(() -> Git.git(), collect(emscripten_env_dict())...)
        env = Dict(String(k) => String(v) for (k, v) in (split(s, '='; limit = 2) for s in git.env))
        env["PATH"] = join([dirname(git.exec[1]), dirname(CMake_jll.cmake_path), env["PATH"]], ':')
        env["WORKSPACE"] = workspace
        env["prefix"] = abspath(prefix)
        env["nproc"] = string(Sys.CPU_THREADS)
        env["CMAKE_TARGET_TOOLCHAIN"] = Emscripten_jll.emscripten_cmake_toolchain
        env["SRC_NAME"] = get(:name)
        run(setenv(`bash -euo pipefail -c $(HELPERS * get(:script))`, env; dir = srcdir))
    finally
        rm(workspace; recursive = true)
    end
    prefix
end
