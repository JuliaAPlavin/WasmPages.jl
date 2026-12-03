# A C library of the tests, in the form WasmPages.build_recipe runs.
name = "Add"
version = v"1.0.0"

sources = [
    DirectorySource("./bundled"),
]

script = raw"""
cd ${WORKSPACE}/srcdir
emcc -m64 -O2 -c add.c -o add.o
mkdir -p ${prefix}/lib
emar rcs ${prefix}/lib/libadd.a add.o
install_license LICENSE
"""
