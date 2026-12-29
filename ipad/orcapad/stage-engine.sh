#!/usr/bin/env bash
# SPDX-License-Identifier: AGPL-3.0-only
# Apply the reviewed desktop fixes only to disposable copies of the pinned sources.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
stage="${1:?expected a fresh client stage}"
pad="$here/upstream"
engine="$pad/upstream/orcaslicer"
core="$(git -C "$pad" rev-parse HEAD:upstream/orcaslicer)"
dest="$stage/upstream/orcaslicer"
[[ "$stage" = /* && -d "$stage" && ! -e "$dest" && ! -L "$dest" ]]
[[ "$core" = 74449c731fb5ebcbb13dd950aa2016feef83a76c && "$(git -C "$engine" rev-parse HEAD)" = "$core" ]]
mkdir -p "$stage/upstream"
mkdir "$dest"
git -C "$engine" archive "$core" src version.inc deps/OCCT | tar -xf - -C "$dest"
# fetch-occt.sh reads both files from the staged engine, even on a cold runner.
for input in 0001-BRepMesh-seam-pcurve-selection.patch OCCT.cmake; do
    if [[ ! -s "$dest/deps/OCCT/$input" || ! -r "$dest/deps/OCCT/$input" ]]; then
        echo "Missing or empty staged OCCT input: deps/OCCT/$input" >&2
        exit 1
    fi
done
export GIT_CEILING_DIRECTORIES="$stage"
(cd "$dest" && git apply --no-index --whitespace=error "$here/desktop-fixes.patch" &&
    git apply --no-index --whitespace=error "$here/geometry-fixes.patch" &&
    git apply --no-index --unidiff-zero --whitespace=error "$here/output-fixes.patch" &&
    git apply --no-index --whitespace=error "$here/support-fixes.patch" &&
    git apply --no-index --whitespace=error "$here/belt-origin.patch" &&
    git apply --no-index --whitespace=error "$here/belt-limits.patch" &&
    git apply --no-index --whitespace=error "$here/a1-acceleration.patch")
ln -s "$engine/deps_src" "$dest/deps_src"
