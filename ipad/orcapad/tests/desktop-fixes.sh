#!/usr/bin/env bash
# SPDX-License-Identifier: AGPL-3.0-only
# Disposable offline regression data for the targeted host executable.
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
exe="${1:?pass the executable linked with --desktop-fixes}"
[[ -x "$exe" ]]
work="$(mktemp -d "${TMPDIR:-/tmp}/ipad-orca-regression.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT
res="$work/Sources/OrcaPad/Resources"
bash "$here/stage-profiles.sh" "$work"
for mode in profiles raft mini; do
    mkdir -p "$work/$mode/user/default"
    ln -s "$res/system" "$work/$mode/system"
    "$exe" "$mode" "$res" "$work/$mode"
done
