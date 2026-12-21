# Rattle research lab on a free GitHub-hosted runner

A manual, single-run bootstrap of the pinned public Anthropic Rattle sources. For local research with trusted inputs only. No user projects, third-party compiler binaries, releases, GitHub Pages, telemetry, secrets, or runner caches are needed.

## Run once
Put this template in a dedicated **public** GitHub repository, never a repository with anything private in its history. Review what will be public first: templates, logs and downloadable artifacts are not private. On the default branch open **Actions → Build Rattle research lab → Run workflow**. Use the standard `ubuntu-24.04` runner only; the workflow blocks non-public repositories and non-default branches. No larger/paid fallback. Use the Free plan without paid overage and check its artifact storage before running. Keep at most one lab artifact; download it and let it expire before rerunning. Native GitHub Artifacts are the only destination.

Success means clean official bootstrap at `3237c1496bb7566637d2bacf51c67d8c984d4e56`, equal stage 4/5 compiler binaries, expected independent reference digest, successful compiler help, and a real proved build/run of upstream `cat` with an exact synthetic XYZ file. It is a compiler smoke test, not a Rattle speed/mesh/render benchmark or a formal claim about the compiler binary.

## Reuse the resulting compiler
Download **rattle-linux-x64** from the successful run while the one-day retention is active. GitHub's artifact zip contains `rattle-linux-x64.tar.zst` and its checksum. On trusted Linux x86-64 with AVX2:

    sha256sum -c rattle-linux-x64.tar.zst.sha256
    tar --zstd --extract --file=rattle-linux-x64.tar.zst
    cd rattle-linux-x64
    sha256sum -c SHA256SUMS
    ./bin/rattle --help

The compiler works on this platform. The archive is not a full offline development kit or a macOS/Windows/iPhone app. To actually compile the example or your own trusted Rattle programs, get the same pinned source and official Bazelisk, which fetches the pinned Bazel and standard dependencies as appropriate. Do not hand untrusted code to it.

    git init rattle-upstream
    git -C rattle-upstream fetch --depth=1 https://github.com/anthropics/rattle.git 3237c1496bb7566637d2bacf51c67d8c984d4e56
    git -C rattle-upstream checkout --detach FETCH_HEAD
    test "$(git -C rattle-upstream rev-parse HEAD)" = 3237c1496bb7566637d2bacf51c67d8c984d4e56
    install -D -m 755 bin/rattle rattle-upstream/rattle/build/rattle
    bash trusted-smoke.sh rattle-upstream

For editing or language usage, consult the [upstream Rattle guide](https://github.com/anthropics/rattle/blob/3237c1496bb7566637d2bacf51c67d8c984d4e56/rattle/docs/GUIDE.md). Check the source of any program you compile.

## Resources and evidence
- [GitHub standard public runners](https://docs.github.com/en/actions/reference/runners/github-hosted-runners) list 4 vCPUs, 16 GB RAM and 14 GB SSD for Linux x64. [Job limit](https://docs.github.com/en/actions/reference/limits) is 6 hours. The lab **requires an observed 50 GiB free on the runner's /mnt filesystem**, because the job needs an isolated 24 GiB swap file plus 26 GiB for workspace and smoke test. The advertised 14 GB alone does not satisfy this; /mnt capacity may change. No OS packages are removed or security settings modified; only the job's own swap file is created/activated and cleaned. Existing swap is not disabled.
- [Official Rattle build steps](https://github.com/anthropics/rattle/blob/3237c1496bb7566637d2bacf51c67d8c984d4e56/rattle/README.md#building-from-source) cite roughly 4–6 hours on 12 cores/32 GiB, not a small-runner guarantee. [Issue #13](https://github.com/anthropics/rattle/issues/13) reports 239 min on a 4-vCPU hosted runner, ~15 GiB physical memory + 24 GiB swap. The [public run](https://github.com/CS21B043/rattle-bench/actions/runs/50370021049) and its job API show a successful run of about 4h 1m, including artifact upload. The specific RAM/swap, digest and stage equality are reported in the issue; the hosted detailed log view required sign-in during this review. Their pipeline uses a community restartable script and up to six jobs; this template never executes it, never uses its outputs, and makes one attempt with upstream's own script. If time or disk is insufficient, the job stops rather than switching to paid resources.
- The [GitHub Free allowance](https://docs.github.com/en/billing/concepts/product-billing/github-actions) includes 500 MB of artifact storage. Public standard-runner time is free, but storage is separate. This template uploads one toolkit capped at 100 MiB compressed (plus a checksum and GitHub wrapper), with one-day retention and no progress archives/caches. An account already over quota may still be blocked.
- The compiler SHA-256 is a reference from independent public rebuilds at that exact revision, not an official binary release signature. [Upstream warns](https://github.com/anthropics/rattle/tree/3237c1496bb7566637d2bacf51c67d8c984d4e56) the compiler is a research preview and not security-audited. The matching compiler artifact does not authorize compiling untrusted material.

Local, static validation of the template is distinct from the real hosted build and smoke. A run that times out, fails its checks, or cannot package the result publishes no compiler artifact.
