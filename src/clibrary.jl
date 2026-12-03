# C libraries built for wasm64, cached in a scratch space: from Yggdrasil's recipe of a JLL with a patch, or from a
# recipe of our own.

const YGGDRASIL_URL = "https://github.com/JuliaPackaging/Yggdrasil.git"

"Seconds after which a lock of a process that died holding it is broken (a live holder refreshes it)."
const LOCK_STALE_AGE = 60

"""
    recipe_source(jll::Module) -> (; commit::String, path::String)

The Yggdrasil commit and recipe directory a JLL was built from, read off its README's link
`https://github.com/JuliaPackaging/Yggdrasil/blob/<commit>/<path>/build_tarballs.jl`; no such link: error.
"""
function recipe_source(jll::Module)
    readme = joinpath(pkgdir(jll), "README.md")
    m = match(r"https://github\.com/JuliaPackaging/Yggdrasil/blob/([0-9a-f]{40})/([^\s)]+)/build_tarballs\.jl",
              read(readme, String))
    isnothing(m) && throw(ArgumentError("$jll: no link to its Yggdrasil recipe in $readme"))
    (; commit = String(m[1]), path = String(m[2]))
end

"""
    yggdrasil_recipe(commit, path) -> directory

Yggdrasil's recipe directory `path` at `commit`: a sparse partial clone of Yggdrasil per commit, in scratch space
`yggdrasil`, holding the recipe directories asked for.
"""
function yggdrasil_recipe(commit::AbstractString, path::AbstractString)
    root = joinpath(Scratch.@get_scratch!("yggdrasil"), commit)
    git = Git.git()
    pattern = "/$path/"
    mkpidlock(root * ".lock"; stale_age = LOCK_STALE_AGE) do
        if !isdir(root)
            tmp = root * ".tmp"
            rm(tmp; recursive = true, force = true)
            run(`$git clone -q --filter=blob:none --no-checkout --sparse $YGGDRASIL_URL $tmp`)
            run(`$git -C $tmp sparse-checkout set --no-cone $pattern`)
            run(`$git -C $tmp checkout -q --detach $commit`)
            mv(tmp, root)
        elseif !isdir(joinpath(root, path))
            run(`$git -C $root sparse-checkout add $pattern`)
        end
    end
    dir = joinpath(root, path)
    isfile(joinpath(dir, "build_tarballs.jl")) ||
        throw(ArgumentError("Yggdrasil at $commit has no recipe $path/build_tarballs.jl"))
    dir
end

"""
    with_recipe(f, lib::CLibrary)

`f(dir)` with the recipe directory of `lib`'s source: its own, or Yggdrasil's of its JLL with its patch applied (`git
apply -p1`, in a temporary copy).
"""
with_recipe(f, lib::CLibrary) = with_recipe(f, lib.source)
with_recipe(f, r::OwnRecipe) = f(r.dir)
with_recipe(f, r::JLLRecipe) = mktempdir() do tmp
    (; commit, path) = recipe_source(r.jll)
    dir = joinpath(tmp, basename(path))
    cp(yggdrasil_recipe(commit, path), dir)
    # (no repository around the copy: the patch's paths are the directory's)
    git = addenv(Git.git(), "GIT_CEILING_DIRECTORIES" => tmp)
    run(setenv(`$git apply -p1 --whitespace=nowarn $(r.patch)`, git.env; dir))
    f(dir)
end

"The SHA-256 of the files under `dir`: their paths and contents."
function tree_hash(dir::AbstractString)
    ctx = SHA.SHA256_CTX()
    for (root, _, files) in walkdir(dir), f in sort(files)
        path = joinpath(root, f)
        SHA.update!(ctx, codeunits(relpath(path, dir) * "\0"))
        SHA.update!(ctx, SHA.sha256(read(path)))
    end
    bytes2hex(SHA.digest!(ctx))
end

"The cache key of a library built from the recipe directory `dir` with this Emscripten and `build_recipe`."
cache_key(dir::AbstractString) =
    first(bytes2hex(SHA.sha256(join([tree_hash(dir), basename(Emscripten_jll.artifact_dir), RUNNER_VERSION], '\0'))), 16)

"""
    c_library_prefix(lib::CLibrary) -> String

Install prefix of `lib` built for wasm64 with Emscripten_jll: built on first use, then reused from scratch space
`c-libraries`, under `<name>-<key>` (`name` the recipe directory's), `key` = first 16 hex of SHA-256 of (tree hash of
the prepared recipe directory, `basename(Emscripten_jll.artifact_dir)`, `RUNNER_VERSION`). Prepared recipe directory:
Yggdrasil's of a [`JLLRecipe`](@ref) with its patch applied, or an [`OwnRecipe`](@ref)'s. Built into `<prefix>.tmp` then
renamed, under a lock on `<prefix>.lock`.
"""
c_library_prefix(lib::CLibrary) = with_recipe(lib) do dir
    prefix = joinpath(Scratch.@get_scratch!("c-libraries"), "$(basename(dir))-$(cache_key(dir))")
    mkpidlock(prefix * ".lock"; stale_age = LOCK_STALE_AGE) do
        isdir(prefix) && return
        tmp = prefix * ".tmp"
        rm(tmp; recursive = true, force = true)
        build_recipe(joinpath(dir, "build_tarballs.jl"), tmp)
        mv(tmp, prefix)
    end
    for a in lib.archives
        isfile(joinpath(prefix, a)) || error("C library $(basename(dir)) built into $prefix has no $a")
    end
    prefix
end
