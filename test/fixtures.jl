@testmodule Fixtures begin
    using WasmPages
    import CImGuiPack_jll

    const TEST = pkgdir(WasmPages, "test")
    const PAGES = joinpath(TEST, "pages")
    page(file) = joinpath(PAGES, file)

    include(joinpath(PAGES, "TestPages.jl"))

    "The test library of our own recipe, whose `ccall`s name it `libadd` (its functions) or `test_web_c` (others)."
    const ADD = CLibrary(source = OwnRecipe(joinpath(TEST, "recipes", "Add")), archives = ["lib/libadd.a"],
                         libraries = ["libadd", "test_web_c"])

    "CImGuiPack from CImGuiPack_jll's Yggdrasil recipe with the fixture patch (route 1)."
    cimguipack(patch = joinpath(TEST, "fixtures", "CImGuiPack.patch")) =
        CLibrary(source = JLLRecipe(CImGuiPack_jll, patch), archives = ["lib/libcimgui.a"],
                 libraries = [CImGuiPack_jll.libcimgui])
end
