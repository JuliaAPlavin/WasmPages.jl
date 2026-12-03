"Web pages of Julia programs compiled to WebAssembly with WasmCodegen.jl."
module WasmPages

import CMake_jll
import Emscripten_jll
import Git
import JSON
import NetworkOptions
import SHA
import Scratch
import WasmCodegen
using StructEquality: @struct_hash_equal
using FileWatching.Pidfile: mkpidlock
using Base.Libc.Libdl: LazyLibrary

export WasmModule, Part, CLibrary, JLLRecipe, OwnRecipe, JSPart, JSLibrary

"The package's JavaScript directory."
const JS_DIR = normpath(joinpath(@__DIR__, "..", "js"))

"Headless-Chromium harness for browser tests (`js/test/browser.mjs`)."
const BROWSER_HARNESS = joinpath(JS_DIR, "test", "browser.mjs")

"""
    browser_node(node::Cmd) -> Cmd

`node` (a JLL's wrapper, e.g. `NodeJS_24_jll.node()`) to run [`BROWSER_HARNESS`](@ref) with: the browser gets this
process's environment, without what the wrapper changed (library path, `PATH`).
"""
function browser_node(node::Cmd)
    env = isnothing(node.env) ? Dict(ENV) : env_dict(node)
    original = Dict(k => get(ENV, k, nothing) for k in union(keys(env), keys(ENV))
                    if get(env, k, nothing) != get(ENV, k, nothing))
    addenv(node, "WASM_PAGES_BROWSER_ENV" => JSON.json(original))
end

"The suffixes of a module's output files: its Wasm and manifest, then its C module's."
const MODULE_SUFFIXES = (".wasm", ".json", ".c.mjs", ".c.wasm")

"Bumped whenever `build_recipe`'s environment or helpers change (invalidates the C library cache)."
const RUNNER_VERSION = 1

include("emscripten.jl")
include("recipe.jl")
include("parts.jl")
include("clibrary.jl")
include("link.jl")
include("build.jl")

end
