# Yggdrasil-format recipes run as BinaryBuilder runs them, with Emscripten (wasm64) as the toolchain: a stand-in until
# BinaryBuilder has a WebAssembly platform.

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

Run the recipe `file` (a `build_tarballs.jl` without `using BinaryBuilder` and `build_tarballs`) for wasm64, installing
into the new directory `prefix`.
"""
function build_recipe(file::AbstractString, prefix::AbstractString)
    ispath(prefix) && throw(ArgumentError("prefix $prefix exists"))
    recipe = Module(:Recipe)
    Core.eval(recipe, :(const GitSource = $GitSource; const DirectorySource = $DirectorySource))
    Base.include(recipe, file)
    binding(name) = Base.invokelatest(getglobal, recipe, name)   # bindings of a newer world
    workspace = mktempdir(dirname(abspath(prefix)); prefix = "workspace-")
    try
        srcdir = mkpath(joinpath(workspace, "srcdir"))
        foreach(s -> fetch_source(s, srcdir, dirname(abspath(file))), binding(:sources))
        mkpath(prefix)
        # Git.jl's git: the system's would load Emscripten_jll's libraries
        git = withenv(() -> Git.git(), collect(emscripten_env_dict())...)
        env = env_dict(git)
        env["PATH"] = join([dirname(git.exec[1]), dirname(CMake_jll.cmake_path), env["PATH"]], ':')
        env["WORKSPACE"] = workspace
        env["prefix"] = abspath(prefix)
        env["nproc"] = string(Sys.CPU_THREADS)
        env["CMAKE_TARGET_TOOLCHAIN"] = Emscripten_jll.emscripten_cmake_toolchain
        env["SRC_NAME"] = binding(:name)
        run(setenv(`bash -euo pipefail -c $(HELPERS * binding(:script))`, env; dir = srcdir))
    finally
        rm(workspace; recursive = true)
    end
    prefix
end
