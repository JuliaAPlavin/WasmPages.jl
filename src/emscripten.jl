# Emscripten_jll's tools with a cache and CA roots (Python_jll's compiled-in path is wrong: JuliaPackaging/Yggdrasil#9371).

"Emscripten's cache per artifact; its real path, as Emscripten's `os.path.relpath`s break across symlinks."
emscripten_cache() = realpath(Scratch.@get_scratch!("emscripten-" * basename(Emscripten_jll.artifact_dir)))

emscripten_env() = ["EM_CACHE" => emscripten_cache(), "SSL_CERT_FILE" => NetworkOptions.ca_roots_path()]

emcc() = addenv(Emscripten_jll.emcc(), emscripten_env()...)
empp() = addenv(Emscripten_jll.emxx(), emscripten_env()...)
llvm_nm() = Emscripten_jll.llvm_nm()

"The environment of `cmd`, as a `Dict`."
env_dict(cmd::Cmd) = Dict(String(k) => String(v) for (k, v) in (split(s, '='; limit = 2) for s in cmd.env))

"The environment of Emscripten's tools, as a `Dict`."
emscripten_env_dict() = merge!(env_dict(Emscripten_jll.emcc()), Dict(emscripten_env()))
