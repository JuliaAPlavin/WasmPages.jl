name = "Bzip2"
version = v"1.0.9" # Building v1.0.8, version bump to pick up riscv


# Collection of sources required to build bzip2
sources = [
    GitSource("https://sourceware.org/git/bzip2.git",
              "6a8690fc8d26c815e798c588f796eabe9d684cf0"),
]

# Bash recipe for building for wasm64 with Emscripten: the static library
script = raw"""
cd $WORKSPACE/srcdir/bzip2*/
make CC=emcc AR=emar RANLIB=emranlib CFLAGS="-m64 -O2 -D_FILE_OFFSET_BITS=64" -j${nproc} libbz2.a
install -Dm644 libbz2.a ${prefix}/lib/libbz2.a
install -Dm644 bzlib.h ${prefix}/include/bzlib.h
install_license LICENSE
"""
