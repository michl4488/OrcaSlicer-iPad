#!/usr/bin/env bash
# SPDX-License-Identifier: AGPL-3.0-only
# Export the desktop JSON tree without desktop artwork or untracked local files.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
stage="${1:?expected a fresh client stage}"
system="$stage/Sources/OrcaPad/Resources/system"
[[ "$stage" = /* && -d "$stage" && ! -e "$system" && ! -L "$system" ]]
core="$(git -C "$here" rev-parse HEAD:ipad/orcapad/desktop)"
mkdir -p "$system"
git -C "$here/desktop" archive "$core" 'resources/profiles/*.json' |
    tar -xf - -C "$system" --strip-components=2
GIT_CEILING_DIRECTORIES="$(cd "$stage/.." && pwd)"
export GIT_CEILING_DIRECTORIES
(cd "$stage" && git apply --no-index --unidiff-zero --whitespace=error "$here/pom.patch")
