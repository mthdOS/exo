#!/usr/bin/env bash
# sandbox-test.sh <target> <cargo arguments> [-- <test arguments>]
# Builds a test program, then runs its ignored tests, which start virtual machines.
set -euo pipefail

target=$1
shift
build=()
while (($#)) && [[ $1 != -- ]]; do
  build+=("$1")
  shift
done
[[ ${1:-} == -- ]] && shift

test=$(
  cargo test --locked --features firecracker "${build[@]}" --no-run --message-format=json-render-diagnostics |
    jq -r --arg target "$target" \
      'select(.reason == "compiler-artifact" and .target.name == $target) | .executable // empty'
)
test -x "$test"

if [[ $EXO_TEST_SANDBOX_BACKEND == firecracker ]]; then
  # Firecracker's jailer needs root. The programs are built as the usual user.
  sudo -n env TMPDIR=/exo-test PATH=/usr/sbin:/usr/bin:/sbin:/bin \
    EXO_TEST_SANDBOX_BACKEND="$EXO_TEST_SANDBOX_BACKEND" \
    EXO_FIRECRACKER_BINARY="$EXO_FIRECRACKER_BINARY" EXO_FIRECRACKER_JAILER="$EXO_FIRECRACKER_JAILER" \
    ${FIRECRACKER_IMAGE:+FIRECRACKER_IMAGE="$FIRECRACKER_IMAGE"} \
    "$test" --ignored --nocapture "$@"
else
  "$test" --ignored --nocapture "$@"
fi
