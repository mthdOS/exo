#!/usr/bin/env bash
# Runs each argument as a shell command, all at once. Prints the output of each when it is done, and
# fails when one of them fails.
set -uo pipefail

logs=$(mktemp -d "${TMPDIR:-/tmp}/side-by-side.XXXXXX") || exit 1
pids=()
for i in $(seq $#); do
  (
    start=$SECONDS
    bash -eo pipefail -c "${!i}" > "$logs/$i" 2>&1
    code=$?
    echo "exit $code after $((SECONDS - start))s" >> "$logs/$i"
    exit $code
  ) &
  pids+=($!)
done

failed=0
for i in $(seq $#); do
  wait "${pids[i - 1]}"
  code=$?
  echo "::group::${!i}"
  cat "$logs/$i"
  echo "::endgroup::"
  if [[ $code != 0 ]]; then
    echo "::error::failed with exit code $code: ${!i}"
    failed=1
  fi
done
exit $failed
