#!/usr/bin/env bash

# Runs the complete standalone check suite used by bobr-recipes CI.

set -euo pipefail

usage() {
  cat <<'EOF'
Usage: tools/check.sh

Check formatting, shell scripts, request configuration, recipe
contracts, synthetic source preparation, and store-comparison behavior.
EOF
}

case "$#" in
  0) ;;
  1)
    case "$1" in
    -h | --help)
      usage
      exit 0
      ;;
    *)
      usage >&2
      exit 2
      ;;
    esac
    ;;
  *)
    usage >&2
    exit 2
    ;;
esac

script_path="$(readlink -f "${BASH_SOURCE[0]}")"
repository_path="$(cd "$(dirname "${script_path}")/.." && pwd)"
cd "${repository_path}"

for command in git jq nickel patch python3 rg shellcheck tar \
  "${BOBR_FSOBJ_HASH:-bobr-fsobj-hash}"; do
  if ! command -v "${command}" >/dev/null 2>&1; then
    echo "check.sh: required tool not found on PATH: ${command}" >&2
    exit 1
  fi
done

step() { printf '==> %s\n' "$*" >&2; }

step "nickel formatting"
tools/format.sh --check

step "shell scripts"
mapfile -d '' shell_files < <(git ls-files -z -- '*.sh')
shellcheck "${shell_files[@]}"

step "request configuration"
tools/test/test-configure.sh

step "repository administration scripts"
tools/test/test-bobr-repo-script.sh

step "recipe contracts"
tools/test/test-recipe-contract.sh

step "recipe overlays"
tools/test/test-recipe-overlays.sh

step "public archive Sources"
tools/test/test-public-sources.sh

step "libclc Source family"
tools/test/test-libclc-source.sh

step "Mesa Source family"
tools/test/test-mesa-source.sh

step "tzdata Source family"
tools/test/test-tzdata-sources.sh

step "SQLite Source"
tools/test/test-sqlite-source.sh

step "systemd Source family"
tools/test/test-systemd-sources.sh

step "Perl Source family"
tools/test/test-perl-sources.sh

step "Python Source family"
tools/test/test-python-sources.sh

step "Cargo Source families"
tools/test/test-cargo-sources.sh

step "Linux Source family"
tools/test/test-linux-sources.sh

step "Linux build script"
tools/test/test-linux-build-script.sh

step "QEMU runners"
tools/test/test-qemu-runners.sh

step "synthetic source preparation"
tools/test/test-synthetic-common.sh

step "guest console protocol"
python3 tools/test/test-bobr-agent-exec-guest.py

step "store comparison"
python3 tools/test/test-bobr-compare-stores.py
