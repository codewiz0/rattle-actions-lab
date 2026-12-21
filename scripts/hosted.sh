#!/usr/bin/env bash
set -euo pipefail
umask 077
dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
source "$dir/constants.sh"

fail() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
gib=$(( 1024 * 1024 * 1024 ))
runner_base() {
    [[ "${GITHUB_ACTIONS:-}" == true && "${RUNNER_ENVIRONMENT:-}" == github-hosted ]] ||
        fail "For an ephemeral GitHub-hosted VM only."
    [[ "${RUNNER_OS:-}" == Linux && "${RUNNER_ARCH:-}" == X64 ]] || fail "Linux X64 required."
    [[ "${GITHUB_RUN_ID:-}" =~ ^[0-9]+$ && "${GITHUB_RUN_ATTEMPT:-}" =~ ^[0-9]+$ ]] ||
        fail "Missing or invalid runner identifiers."
    printf '/mnt/rattle-lab-%s-%s\n' "$GITHUB_RUN_ID" "$GITHUB_RUN_ATTEMPT"
}
configure() {
    local base disk mem_gib
    base="$(runner_base)"
    for exe in git rustup gcc make zstd sha256sum timeout cmp sudo fallocate mkswap swapon swapoff python3; do
        command -v "$exe" >/dev/null || fail "Runner image lacks $exe."
    done
    { command -v bazelisk || command -v bazel; } >/dev/null || fail "Runner image lacks Bazelisk."
    [[ "$(uname -m)" == x86_64 ]] || fail "x86_64 required."
    grep -m1 -E '^flags.*[[:space:]]avx2([[:space:]]|$)' /proc/cpuinfo >/dev/null || fail "AVX2 missing."
    (( $(nproc) >= 4 )) || fail "Too few vCPUs for the one-run lab."
    mem_gib="$(awk '/^MemTotal:/{ printf "%d", $2/1048576 }' /proc/meminfo)"
    (( mem_gib >= 14 )) || fail "Expected a standard public runner with about 16 GB physical memory."
    [[ -d /mnt && ! -e "$base" ]] || fail "Expected a fresh per-run directory on /mnt."
    disk="$(df -P -B1 /mnt | awk 'NR==2 {print $4}')"
    [[ "$disk" =~ ^[0-9]+$ ]] || fail "Could not measure free bytes on /mnt."
    echo "Runner preflight: $(nproc) logical CPU; ${mem_gib} GiB floor memory; $disk free bytes on /mnt."
    (( disk >= (SWAP_GIB + WORK_GIB) * gib )) ||
        fail "Need at least $((SWAP_GIB + WORK_GIB)) GiB free on /mnt for swap and build. Stopping; no paid fallback."
    printf 'RATTLE_LAB_BASE=%s\n' "$base" >> "$GITHUB_ENV"
    # This is the sole system change: a new run-owned swap file on a disposable VM.
    sudo install -d -m 0700 -o "$(id -u)" -g "$(id -g)" -- "$base"
    sudo fallocate -l "${SWAP_GIB}G" -- "$base/bootstrap.swap"
    sudo chmod 600 -- "$base/bootstrap.swap"
    sudo mkswap -- "$base/bootstrap.swap"
    sudo swapon -- "$base/bootstrap.swap"
    swapon --show=NAME,SIZE --bytes
}
build() {
    local base src observed
    base="$(runner_base)"; src="$base/source"
    [[ -d "$base" && "$base" == "${RATTLE_LAB_BASE:-}" ]] || fail "Run configure first."
    export CARGO_HOME="$base/cargo-home" RUSTUP_HOME="$base/rustup-home"
    export CARGO_BUILD_JOBS=4 JOBS=3
    export TMPDIR="$base/tmp"
    mkdir -p "$CARGO_HOME" "$RUSTUP_HOME" "$base/output" "$TMPDIR"
    git init --quiet "$src"
    git -C "$src" remote add origin "$RATTLE_REPO"
    git -C "$src" -c advice.detachedHead=false fetch --quiet --depth=1 origin "$RATTLE_REF"
    git -C "$src" -c advice.detachedHead=false checkout --quiet --detach FETCH_HEAD
    [[ "$(git -C "$src" rev-parse HEAD)" == "$RATTLE_REF" ]] || fail "Source revision differs from the pin."
    [[ ! -s "$src/.gitmodules" ]] || fail "Unexpected submodule instructions at the source pin."
    test -z "$(git -C "$src" status --porcelain --untracked-files=no)" || fail "Source tree changed."
    grep -Fx "channel = \"$RUST_TOOLCHAIN\"" "$src/antt/rust-toolchain.toml" >/dev/null ||
        fail "Unexpected Rust toolchain in the pinned upstream tree."
    [[ "$(cat "$src/rattle/.bazelversion")" == "$BAZEL_VERSION" ]] || fail "Unexpected Bazel pin."
    rustup toolchain install "$RUST_TOOLCHAIN" --profile minimal --target x86_64-unknown-linux-musl --component clippy --component rustfmt
    # Use the official unmodified bootstrap, not a prebuilt compiler or a community script.
    (cd "$src/rattle" && timeout --kill-after=2m 318m bash ./bootstrap.sh)
    test -z "$(git -C "$src" status --porcelain --untracked-files=no)" || fail "Tracked upstream source changed during bootstrap."
    for exe in build/rattle build/stage4/rattle build/stage5/rattle; do
        [[ -f "$src/rattle/$exe" && ! -L "$src/rattle/$exe" && -x "$src/rattle/$exe" ]] ||
            fail "Bootstrap output missing or not a regular executable: $exe"
    done
    cmp -s "$src/rattle/build/stage4/rattle" "$src/rattle/build/stage5/rattle" || fail "Upstream bootstrap stages differ."
    cmp -s "$src/rattle/build/rattle" "$src/rattle/build/stage5/rattle" || fail "Compiler differs from final bootstrap stage."
    observed="$(sha256sum "$src/rattle/build/rattle" | awk '{print $1}')"
    [[ "$observed" == "$RATTLE_EXPECTED_SHA" ]] ||
        fail "Compiler digest $observed differs from the independent public reference; no artifact published."
    timeout 30s "$src/rattle/build/rattle" --help > "$base/output/compiler-help.txt"
    test -s "$base/output/compiler-help.txt" || fail "Empty compiler help."
    printf '%s\n' "$observed" > "$base/output/compiler.sha256"
    printf 'Compiler linked, stage 4/5 byte-identical, reference digest matched: %s\n' "$observed"
}
smoke() {
    local base
    base="$(runner_base)"
    [[ "$base" == "${RATTLE_LAB_BASE:-}" ]] || fail "Mismatched lab path."
    export CARGO_HOME="$base/cargo-home" RUSTUP_HOME="$base/rustup-home" TMPDIR="$base/tmp"
    export BAZELISK_HOME="$base/bazelisk" RATTLE_BAZEL_ROOT="$base/bazel-root"
    timeout --kill-after=30s 17m bash "$dir/trusted-smoke.sh" "$base/source" > "$base/output/smoke.txt"
    cat "$base/output/smoke.txt"
}
pack() {
    local base size
    base="$(runner_base)"
    [[ "$base" == "${RATTLE_LAB_BASE:-}" ]] || fail "Mismatched lab path."
    grep -qx 'Official Rattle cat compiled and executed: fixture matched exactly.' "$base/output/smoke.txt" ||
        fail "No passing compile-and-run record; nothing to upload."
    python3 "$dir/pack.py" "$base/source" "$base/cargo-home" "$base/output" "$dir"
    size="$(stat -c %s -- "$base/output/rattle-linux-x64.tar.zst")"
    (( size <= MAX_ARTIFACT_BYTES )) || fail "Bundle exceeds 100 MiB; no upload."
    (cd "$base/output" && sha256sum rattle-linux-x64.tar.zst > rattle-linux-x64.tar.zst.sha256)
    echo "Package size: $size bytes; contains only verified public compiler, smoke output, notices and setup instructions."
}
cleanup() {
    local base swap
    base="$(runner_base)"; swap="$base/bootstrap.swap"
    [[ -f "$swap" && ! -L "$swap" ]] || return 0
    if swapon --show=NAME --noheadings | grep -Fxq "$swap"; then
        sudo swapoff -- "$swap" || return
    fi
    sudo rm -f -- "$swap"
}
case "${1:-}" in
    plan) printf 'Ubuntu 24.04 x86-64 AVX2; %s GiB swap + %s GiB work; reference %s; artifacts <= %s bytes. No action in plan mode.\n' "$SWAP_GIB" "$WORK_GIB" "$RATTLE_REF" "$MAX_ARTIFACT_BYTES";;
    configure|build|smoke|pack|cleanup) "$1";;
    *) fail 'usage: hosted.sh plan|configure|build|smoke|pack|cleanup';;
esac
