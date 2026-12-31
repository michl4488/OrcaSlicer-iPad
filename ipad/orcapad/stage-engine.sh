#!/usr/bin/env bash
# SPDX-License-Identifier: AGPL-3.0-only
# Apply the reviewed desktop fixes only to disposable copies of the pinned sources.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
stage="${1:?expected a fresh client stage}"
engine="$here/desktop"
core="$(git -C "$here" rev-parse HEAD:ipad/orcapad/desktop)"
dest="$stage/upstream/orcaslicer"
[[ "$stage" = /* && -d "$stage" && ! -e "$dest" && ! -L "$dest" ]]
[[ "$core" = 3c88cf761ea11187b6b7fb48b2e0dd85ddf8a49a && "$(git -C "$engine" rev-parse HEAD)" = "$core" ]]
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
(cd "$dest" && git apply --no-index --whitespace=error "$here/geometry-fixes.patch" &&
    git apply --no-index --unidiff-zero --whitespace=error "$here/output-fixes.patch" &&
    git apply --no-index --whitespace=error "$here/a1-acceleration.patch")
ln -s "$engine/deps_src" "$dest/deps_src"
