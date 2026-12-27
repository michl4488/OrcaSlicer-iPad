#!/usr/bin/env bash
# SPDX-License-Identifier: AGPL-3.0-only
# iPad Orca integration, 2026-12-26. See ../AUTHORS.md.
set -euo pipefail
log="$(mktemp "${TMPDIR:-/tmp}/ipad-deps.XXXXXXXX")"
trap 'rm -f "$log"' EXIT
export LC_ALL=C
for attempt in 1 2 3; do
    # A separate shell keeps errexit active inside the upstream fetch function.
    if "$BASH" -euo pipefail -s -- "$1" >"$log" 2>&1 <<'FETCH'
source "$1"
engine_fetch_deps
FETCH
    then
        echo "iPad Orca: bridge dependencies ready"
        exit 0
    else
        status=$?
    fi
    tail -n 12 "$log" >&2
    if [ "$attempt" -eq 3 ] || [ "$status" -gt 128 ] ||
       ! tail -n 1 "$log" | grep -Eiq 'Could not resolve host|Failed to connect|Connection (timed out|reset)|Operation timed out|requested URL returned error: (502|503|504)'; then
        exit "$status"
    fi
    echo "iPad Orca: transient download failure, retrying bridge dependencies" >&2
    sleep "$((attempt * 5))"
done
