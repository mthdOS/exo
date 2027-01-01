#!/usr/bin/env bash
# Prepares a CI machine for cargo, and makes a saved `target` folder usable in a new checkout.
set -euo pipefail

# The content of every file at the time of the build, kept with the build.
built_from=target/built-from

has() { command -v "$1" > /dev/null; }

install_package() {
  dpkg -s "$1" > /dev/null 2>&1 && return
  # A stalled mirror is given up after 10 seconds and tried again. Only Ubuntu's own list is updated,
  # because the other lists on the machine take minutes on a bad day.
  local apt=(sudo apt-get -qq -o Acquire::Retries=3 -o Acquire::http::Timeout=10 -o Acquire::https::Timeout=10)
  local install=("${apt[@]}" install -y --no-install-recommends "$1")
  "${install[@]}" > /dev/null 2>&1 && return
  "${apt[@]}" -o Dir::Etc::sourcelist=/etc/apt/sources.list.d/ubuntu.sources -o Dir::Etc::sourceparts=- update
  "${install[@]}" > /dev/null
}

install_nextest() {
  local version=0.9.155 target sha256 archive
  case "$(uname -s)-$(uname -m)" in
    Linux-aarch64)
      target=aarch64-unknown-linux-gnu
      sha256=5465383920850ab756b0f60e7fabac597413be404d0dc06eb1019553d8f579e5
      ;;
    Linux-x86_64)
      target=x86_64-unknown-linux-gnu
      sha256=57a03a92e0777006803c182d1008645f63970ee1a6ccba205f06ae9971d3ded3
      ;;
    Darwin-*)
      target=universal-apple-darwin
      sha256=af610191a52cf5a939385b49f5bdb2eea2800235a19ec71ea2a0e4e34fe0fec2
      ;;
  esac
  archive=$(mktemp "${TMPDIR:-/tmp}/nextest.XXXXXX")
  curl -fsSL --retry 3 -o "$archive" \
    "https://github.com/nextest-rs/nextest/releases/download/cargo-nextest-$version/cargo-nextest-$version-$target.tar.gz"
  echo "$sha256  $archive" | shasum -a 256 -c - > /dev/null
  mkdir -p ~/.nextest
  tar -xzf "$archive" -C ~/.nextest
  echo "$HOME/.nextest" >> "$GITHUB_PATH"
}

# cargo compiles a package again when one of its files is newer than the build, and in a new checkout
# every file is. Files with the same content as in the build get an old date, so that only the
# others count as changed.
date_unchanged_files() {
  [[ -f $built_from ]] || return 0
  comm -12 <(git ls-files --stage | sort) <(sort "$built_from") | cut -f 2 | tr '\n' '\0' |
    xargs -0 -r touch -t 200001010000
  echo "Changed since the saved build:"
  comm -23 <(git ls-files --stage | sort) <(sort "$built_from") | cut -f 2 | head -50
}

case "$1" in
  prepare)
    shift
    cargo clippy --version 2> /dev/null ||
      rustup toolchain install "$RUSTUP_TOOLCHAIN" --profile minimal --component clippy,rustfmt
    for need in "$@"; do
      case "$need" in
        dbus) install_package libdbus-1-dev ;;
        # On ARM, Rust links with a linker that is much slower. Programs for x86 get a fast one already.
        mold)
          install_package mold
          echo "CARGO_TARGET_AARCH64_UNKNOWN_LINUX_GNU_RUSTFLAGS=-Clink-arg=-fuse-ld=mold" >> "$GITHUB_ENV"
          ;;
        nextest) has cargo-nextest || install_nextest ;;
        wasm) rustup target add wasm32-unknown-unknown ;;
        *) echo "rust.sh: unknown need: $need" >&2; exit 2 ;;
      esac
    done
    date_unchanged_files
    ;;
  before-save)
    git ls-files --stage > "$built_from"
    ;;
  *)
    echo "usage: $0 prepare [dbus|mold|nextest|wasm]... | before-save" >&2
    exit 2
    ;;
esac
