"""
C libraries for Julia programs compiled to WebAssembly with WasmCodegen.jl: built for wasm64 with Emscripten from
recipes in Yggdrasil's format, and linked into the one C module a program's C calls go to.
"""
module WasmPages

import CMake_jll
import Emscripten_jll
import Git
import NetworkOptions
import Scratch
import WasmCodegen

"The package's JavaScript directory."
const JS_DIR = normpath(joinpath(@__DIR__, "..", "js"))

include("emscripten.jl")
include("recipe.jl")
include("link.jl")

end
