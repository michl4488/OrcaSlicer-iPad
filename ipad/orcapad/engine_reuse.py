# SPDX-License-Identifier: AGPL-3.0-only
"""Reuse a previously checked local XCFramework across Swift-only edits."""
from hashlib import sha256
import json
from pathlib import Path
import shutil
import sys

FRAMEWORK = Path("Prebuilt/OrcaBridgeCore.xcframework")
RECEIPT = "engine-receipt.json"


def checksum(path):
    h = sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def tree(path):
    if path.is_symlink() or not path.is_dir():
        raise ValueError(f"Expected directory {path}")
    files = {}
    for entry in path.rglob("*"):
        if entry.is_symlink():
            raise ValueError(f"Unexpected link {entry}")
        if entry.is_file():
            files[entry.relative_to(path).as_posix()] = checksum(entry)
    if not files:
        raise ValueError(f"Empty directory {path}")
    return files


def key(stage, target, toolchain, pad, core, gmp, mpfr):
    # Run before cache links and compiler products appear in the fresh stage.
    # deps_src is supplied from the verified clean core checkout.
    engine = stage / "upstream/orcaslicer"
    inputs = [target, toolchain, pad, core, checksum(gmp), checksum(mpfr),
              tree(stage / "Bridge"), tree(engine / "src"), tree(engine / "deps/OCCT"),
              checksum(engine / "version.inc")]
    return sha256(json.dumps(inputs, sort_keys=True).encode()).hexdigest()


def record(stage, fingerprint):
    with (stage / RECEIPT).open("x") as f:
        json.dump({"inputs": fingerprint, "files": tree(stage / FRAMEWORK)}, f)


def reuse(stage, fingerprint, prior):
    if (not prior.is_absolute() or prior.is_symlink() or prior.resolve().parent != stage.resolve().parent
            or not prior.name.startswith("client.") or prior.resolve() == stage.resolve()):
        raise ValueError("Select an earlier local client.* directory in the same checkout")
    receipt = json.loads((prior / RECEIPT).read_text())
    if receipt["inputs"] != fingerprint:
        raise ValueError("Engine inputs, slice or toolchain changed")
    source = prior / FRAMEWORK
    if tree(source) != receipt["files"]:
        raise ValueError("The previous XCFramework changed")
    shutil.copytree(source, stage / FRAMEWORK, symlinks=True)
    if tree(stage / FRAMEWORK) != receipt["files"]:
        raise ValueError("Incomplete XCFramework copy")


if __name__ == "__main__":
    action, path, *args = sys.argv[1:]
    stage = Path(path)
    try:
        if action == "key":
            print(key(stage, *args[:4], Path(args[4]), Path(args[5])))
        elif action == "record":
            record(stage, args[0])
        elif action == "reuse":
            reuse(stage, args[0], Path(args[1]))
        else:
            raise ValueError("Unknown action")
    except (OSError, ValueError, KeyError) as error:
        sys.exit(f"iPad Orca engine reuse failed. {error}")
