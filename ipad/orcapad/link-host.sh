#!/usr/bin/env bash
# SPDX-License-Identifier: AGPL-3.0-only
# Reuse the archive, flags and link dependencies from OrcaPad's host contracts.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
bridge="$here/upstream/Bridge"
archive="$bridge/build-host/libengine-host.a"
output="${1:?expected a new absolute output path}"
[[ "$(uname -s)" == Linux && "$(uname -m)" == x86_64 && "$output" == /* && ! -e "$output" ]]
[[ -z "${ORCAPAD_HOST_SANITIZE:-}" ]] || { echo "Use a clean Release build" >&2; exit 1; }
[[ -s "$archive" && -x "$bridge/build-host/contract_tests" ]] || {
    echo "Run bash ipad/orcapad/build.sh host first" >&2
    exit 1
}
[[ "$(git -C "$bridge/cache/oneTBB" rev-parse HEAD)" == f1862f38f83568d96e814e469ab61f88336cc595 ]]
ar t "$archive" | grep -F 'oneTBB_src_tbb_task_dispatcher.cpp.o' >/dev/null
# Read only literal library switches from the pinned contract link command.
libs=()
while IFS= read -r lib; do
    libs+=("$lib")
done < <(sed -n '/^"\$CXX".*"\$HOST_ARCHIVE"/,/^file "\$OUT"/p' "$bridge/build-host-tests.sh" |
         grep -oE -- '-l[A-Za-z0-9_]+')
[[ " ${libs[*]} " == *" -lTKXDESTEP "* && " ${libs[*]} " == *" -latomic "* ]]
"${CXX:-clang++}" -std=c++17 -O2 -DNDEBUG -D__TBB_RESUMABLE_TASKS=0 \
    -I"$bridge/engine-cxx" -I"$bridge/cache/oneTBB/include" \
    "$here/measure.cpp" "$archive" "${libs[@]}" -o "$output"
