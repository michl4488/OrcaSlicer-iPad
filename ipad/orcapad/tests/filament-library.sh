#!/usr/bin/env bash
# SPDX-License-Identifier: AGPL-3.0-only
# Exercise the same staged library as the offline app. Do not write to the checkout.
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
exe="${1:?pass the executable linked with --filament-library, --overhang-import or --editable-project}"
[[ -x "$exe" ]]
work="$(mktemp -d "${TMPDIR:-/tmp}/ipad-filament.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT
bash "$here/stage-profiles.sh" "$work"
mkdir -p "$work/data/user/default"
ln -s "$work/Sources/OrcaPad/Resources/system" "$work/data/system"
"$exe" "$here/desktop/resources" "$work/data"
