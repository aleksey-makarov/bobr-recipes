#!/usr/bin/env bash

# List the base package set without loading a store configuration.
set -euo pipefail

if [[ "$#" -ne 0 ]]; then
  echo "usage: ${0##*/}" >&2
  exit 2
fi

script_path="$(readlink -f "${BASH_SOURCE[0]}")"
cd -- "$(dirname "${script_path}")/.."

nickel export --format raw <<'EOF_LIST'
let pkgs = (import "bobrpkgs.ncl") [] in
let attrs = std.array.sort std.string.compare (std.record.fields pkgs) in
std.string.join "\n" (
  std.array.map
    (fun attr =>
      let node = std.record.get attr pkgs in
      let tag = if std.record.has_field "tag" node then node.tag else "?" in
      "%{attr}\t%{node.name}\t%{tag}")
    attrs
) ++ "\n"
EOF_LIST
