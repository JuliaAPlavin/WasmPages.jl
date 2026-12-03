# Emscripten (Emscripten_jll), with what its tools need besides the JLL's own environment: the cache where Emscripten
# builds its system libraries and ports, and the CA roots that Python_jll's OpenSSL verifies the ports' downloads with
# (its compiled-in location is a path of its build: JuliaPackaging/Yggdrasil#9371).

"""
Emscripten's cache: a scratch space per Emscripten artifact. Its real path: Emscripten refers to its sources relative
to build directories in the cache by `os.path.relpath`, which a symlink between the two paths breaks.
"""
emscripten_cache() = realpath(Scratch.@get_scratch!("emscripten-" * basename(Emscripten_jll.artifact_dir)))

emscripten_env() = ["EM_CACHE" => emscripten_cache(), "SSL_CERT_FILE" => NetworkOptions.ca_roots_path()]

emcc() = addenv(Emscripten_jll.emcc(), emscripten_env()...)
empp() = addenv(Emscripten_jll.emxx(), emscripten_env()...)
llvm_nm() = Emscripten_jll.llvm_nm()

"The environment of `cmd`, as a `Dict`."
env_dict(cmd::Cmd) = Dict(String(k) => String(v) for (k, v) in (split(s, '='; limit = 2) for s in cmd.env))

"The environment of Emscripten's tools, as a `Dict`: the JLL's (its tools' and their dependencies' paths) and ours."
emscripten_env_dict() = merge!(env_dict(Emscripten_jll.emcc()), Dict(emscripten_env()))
