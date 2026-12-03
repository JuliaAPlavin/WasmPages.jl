"""
Web pages of Julia programs compiled to WebAssembly with WasmCodegen.jl: their modules (a page's and its workers'),
assembled from parts; the C libraries they call, built for wasm64 with Emscripten from Yggdrasil-format recipes and
linked into one C module per module; and the JavaScript that loads them.
"""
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

"Path of the headless-Chromium test harness (`js/test/browser.mjs`), for every package's browser tests."
const BROWSER_HARNESS = joinpath(JS_DIR, "test", "browser.mjs")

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
