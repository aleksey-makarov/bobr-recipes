#!/usr/bin/env bash

# List goal attributes, recipe names, and builder tags without lowering recipes.
set -euo pipefail

script_path="$(readlink -f "${BASH_SOURCE[0]}")"
recipes_root="$(cd "$(dirname "${script_path}")/.." && pwd)"

if [[ "$#" -gt 1 ]]; then
  echo "usage: ${0##*/} [ENTRY.ncl]" >&2
  exit 2
fi

nickel_path() {
  jq -rn --arg path "$1" '$path | @json | split("%") | join("\\%")'
}

if [[ "$#" -eq 1 || -e bobr.ncl ]]; then
  entry="$(realpath -e -- "${1:-bobr.ncl}")"
  entry="$(nickel_path "${entry}")"
  pkgs_expr="((import ${entry}).evaluate {}).package_set"
else
  package_set="$(nickel_path "${recipes_root}/bobrpkgs.ncl")"
  pkgs_expr="(import ${package_set}) []"
fi

nickel export --format raw <<EOF_LIST
let pkgs = ${pkgs_expr} in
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
