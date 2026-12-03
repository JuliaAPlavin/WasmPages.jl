@testmodule Fixtures begin
    using WasmPages
    import Bzip2_jll, WasmCodegen

    # the tests compile one program after another: patches defined once, not by and for each compilation (whose
    # deletion invalidates the native code depending on what they replace, compiled again by the next one)
    WasmCodegen.install_trim_patches!()

    const TEST = pkgdir(WasmPages, "test")
    const PAGES = joinpath(TEST, "pages")
    page(file) = joinpath(PAGES, file)

    include(joinpath(PAGES, "TestPages.jl"))

    "The test library of our own recipe, whose `ccall`s name it `libadd` (its functions) or `test_web_c` (others)."
    const ADD = CLibrary(source = OwnRecipe(joinpath(TEST, "recipes", "Add")), archives = ["lib/libadd.a"],
                         libraries = ["libadd", "test_web_c"])

    "Bzip2 from Bzip2_jll's Yggdrasil recipe with the fixture patch (route 1)."
    bzip2(patch = joinpath(TEST, "fixtures", "Bzip2.patch")) =
        CLibrary(source = JLLRecipe(Bzip2_jll, patch), archives = ["lib/libbz2.a"], libraries = [Bzip2_jll.libbzip2])
end
