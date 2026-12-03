# The Julia of the test pages' modules.
module TestPages

# the C module's Wasm export (the Add library)
add_c(a::Int32, b::Int32) = ccall((:add, "libadd"), Int32, (Int32, Int32), a, b)
sum_c() = ccall((:sum, "libadd"), Int64, (Ptr{Int32}, Csize_t), Int32[1, 2, 3, 400], 4)
# Emscripten's JavaScript function
date_now() = ccall((:emscripten_date_now, "test_web_c"), Float64, ())
# the page's function
twice(x::Int32) = ccall((:test_page_twice, "test_web_c"), Int32, (Int32,), x)

one() = Int32(1)
plus_one(x::Int32) = x + Int32(1)

# a suspending import (JavaScript Promise Integration)
later_plus(x::Int32) = ccall((:later, "testsuspend"), Int32, (Int32,), x) + Int32(1)
# a suspending import of a JS part
part_later_plus(x::Int32) = ccall((:later, "testsuspart"), Int32, (Int32,), x) + Int32(1)
# an import given by `load`'s caller
from_load() = ccall((:base, "loadlib"), Int32, ())

# an import nobody gives, of a module without C libraries
uses_absent() = ccall((:absent, "testlib"), Int32, ())
# a page function named as a function of the C module
page_malloc() = ccall((:malloc, "test_web_c"), Ptr{Cvoid}, (Csize_t,), 8)
# imports nobody gives
uses_missing() = ccall((:present, "testlib"), Int32, ()) + ccall((:absent, "testlib"), Int32, ()) +
                 ccall((:test_page_absent, "test_web_c"), Int32, ())

end
