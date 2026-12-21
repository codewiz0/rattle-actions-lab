#!/usr/bin/env bash
set -euo pipefail
umask 077
dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
source "$dir/constants.sh"
src="$(realpath -- "${1:?Supply the root of a trusted upstream source checkout}")"
[[ "$(git -C "$src" rev-parse HEAD)" == "$RATTLE_REF" ]] || { echo "Wrong source revision." >&2; exit 1; }
test -z "$(git -C "$src" status --porcelain --untracked-files=no)" || { echo "Tracked upstream files changed." >&2; exit 1; }
[[ "$(cat "$src/rattle/.bazelversion")" == "$BAZEL_VERSION" ]] || { echo "Wrong Bazel version pin." >&2; exit 1; }
compiler="$src/rattle/build/rattle"
test -f "$compiler" && test ! -L "$compiler" && test -x "$compiler"
(cd "$(dirname -- "$compiler")" && printf '%s  rattle\n' "$RATTLE_EXPECTED_SHA" | sha256sum -c --status -)
bazel="$(command -v bazelisk || command -v bazel)" || { echo "Install official Bazelisk first." >&2; exit 1; }
export USE_BAZEL_VERSION="$BAZEL_VERSION"
[[ "$("$bazel" --version)" == "bazel $BAZEL_VERSION" ]]
startup=(--batch)
if [[ -n "${RATTLE_BAZEL_ROOT:-}" ]]; then
    startup+=("--output_user_root=$RATTLE_BAZEL_ROOT")
fi
scratch="$(mktemp -d -- "${TMPDIR:-/tmp}/rattle-fixture.XXXXXX")"
trap 'rm -f -- "$scratch/in" "$scratch/out"; rmdir -- "$scratch"' EXIT
# Generated numbers only. This is a compiler/linker smoke using upstream cat, not a numerical benchmark.
printf 'mesh-fixture-v1\n0,0,0\n7919,-38809,2500\n-32,64,128\n' > "$scratch/in"
(cd "$src/rattle" && "$bazel" "${startup[@]}" run --jobs=4 //tests/programs/cat < "$scratch/in" > "$scratch/out")
cmp "$scratch/in" "$scratch/out"
printf '%s\n' 'Official Rattle cat compiled and executed: fixture matched exactly.'
printf 'Fixture: '; sha256sum "$scratch/out" | cut -d' ' -f1
