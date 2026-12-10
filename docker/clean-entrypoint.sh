#!/bin/sh
set -eu
# Keep a parent to forward container stop signals to the sandbox server.
/main &
main_pid=$!
trap 'interrupted=1; kill -TERM "$main_pid" 2>/dev/null || true' TERM
trap 'interrupted=1; kill -INT "$main_pid" 2>/dev/null || true' INT
set +e
while true; do
    interrupted=0
    wait "$main_pid"
    status=$?
    if [ "$interrupted" -eq 0 ]; then
        break
    fi
done
exit "$status"
