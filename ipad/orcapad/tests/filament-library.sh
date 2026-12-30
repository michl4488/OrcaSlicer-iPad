#!/usr/bin/env bash
# SPDX-License-Identifier: AGPL-3.0-only
# Exercise the same staged library as the offline app. Do not write to the checkout.
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
exe="${1:?pass the executable linked with --filament-library, --overhang-import or --editable-project}"
[[ -x "$exe" ]]
work="$(mktemp -d "${TMPDIR:-/tmp}/ipad-filament.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT
pin="$(git -C "$here" rev-parse HEAD:ipad/orcapad/upstream)"
git -C "$here/upstream" archive "$pin" Sources/OrcaPad/Resources/system/{BBL,Prusa,OrcaFilamentLibrary}{,.json} |
    tar -xf - -C "$work"
(cd "$work" && git apply --no-index --unidiff-zero --whitespace=error "$here/pom.patch")
mkdir -p "$work/data/user/default"
ln -s "$work/Sources/OrcaPad/Resources/system" "$work/data/system"
"$exe" "$here/upstream/Sources/OrcaPad/Resources" "$work/data"
