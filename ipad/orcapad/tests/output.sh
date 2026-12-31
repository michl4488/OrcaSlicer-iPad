#!/usr/bin/env bash
# SPDX-License-Identifier: AGPL-3.0-only
# Export only into an isolated Linux test directory. No printer access.
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
exe="${1:?pass the executable linked with --output, --support or --belt}"
[[ -x "$exe" ]]
work="$(mktemp -d "${TMPDIR:-/tmp}/ipad-output.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT
res="$here/desktop/resources"
mkdir -p "$work/user/default" "$work/system"
ln -s "$res"/profiles/{BBL,IdeaFormer,OrcaFilamentLibrary}{,.json} "$work/system/"
"$exe" "$res" "$work"
