@testmodule Browser begin
    import JSON, NodeJS_24_jll
    using WasmPages
    using ..Fixtures: page

    "Node for the harness: the browser without what its JLL's wrapper changed of the environment."
    node() = WasmPages.browser_node(NodeJS_24_jll.node())

    "The value of the JavaScript `expression` in the page built in `root`, opened in headless Chromium, and the log."
    function in_page(root, expression)
        r = JSON.parse(read(`$(node()) $(page("check.mjs")) $(WasmPages.BROWSER_HARNESS) $root $expression`, String))
        (; r.value, logs = collect(String, r.logs))
    end
end

@testitem "page in Chromium: \"c\" imports" setup = [Fixtures, Browser] begin
    using WasmCodegen: Entry
    import JSON
    using .Fixtures: ADD, TestPages, page
    using .Browser: in_page
    out = mktempdir()
    main = WasmModule("main",
        Part(entries = [Entry(TestPages.add_c, (Int32, Int32)), Entry(TestPages.sum_c, ()), Entry(TestPages.date_now, ()),
                        Entry(TestPages.twice, (Int32,))],
             c_libraries = [ADD], js = [JSPart(file = page("driver.mjs"), c_functions = ["test_page_twice"])]),
        Part(html_head = "<style>#marker{color:red}</style>", html_body = "<p id=\"marker\">marker</p>",
             files = ["data.txt" => page("data.txt")]))
    @test WasmPages.build(out, main; title = "A <test> & page") == out
    @test sort(readdir(out)) == [".wasm-pages-build", "data.txt", "driver.mjs", "index.html", "julia.mjs", "main.c.mjs",
                                 "main.c.wasm", "main.json", "main.wasm", "wasm_pages.mjs", "wasm_pages_worker.mjs"]
    @test JSON.parse(read(joinpath(out, "main.json"), String)) ==
          Dict("wasm" => "main.wasm", "c" => Dict("js" => "main.c.mjs", "wasm" => "main.c.wasm"), "js" => ["driver.mjs"],
               "libraries" => [], "jspi" => false)

    (; value, logs) = in_page(out, """({ ready: wasmPages.ready, error: wasmPages.error, results: wasmPages.results,
        status: document.getElementById('status').textContent, title: document.title,
        marker: getComputedStyle(document.getElementById('marker')).color,
        data: await (await fetch('data.txt')).text(), modules: Object.keys(wasmPages.modules) })""")
    @test value.error === nothing
    @test value.ready === true
    @test value.status == ""
    @test value.title == "A <test> & page"
    @test value.marker == "rgb(255, 0, 0)"
    @test value.data == "a file of the page\n"
    @test value.modules == ["main"]
    r = value.results
    # the tiers of "c": the C module's Wasm export, Emscripten's JavaScript function, the page's
    @test (r.add, r.sum, r.twice) == (42, 406, 42)
    @test r.now[1] <= r.now[2] <= r.now[3]
    @test r.tiers == Dict("add" => [true, true], "emscripten_date_now" => [false, true], "test_page_twice" => [false, false])
    @test isempty(filter(l -> startswith(l, "[error]") || startswith(l, "[exception]"), logs))
end

@testitem "page in Chromium: JSPI library" setup = [Fixtures, Browser] begin
    using WasmCodegen: Entry
    import JSON
    using .Fixtures: TestPages, page
    using .Browser: in_page
    out = mktempdir()
    main = WasmModule("main", Part(entries = [Entry(TestPages.one, ())], js = [JSPart(file = page("jspi_driver.mjs"))]))
    suspending = WasmModule("suspending",
        Part(entries = [Entry(TestPages.later_plus, (Int32,)), Entry(TestPages.from_load, ())],
             config = (; import_libraries = ["loadlib"]),
             js_libraries = [JSLibrary(name = "testsuspend", file = page("suspend.mjs"), export_name = "suspendingImports",
                                       suspending = true)]))
    suspart = WasmModule("suspart",
        Part(entries = [Entry(TestPages.part_later_plus, (Int32,))],
             js = [JSPart(file = page("suspend_part.mjs"), import_libraries = ["testsuspart"], suspending = true)]))
    WasmPages.build(out, main, suspending, suspart; title = "JSPI")
    @test sort(readdir(out)) == [".wasm-pages-build", "index.html", "jspi_driver.mjs", "julia.mjs", "main.json", "main.wasm",
                                 "suspart.json", "suspart.wasm", "suspend.mjs", "suspend_part.mjs", "suspending.json",
                                 "suspending.wasm", "wasm_pages.mjs", "wasm_pages_worker.mjs"]
    @test JSON.parse(read(joinpath(out, "suspending.json"), String)) ==
          Dict("wasm" => "suspending.wasm", "c" => nothing, "js" => [],
               "libraries" => [Dict("name" => "testsuspend", "file" => "suspend.mjs", "export" => "suspendingImports")],
               "jspi" => true)
    @test JSON.parse(read(joinpath(out, "suspart.json"), String)) ==
          Dict("wasm" => "suspart.wasm", "c" => nothing, "js" => ["suspend_part.mjs"], "libraries" => [], "jspi" => true)
    (; value, logs) = in_page(out, "({ ready: wasmPages.ready, error: wasmPages.error, results: wasmPages.results })")
    @test (value.ready, value.error) == (true, nothing)
    @test value.results == Dict("one" => 1, "jspi" => [false, true], "promise" => true, "later" => 3, "fromLoad" => 100,
                                "part" => [true, 12])
    @test isempty(filter(l -> startswith(l, "[error]") || startswith(l, "[exception]"), logs))

    # a browser without JSPI: loading a module that needs it fails, saying so
    (; value) = in_page(out, """await (async () => {
        WebAssembly.Suspending = undefined;
        const { load } = await import('./wasm_pages.mjs');
        return { suspart: await load('suspart').then(() => null, String), main: await load('main').then((c) => c.jspi, String) };
    })()""")
    @test value.suspart == "Error: module suspart needs WebAssembly JavaScript Promise Integration " *
                           "(WebAssembly.Suspending), which this browser lacks: Chrome 137, Firefox 153, Safari 27 or later have it"
    @test value.main === false
end

@testitem "page with Web Workers" setup = [Fixtures, Browser] begin
    using WasmCodegen: Entry
    using .Fixtures: TestPages, page
    using .Browser: in_page
    out = mktempdir()
    absent = Part(entries = [Entry(TestPages.uses_absent, ())], config = (; import_libraries = ["testlib"]))
    WasmPages.build(out, WasmModule("main", Part(js = [JSPart(file = page("workers.mjs"))])),
                    WasmModule("echo", Part(entries = [Entry(TestPages.plus_one, (Int32,))],
                                            js = [JSPart(file = page("worker_driver.mjs"))])),
                    WasmModule("failing", absent, Part(js = [JSPart(file = page("worker_driver.mjs"))])),
                    WasmModule("failing_nofail", absent, Part(js = [JSPart(file = page("worker_driver_nofail.mjs"))]));
                    title = "workers")
    @test "wasm_pages_worker.mjs" in readdir(out)
    (; value, logs) = in_page(out, "({ ready: wasmPages.ready, error: wasmPages.error, results: wasmPages.results })")
    @test (value.ready, value.error) == (true, nothing)
    r = value.results
    # every message, in order, also those sent before the worker loaded its module
    @test r.echo == 1:100
    # a failure loading the module: to the driver's `fail`; without one, the worker's error
    @test r.failing == [Dict("failed" => "Could not load: Error: missing imports: testlib.absent")]
    @test r.nofail == Dict("error" => "Uncaught Error: missing imports: testlib.absent")
end

@testitem "page with missing imports" setup = [Fixtures, Browser] begin
    using WasmCodegen: Entry
    using .Fixtures: ADD, TestPages, page
    using .Browser: in_page
    out = mktempdir()
    WasmPages.build(out, WasmModule("main", Part(entries = [Entry(TestPages.uses_missing, ())], c_libraries = [ADD],
                                                 js = [JSPart(file = page("missing.mjs"), import_libraries = ["testlib"],
                                                              c_functions = ["test_page_absent"])]));
                    title = "missing")
    (; value) = in_page(out, "({ ready: wasmPages.ready, error: wasmPages.error, status: document.getElementById('status').textContent })")
    @test value.ready === false
    @test value.status == value.error
    prefix = "Could not start: Error: missing imports: "
    @test startswith(value.error, prefix)
    @test issetequal(split(value.error[length(prefix)+1:end]), ["c.test_page_absent", "testlib.absent"])
end

@testitem "page function named as a function of the C module" setup = [Fixtures, Browser] begin
    using WasmCodegen: Entry
    using .Fixtures: ADD, TestPages, page
    using .Browser: in_page
    out = mktempdir()
    WasmPages.build(out, WasmModule("main", Part(entries = [Entry(TestPages.page_malloc, ())], c_libraries = [ADD],
                                                 js = [JSPart(file = page("malloc.mjs"), c_functions = ["malloc"])]));
                    title = "malloc")
    (; value) = in_page(out, "wasmPages.error")
    @test value == "Could not start: Error: import c.malloc: both the C module's and a page function"
end

@testitem "browser harness: no browser or profile outlives a session" setup = [Fixtures, Browser] begin
    using .Fixtures: page
    using .Browser: node
    ready = mktempdir()
    write(joinpath(ready, "index.html"), "<script>window.wasmPages = { ready: true, error: null };</script>")
    never = mktempdir()
    write(joinpath(never, "index.html"), "<p>never ready</p>")
    # (the harness makes the browser's directory, its profile and temporary files, in the temporary directory)
    tmp = mktempdir()
    session(root, mode) = addenv(`$(node()) $(page("session.mjs")) $(WasmPages.BROWSER_HARNESS) $root $mode`,
                                 "TMPDIR" => tmp)
    # processes of the browser (their command lines name its profile), which could write there later; once killed, they
    # are gone soon (at an exit the harness cannot wait for them)
    browsers() = success(`pgrep -f $tmp`)
    gone() = timedwait(!browsers, 10) === :ok
    for (root, mode, ok) in ((ready, "close", true), (ready, "eval", false), (never, "close", false), (ready, "exit", false))
        @test success(pipeline(session(root, mode); stderr = devnull)) == ok
        @test gone()
        @test isempty(readdir(tmp))
    end
    # waiting for what throws: on the timeout, its last error
    @test readchomp(session(ready, "waitFor")) == "timeout waiting for undefinedVariable; its last evaluation threw: " *
                                                  "page: ReferenceError: undefinedVariable is not defined"
    @test gone()
    @test isempty(readdir(tmp))
    for sig in (Base.SIGINT, Base.SIGTERM, Base.SIGHUP)
        p = open(session(ready, "wait"))
        @test readline(p) == "opened"
        @test browsers()
        @test length(readdir(tmp)) == 1
        kill(p, sig)
        wait(p)
        # (the signal ends the process still)
        @test p.termsignal == sig
        @test gone()
        @test isempty(readdir(tmp))
    end
end

@testitem "browser harness: the browser without what node's wrapper changed" setup = [Fixtures, Browser] begin
    import JSON
    using .Fixtures: page
    using .Browser: node
    # the wrapper's PATH and libraries' path: their values here
    original = JSON.parse(WasmPages.env_dict(node())["WASM_PAGES_BROWSER_ENV"])
    libpath = Sys.isapple() ? "DYLD_FALLBACK_LIBRARY_PATH" : "LD_LIBRARY_PATH"
    @test original == Dict(k => get(ENV, k, nothing) for k in ("PATH", libpath))
    # what a browser gets: its PATH and LD_LIBRARY_PATH (a shell on macOS gets no DYLD_ variables)
    dir = mktempdir()
    browser = joinpath(dir, "browser")
    write(browser, "#!/bin/sh\nprintf '%s\\n%s' \"\$PATH\" \"\${LD_LIBRARY_PATH-unset}\" > \"\$BROWSER_ENV\"\nexit 1\n")
    chmod(browser, 0o755)
    root = mktempdir()
    write(joinpath(root, "index.html"), "")
    out = joinpath(dir, "env")
    session = `$(node()) $(page("session.mjs")) $(WasmPages.BROWSER_HARNESS) $root close`
    @test !success(pipeline(addenv(session, "CHROME" => browser, "BROWSER_ENV" => out); stderr = devnull))
    @test readlines(out) == [ENV["PATH"], get(ENV, "LD_LIBRARY_PATH", "unset")]
end

@testitem "browser harness: init, ready, files, wheel, workers' console" setup = [Fixtures, Browser] begin
    import JSON
    using .Fixtures: page
    using .Browser: node
    root = mktempdir()
    write(joinpath(root, "worker.js"), "console.log('from the worker');")
    write(joinpath(root, "index.html"), """
        <input id="files" type="file">
        <script>
          window.seen = { init: window.fromInit ?? null, files: null, wheel: null };
          document.getElementById('files').onchange = (e) => { seen.files = [...e.target.files].map((f) => f.name); };
          addEventListener('wheel', (e) => { seen.wheel = e.deltaY; });
          new Worker('worker.js');
          window.loaded = true;
        </script>""")
    file = joinpath(mktempdir(), "data.bin")
    write(file, "x")
    r = JSON.parse(read(`$(node()) $(page("harness.mjs")) $(WasmPages.BROWSER_HARNESS) $root $file`, String))
    @test r.value == Dict("init" => 1, "files" => ["data.bin"], "wheel" => -120)
    @test "[log] from the worker" in r.logs
end
