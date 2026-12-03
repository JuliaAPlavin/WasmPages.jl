@testitem "recipe_source" setup = [Fixtures] begin
    @test WasmPages.recipe_source(Fixtures.CImGuiPack_jll) ==
          (; commit = "a276422917d8b6eb5f6619d0738848d6846413e1", path = "C/CImGuiPack")
    @test_throws ArgumentError WasmPages.recipe_source(WasmPages)
end

@testitem "route 1: Yggdrasil's recipe with a patch" setup = [Fixtures] begin
    using .Fixtures: cimguipack, TEST
    # the patch applied to Yggdrasil's directory: build_tarballs.jl changed, patch files added
    files = WasmPages.with_recipe(cimguipack()) do dir
        sort([relpath(joinpath(r, f), dir) for (r, _, fs) in walkdir(dir) for f in fs])
    end
    @test files == ["build_tarballs.jl", "bundled/patches/cmake-wasm.patch",
                    "bundled/patches/imgui-opengl3-restore-state.patch"]

    # the cache key: stable, and another with another patch
    key(lib) = WasmPages.with_recipe(WasmPages.cache_key, lib)
    k = key(cimguipack())
    @test occursin(r"^[0-9a-f]{16}$", k)
    @test key(cimguipack()) == k
    other = joinpath(mktempdir(), "other.patch")
    write(other, read(joinpath(TEST, "fixtures", "CImGuiPack.patch"), String) * """
        diff --git a/bundled/extra.txt b/bundled/extra.txt
        new file mode 100644
        --- /dev/null
        +++ b/bundled/extra.txt
        @@ -0,0 +1 @@
        +extra
        """)
    @test key(cimguipack(other)) != k

    # built for wasm64 (with the patch's ImGui_ImplOpenGL3_SetRestoreState), then reused
    prefix = WasmPages.c_library_prefix(cimguipack())
    @test basename(prefix) == "CImGuiPack-$k"
    archive = joinpath(prefix, "lib", "libcimgui.a")
    symbols = readlines(`$(WasmPages.llvm_nm()) --defined-only --format=just-symbols $archive`)
    @test ["igCreateContext", "ImPlot_CreateContext", "ImGui_ImplGlfw_InitForOpenGL",
           "ImGui_ImplOpenGL3_SetRestoreState"] ⊆ symbols
    t = mtime(archive)
    @test WasmPages.c_library_prefix(cimguipack()) == prefix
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
    @test WasmPages.cache_key(changed) != WasmPages.cache_key(ADD.recipe)
    @test WasmPages.cache_key(ADD.recipe) == basename(prefix)[length("Add-")+1:end]
end

@testitem "C module exports" setup = [Fixtures] begin
    import NodeJS_24_jll
    archive = joinpath(WasmPages.c_library_prefix(Fixtures.ADD), "lib", "libadd.a")
    # Emscripten's JavaScript functions are the module's (Module._name) when exported only, also when linked in
    js_function(c) = readchomp(`$(NodeJS_24_jll.node()) --input-type=module -e "
        const { default: createC } = await import('file://$c.mjs');
        const M = await createC();
        console.log(typeof M.wasmRawExports.add, typeof M._emscripten_date_now, typeof M.wasmRawExports.emscripten_date_now)"`)
    dir = mktempdir()
    WasmPages.link_c_module(joinpath(dir, "c1"), [archive]; exports = ["add", "now_ms"])
    @test js_function(joinpath(dir, "c1")) == "function undefined undefined"
    WasmPages.link_c_module(joinpath(dir, "c2"), [archive]; exports = ["add", "emscripten_date_now"])
    @test js_function(joinpath(dir, "c2")) == "function function undefined"
    # a name that is no function of the C module: an error (so page functions are left out of the exports)
    @test_throws ProcessFailedException WasmPages.link_c_module(joinpath(dir, "c3"), [archive];
                                                                exports = ["add", "no_such_function"])
end
