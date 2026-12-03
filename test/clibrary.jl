@testitem "recipe_source" setup = [Fixtures] begin
    @test WasmPages.recipe_source(Fixtures.Bzip2_jll) ==
          (; commit = "4f5224a8ba03ee7be81c164c6f85745f9a1e8cc5", path = "B/Bzip2")
    @test_throws ArgumentError WasmPages.recipe_source(WasmPages)
end

@testitem "route 1: Yggdrasil's recipe with a patch" setup = [Fixtures] begin
    using .Fixtures: bzip2, TEST
    files(lib) = WasmPages.with_recipe(lib) do dir
        sort([relpath(joinpath(r, f), dir) for (r, _, fs) in walkdir(dir) for f in fs])
    end
    # the patch applied to Yggdrasil's directory
    @test files(bzip2()) == ["build_tarballs.jl"]
    @test WasmPages.with_recipe(dir -> read(joinpath(dir, "build_tarballs.jl"), String), bzip2()) ==
          read(joinpath(TEST, "fixtures", "Bzip2.build_tarballs.jl"), String)

    # the cache key: stable, and another with another patch, which adds a file
    key(lib) = WasmPages.with_recipe(WasmPages.cache_key, lib)
    k = key(bzip2())
    @test occursin(r"^[0-9a-f]{16}$", k)
    @test key(bzip2()) == k
    other = joinpath(mktempdir(), "other.patch")
    write(other, read(joinpath(TEST, "fixtures", "Bzip2.patch"), String) * """
        diff --git a/bundled/extra.txt b/bundled/extra.txt
        new file mode 100644
        --- /dev/null
        +++ b/bundled/extra.txt
        @@ -0,0 +1 @@
        +extra
        """)
    @test files(bzip2(other)) == ["build_tarballs.jl", "bundled/extra.txt"]
    @test key(bzip2(other)) != k

    # built for wasm64, then reused
    prefix = WasmPages.c_library_prefix(bzip2())
    @test basename(prefix) == "Bzip2-$k"
    archive = joinpath(prefix, "lib", "libbz2.a")
    symbols = readlines(`$(WasmPages.llvm_nm()) --defined-only --format=just-symbols $archive`)
    @test ["BZ2_bzBuffToBuffCompress", "BZ2_bzBuffToBuffDecompress"] ⊆ symbols
    @test isfile(joinpath(prefix, "include", "bzlib.h"))
    @test readdir(joinpath(prefix, "share", "licenses", "Bzip2")) == ["LICENSE"]
    t = mtime(archive)
    @test WasmPages.c_library_prefix(bzip2()) == prefix
    @test mtime(archive) == t
end

@testitem "own recipe" setup = [Fixtures] begin
    using .Fixtures: ADD, TEST
    prefix = WasmPages.c_library_prefix(ADD)
    archive = joinpath(prefix, "lib", "libadd.a")
    @test sort(filter(!isempty, readlines(`$(WasmPages.llvm_nm()) --defined-only --format=just-symbols $archive`))) ==
          ["add", "add.o:", "now_ms", "sum"]
    @test readdir(joinpath(prefix, "share", "licenses", "Add")) == ["LICENSE"]
    t = mtime(archive)
    @test WasmPages.c_library_prefix(ADD) == prefix
    @test mtime(archive) == t
    # another recipe, another key
    changed = joinpath(mktempdir(), "Add")
    cp(joinpath(TEST, "recipes", "Add"), changed)
    write(joinpath(changed, "bundled", "add.c"), read(joinpath(changed, "bundled", "add.c"), String) * "\n")
    @test WasmPages.cache_key(changed) != WasmPages.cache_key(ADD.source.dir)
    @test WasmPages.cache_key(ADD.source.dir) == basename(prefix)[length("Add-")+1:end]
end

@testitem "C module exports" setup = [Fixtures] begin
    import NodeJS_24_jll
    archive = joinpath(WasmPages.c_library_prefix(Fixtures.ADD), "lib", "libadd.a")
    # what the JavaScript `expression` prints of the C module `c` instantiated in Node: `M` Emscripten's module, `raw` its
    # Wasm exports
    in_node(c, expression) = readchomp(`$(NodeJS_24_jll.node()) --input-type=module -e "
        import { readFile } from 'node:fs/promises';
        const { default: createC } = await import('file://$c.mjs');
        let raw;
        const M = await createC({ instantiateWasm: (imports, receive) => {
          readFile('$c.wasm').then((b) => WebAssembly.instantiate(b, imports))
                             .then(({ instance }) => { raw = instance.exports; receive(instance); });
          return {};
        } });
        console.log($expression)"`)
    dir = mktempdir()
    # Emscripten's JavaScript functions are the module's (Module._name) when exported only, also when linked in
    js_function(c) = in_node(c, "typeof raw.add, typeof M._emscripten_date_now, typeof raw.emscripten_date_now")
    WasmPages.link_c_module(joinpath(dir, "c1"), [archive]; exports = ["add", "now_ms"])
    @test js_function(joinpath(dir, "c1")) == "function undefined undefined"
    WasmPages.link_c_module(joinpath(dir, "c2"), [archive]; exports = ["add", "emscripten_date_now"])
    @test js_function(joinpath(dir, "c2")) == "function function undefined"
    # the C stack: 1 MB, or as ldflags say
    stack_size(c) = parse(Int, in_node(c, "Number(raw.emscripten_stack_get_base() - raw.emscripten_stack_get_end())"))
    stack = ["add", "emscripten_stack_get_base", "emscripten_stack_get_end"]
    WasmPages.link_c_module(joinpath(dir, "s1"), [archive]; exports = stack)
    @test stack_size(joinpath(dir, "s1")) == 2^20
    WasmPages.link_c_module(joinpath(dir, "s2"), [archive]; exports = stack, ldflags = ["-sSTACK_SIZE=4MB"])
    @test stack_size(joinpath(dir, "s2")) == 4 * 2^20
    # a name that is no function of the C module: an error (so page functions are left out of the exports)
    @test_throws ProcessFailedException WasmPages.link_c_module(joinpath(dir, "c3"), [archive];
                                                                exports = ["add", "no_such_function"])
end
