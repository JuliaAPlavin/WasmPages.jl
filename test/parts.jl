@testitem "part merge rules" setup = [Fixtures] begin
    using WasmCodegen: Entry
    using .Fixtures: page, TestPages
    merged(parts...) = WasmPages.merge_parts(WasmModule("m", parts...))

    # entries concatenated in order; one export name twice: error
    m = merged(Part(entries = [Entry(TestPages.add_c, (Int32, Int32))]), Part(entries = [Entry(TestPages.twice, (Int32,))]))
    @test [e.name for e in m.entries] == ["add_c", "twice"]
    @test_throws ArgumentError merged(Part(entries = [Entry(TestPages.twice, (Int32,))]),
                                      Part(entries = [Entry(TestPages.add_c, (Int32, Int32); name = "twice")]))

    # Vector-valued config fields: concatenated, repeats removed; import_libraries also the JS parts' and libraries'
    js = JSPart(file = page("missing.mjs"), import_libraries = ["testlib"])
    lib = JSLibrary(name = "testsuspend", file = page("suspend.mjs"), export_name = "suspendingImports")
    m = merged(Part(config = (; extra_patches = ["a.jl"], import_libraries = ["x"]), js = [js]),
               Part(config = (; extra_patches = ["a.jl", "b.jl"]), js = [js], js_libraries = [lib]))
    @test m.config.extra_patches == ["a.jl", "b.jl"]
    @test m.config.import_libraries == ["x", "testlib", "testsuspend"]
    @test m.js == [js]
    @test m.js_libraries == [lib]
    @test_throws ArgumentError merged(Part(js_libraries = [lib]),
        Part(js_libraries = [JSLibrary(name = "testsuspend", file = page("driver.mjs"), export_name = "imports")]))

    # equal JS parts, JS libraries and C libraries made separately: once
    separate() = Part(js = [JSPart(file = page("missing.mjs"), import_libraries = ["testlib"])],
                      js_libraries = [JSLibrary(name = "testsuspend", file = page("suspend.mjs"), export_name = "suspendingImports")],
                      c_libraries = [CLibrary(source = OwnRecipe(Fixtures.ADD.source.dir), archives = ["lib/libadd.a"],
                                               libraries = ["libadd"])])
    m = merged(separate(), separate())
    @test (length(m.js), length(m.js_libraries), length(m.c_libraries)) == (1, 1, 1)
    @test m.config.import_libraries == ["testlib", "testsuspend"]

    # patch_bindings: one name, one value
    @test merged(Part(config = (; patch_bindings = [:A => Base])), Part(config = (; patch_bindings = [:A => Base]))).config.patch_bindings ==
          [:A => Base]
    @test_throws ArgumentError merged(Part(config = (; patch_bindings = [:A => Base])),
                                      Part(config = (; patch_bindings = [:A => Core])))

    # scalar config fields: the same object in every part giving them
    @test merged(Part(config = (; trim = :unsafe)), Part(), Part(config = (; trim = :unsafe))).config.trim === :unsafe
    @test_throws ArgumentError merged(Part(config = (; trim = :unsafe)), Part(config = (; trim = :safe)))

    # c_linkage comes from the C libraries; config keys are Config's
    @test_throws ArgumentError Part(config = (; c_linkage = nothing))
    @test_throws ArgumentError Part(config = (; no_such_field = 1))
    @test_throws MethodError Part(config = (; trim = "safe"))

    # HTML and files concatenated; C libraries without repeats
    m = merged(Part(html_head = "<a>", html_body = "<b>", c_libraries = [Fixtures.ADD]),
               Part(html_head = "<c>", files = ["d.txt" => page("data.txt")], c_libraries = [Fixtures.ADD]))
    @test (m.html_head, m.html_body) == ("<a><c>", "<b>")
    @test m.files == ["d.txt" => page("data.txt")]
    @test m.c_libraries == [Fixtures.ADD]
end

@testitem "part validation" setup = [Fixtures] begin
    using .Fixtures: page, TEST
    patch = joinpath(TEST, "fixtures", "Bzip2.patch")
    recipe = joinpath(TEST, "recipes", "Add")
    source = OwnRecipe(recipe)
    @test_throws ArgumentError CLibrary(; source, archives = ["lib/libadd.a"], libraries = [])
    @test_throws ArgumentError CLibrary(; source, archives = String[], libraries = ["libadd"])
    @test_throws ArgumentError CLibrary(; source, archives = ["/lib/libadd.a"], libraries = ["libadd"])
    @test_throws UndefKeywordError CLibrary(archives = ["lib/libadd.a"], libraries = ["libadd"])
    @test_throws ArgumentError OwnRecipe(TEST)
    @test_throws ArgumentError JLLRecipe(Fixtures.Bzip2_jll, page("no-such.patch"))
    @test JLLRecipe(Fixtures.Bzip2_jll, patch).patch == patch
    # a recipe directory given with a trailing slash names the library by the directory
    @test OwnRecipe(recipe * "/").dir == recipe
    @test CLibrary(; source, archives = ["lib/libadd.a"], libraries = ["libadd", :x]).libraries == ["libadd", :x]

    @test_throws ArgumentError JSPart(file = page("no-such.mjs"))
    @test JSPart(file = page("suspend_part.mjs")).suspending === false
    @test_throws ArgumentError JSLibrary(name = "", file = page("suspend.mjs"), export_name = "suspendingImports")
    @test_throws ArgumentError JSLibrary(name = "l", file = page("suspend.mjs"), export_name = "")
    @test_throws ArgumentError Part(files = ["a/b.txt" => page("data.txt")])
    @test_throws ArgumentError Part(files = ["b.txt" => page("no-such.txt")])
    @test_throws ArgumentError WasmModule("a/b", Part())
    @test_throws ArgumentError WasmModule("", Part())
    @test WasmModule("Pkg.Service", Part()).name == "Pkg.Service"
    # its files' names fit 255 bytes
    @test WasmModule("a"^248, Part()).name == "a"^248
    @test_throws ArgumentError WasmModule("a"^249, Part())
end

@testitem "build checks before compiling" setup = [Fixtures] begin
    using .Fixtures: page
    out = mktempdir()
    driver = Part(js = [JSPart(file = page("driver.mjs"))])
    # HTML and files are the main module's
    @test_throws ArgumentError WasmPages.build(out, WasmModule("main", driver), WasmModule("w", Part(html_body = "<p>"));
                                               title = "t")
    @test_throws ArgumentError WasmPages.build(out, WasmModule("main", driver),
                                               WasmModule("w", Part(files = ["d.txt" => page("data.txt")])); title = "t")
    # module names, output names
    @test_throws ArgumentError WasmPages.build(out, WasmModule("main", driver), WasmModule("main", Part()); title = "t")
    @test_throws ArgumentError WasmPages.build(out, WasmModule("main", driver,
        Part(js = [JSPart(file = joinpath(mktempdir(), "driver.mjs") |> f -> (cp(page("driver.mjs"), f); f))])); title = "t")
    @test_throws ArgumentError WasmPages.build(out, WasmModule("main", driver, Part(files = ["julia.mjs" => page("data.txt")]));
                                               title = "t")
    @test_throws ArgumentError WasmPages.build(out, WasmModule("main", driver, Part(c_libraries = [Fixtures.ADD])),
                                               WasmModule("main.c", Part()); title = "t")
    # page functions without a C module
    @test_throws ArgumentError WasmPages.build(out, WasmModule("main", Part(js = [JSPart(file = page("driver.mjs"),
                                                                                         c_functions = ["f"])])); title = "t")
    @test isempty(readdir(out))
end

@testitem "build owns its output directory" setup = [Fixtures] begin
    using WasmCodegen: Entry
    using .Fixtures: TestPages
    main = WasmModule("main", Part(entries = [Entry(TestPages.one, ())]))
    files = [".wasm-pages-build", "index.html", "julia.mjs", "main.json", "main.wasm", "wasm_pages.mjs",
             "wasm_pages_worker.mjs"]
    title(dir) = match(r"<title>(.*)</title>", read(joinpath(dir, "index.html"), String))[1]
    root = mktempdir()
    # a new directory, its parent made
    out = joinpath(root, "a", "dist")
    @test WasmPages.build(out, main; title = "first") == out
    @test sort(readdir(out)) == files
    # replaced whole: no file or directory it had stays
    write(joinpath(out, "stale.mjs"), "")
    mkdir(joinpath(out, "sub"))
    @test WasmPages.build(out * "/", main; title = "second") == out * "/"
    @test sort(readdir(out)) == files
    @test title(out) == "second"
    # an empty directory
    empty = mkdir(joinpath(root, "empty"))
    WasmPages.build(empty, main; title = "t")
    @test sort(readdir(empty)) == files
    # not replaced: a directory with files but no marker, a file; nothing compiled
    foreign = mkdir(joinpath(root, "foreign"))
    write(joinpath(foreign, "mine.txt"), "x")
    @test_throws "has files but no .wasm-pages-build" WasmPages.build(foreign, WasmModule("main", Part()); title = "t")
    @test readdir(foreign) == ["mine.txt"]
    file = joinpath(root, "file")
    write(file, "x")
    @test_throws "is not a directory" WasmPages.build(file, WasmModule("main", Part()); title = "t")
    @test read(file, String) == "x"
    # a build failing while compiling: the earlier output as it was
    unmatched = WasmModule("main", Part(entries = [Entry(TestPages.one, (Int32,))]))
    @test_throws "no unique method" WasmPages.build(out, unmatched; title = "failed")
    @test sort(readdir(out)) == files
    @test title(out) == "second"
    # nothing left next to the outputs
    @test sort(readdir(root)) == ["a", "empty", "file", "foreign"]
    @test readdir(joinpath(root, "a")) == ["dist"]
end
