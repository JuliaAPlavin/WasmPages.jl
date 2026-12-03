@testitem "module in Node" setup = [Fixtures] begin
    using WasmCodegen: Entry
    import JSON, NodeJS_24_jll
    using .Fixtures: ADD, TestPages, page
    out = mktempdir()
    WasmPages.build(out, WasmModule("main", Part(entries = [Entry(TestPages.add_c, (Int32, Int32)), Entry(TestPages.sum_c, ()),
                                                            Entry(TestPages.twice, (Int32,))],
                                                 c_libraries = [ADD],
                                                 js = [JSPart(file = page("driver.mjs"), c_functions = ["test_page_twice"])]));
                    title = "Node")
    # the manifest, the C module, the JS part and the module read from the file system
    r = JSON.parse(read(`$(NodeJS_24_jll.node()) $(page("node_load.mjs")) $out`, String))
    @test r == Dict("add" => 42, "sum" => 406, "twice" => 42, "jspi" => false, "page" => nothing)
end
