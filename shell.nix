{ pkgs ? import <nixpkgs> {} }:

# The tools that C library recipes expect, as in BinaryBuilder's Linux build environment: bash and the GNU tools of
# nixpkgs' standard environment. For macOS, whose bash and BSD tools don't run these recipes; Emscripten is the compiler.
pkgs.mkShellNoCC {}
