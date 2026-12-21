#!/usr/bin/env python3
"""Assemble a fixed allowlist of public files, never the runner workspace or caches."""
from pathlib import Path, PurePath
from tempfile import TemporaryDirectory
import hashlib, json, shutil, subprocess as sp, sys

src, cargo, out, scripts = [Path(p).resolve() for p in sys.argv[1:]]
publish = scripts.parent
out.mkdir(parents=True, exist_ok=True)

def regular_copy(f, d):
    assert f.is_file() and not f.is_symlink(), f
    d.parent.mkdir(parents=True,exist_ok=True)
    shutil.copy2(f,d)

def license_name(p):
    return p.name.upper().startswith(("LICENSE", "NOTICE", "COPYING"))

with TemporaryDirectory(prefix="rattle-bundle-",dir=out) as d:
    root=Path(d)/"rattle-linux-x64"
    root.mkdir()
    regular_copy(src/"rattle/build/rattle",root/"bin/rattle")
    for f in ("compiler-help.txt","compiler.sha256","smoke.txt"):
        regular_copy(out/f,root/f)
    regular_copy(publish/"README.md",root/"README.md")
    regular_copy(scripts/"trusted-smoke.sh",root/"trusted-smoke.sh")
    regular_copy(scripts/"constants.sh",root/"constants.sh")
    gitpaths=sp.check_output(["git","-C",str(src),"ls-files","-z"]).split(b"\0")
    for raw in filter(None,gitpaths):
        relative = Path(raw.decode("utf-8"))
        f = src / relative
        if license_name(relative) and f.is_file() and not f.is_symlink():
            regular_copy(f,root/"notices/upstream"/relative)
    assert (root/"notices/upstream/LICENSE").is_file(), "root license missing"
    registry=cargo/"registry/src"
    if registry.is_dir():
        for crate in registry.glob("*/*"):
            if not crate.is_dir() or crate.is_symlink(): continue
            for f in crate.iterdir():
                if license_name(f) and f.is_file() and not f.is_symlink():
                    dest=root/"notices/cargo"/crate.name/f.name
                    if not dest.exists(): regular_copy(f,dest)
    with (root/"SHA256SUMS").open("w",encoding="utf-8") as index:
        digest=hashlib.file_digest((root/"bin/rattle").open("rb"),"sha256").hexdigest()
        print(digest+"  bin/rattle",file=index)
    artifact = out/"rattle-linux-x64.tar.zst"
    sp.run(["tar","--sort=name","--mtime=@0","--owner=0","--group=0","--numeric-owner",
            "-C",d,"-I","zstd -5 -T2","-cf",str(artifact),root.name],check=True,timeout=150)
    print(f"{artifact.name}: {artifact.stat().st_size} bytes")
