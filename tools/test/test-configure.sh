#!/usr/bin/env bash
set -euo pipefail

recipes="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
store="$(mktemp -d)"
trap 'rm -rf -- "${store}"' EXIT
cd -- "${store}"
ln -s -- "${recipes}" bobr-recipes
cat > configure.ncl <<'EOF'
{ evaluate = (import "bobr-recipes/configure.ncl") {} }
EOF
cat > outputs.ncl <<'EOF'
((import "configure.ncl").evaluate (import "configure.values.toml" as 'Toml)).outputs
EOF
cat > configure.values.toml <<EOF
[meta]
work_dir = "${store}"
entry_path = "${store}/configure.ncl"
EOF

nickel export outputs.ncl | jq -e --arg store "${store}" '
  length == 1
  and (.[0] |
    .path == ($store + "/request.json") and .format == "json"
    and (.content |
      .schema == "bobr-request-v7" and .store == $store
      and (has("logs") or has("work") or has("run_id") | not)
      and [.goals[] as $id | .nodes[$id] | .tag == "Source" and (.name | startswith("gzip-src-"))] == [true]
    )
  )
' >/dev/null

cat >> configure.values.toml <<'EOF'
[build]
goals = ["zstd_src", "gzip_src"]
EOF
nickel export outputs.ncl | jq -e '
  .[0].content | [.goals[] as $id | .nodes[$id].name | split("-")[:2]] == [["zstd", "src"], ["gzip", "src"]]
' >/dev/null

sed -i 's/\["zstd_src", "gzip_src"\]/["unknown_test_goal"]/' configure.values.toml
if nickel export outputs.ncl > /dev/null 2> error.log; then
  echo "unexpected success for an unknown goal" >&2
  exit 1
fi
rg --quiet "Unknown build goal 'unknown_test_goal'" error.log
