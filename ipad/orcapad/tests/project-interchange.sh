#!/usr/bin/env bash
# SPDX-License-Identifier: AGPL-3.0-only
# Use a trusted local OrcaSlicer CLI. No user projects, slicing or printer access.
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
bridge="$(realpath "${1:?pass the executable linked with --editable-project}")"
desktop="$(realpath "${2:?pass a local OrcaSlicer 2.5.4 CLI or wrapper}")"
[[ -x "$bridge" && -x "$desktop" ]]
work="$(mktemp -d "${TMPDIR:-/tmp}/ipad-exchange.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT
pin="$(git -C "$here" rev-parse HEAD:ipad/orcapad/upstream)"
git -C "$here/upstream" archive "$pin" Sources/OrcaPad/Resources/system/{BBL,OrcaFilamentLibrary}{,.json} |
    tar -xf - -C "$work"
cd "$work"
git apply --no-index --unidiff-zero --whitespace=error "$here/pom.patch"
mkdir home desktop
mkdir -m 700 runtime
export XDG_RUNTIME_DIR="$work/runtime"
export HOME="$work/home" XDG_CONFIG_HOME="$work/home/.config" XDG_CACHE_HOME="$work/home/.cache"
export XDG_DATA_HOME="$work/home/.local/share"
"$desktop" --help >help.txt
grep -qx 'OrcaSlicer-2\.5\.4:' help.txt || { echo "Expected OrcaSlicer 2.5.4" >&2; exit 1; }

exercise() {
    local dir="$work/$1"
    shift
    mkdir -p "$dir/user/default"
    ln -s "$work/Sources/OrcaPad/Resources/system" "$dir/system"
    "$bridge" "$here/upstream/Sources/OrcaPad/Resources" "$dir" "$@"
}
resave() {
    "$desktop" --orient 0 --arrange 0 --export-3mf "$2" --outputdir "$work/desktop" "$work/$1"
    [[ -s "$work/desktop/$2" ]]
}

exercise source
resave source/project.3mf original.3mf
exercise edit "$work/desktop/original.3mf"
resave edit/recovery.3mf edited.3mf
exercise verify "$work/desktop/original.3mf" "$work/desktop/edited.3mf"
echo "Desktop 2.5.4 and host bridge exchanged the original and edited projects."
