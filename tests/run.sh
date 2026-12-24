#!/bin/bash
# Type-checks init.luau against the definitions of the installed build, then runs the behavior tests.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../.." && pwd)"
fork="$root/OmniWM"
luau="$fork/Sources/OmniWMLuau"
check="$fork/.cache/flake-tools/bin/luau-check"
definitions="Sources/OmniWM/Resources/omniwm-config.d.luau"
branch="${OMNIWM_BRANCH:-wp6-display-ranks}"
build="${TMPDIR:-/tmp}/omniwm-config-tests"
mkdir -p "$build/obj"

echo "type check: $branch"
git -C "$fork" show "$branch:$definitions" > "$build/omniwm-config.d.luau"
"$check" "$build/omniwm-config.d.luau" "$here/../init.luau"

if [ ! -x "$build/runner" ] || [ "$here/runner.cpp" -nt "$build/runner" ]; then
    echo "building the test runner"
    flags=(-std=c++20 -O1 -w)
    for part in Common Ast Bytecode Compiler VM; do flags+=("-I$luau/$part/include"); done
    flags+=("-I$luau/VM/src")
    export build
    find "$luau" "$here/runner.cpp" -name '*.cpp' ! -name BytecodeGraph.cpp -print0 |
        xargs -0 -P 8 -I{} sh -c 'out="$build/obj/$(basename "$1").o"; shift; clang++ "$@" -o "$out"' _ {} "${flags[@]}" -c {}
    clang++ "$build"/obj/*.o -o "$build/runner"
fi
"$build/runner" "$here/../init.luau" "$here/init_test.luau"
