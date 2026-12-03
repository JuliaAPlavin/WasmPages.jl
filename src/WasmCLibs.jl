"""
C libraries for Julia programs compiled to WebAssembly with WasmCodegen.jl: built for wasm64 with Emscripten from
recipes in Yggdrasil's format, and linked into the one C module a program's C calls go to.
"""
module WasmCLibs

import Emscripten_jll
import CMake_jll
import Git
import NetworkOptions
import Scratch
import WasmCodegen

export GitSource, DirectorySource, build_recipe, compile_c, c_imports, link_c_module

include("emscripten.jl")
include("recipe.jl")
include("link.jl")

end
