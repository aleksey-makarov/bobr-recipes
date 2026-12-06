#!/usr/bin/env bash
set -euo pipefail

recipes="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
store="$(mktemp -d)"
trap 'rm -rf -- "${store}"' EXIT
cd -- "${store}"
ln -s -- "${recipes}" bobr-recipes
cat > bobr.ncl <<'EOF'
{ evaluate = (import "bobr-recipes/config.ncl") {} }
EOF
cat > outputs.ncl <<'EOF'
((import "bobr.ncl").evaluate (import "bobr.values.toml" as 'Toml)).outputs
EOF
cat > bobr.values.toml <<EOF
[meta]
work_dir = "${store}"
entry_path = "${store}/bobr.ncl"
EOF

nickel export <<'EOF' | jq -e 'keys == ["bobr", "meta"] and (.bobr | keys == ["build", "publish", "qemu", "repositories"])' >/dev/null
((import "bobr.ncl").evaluate (import "bobr.values.toml" as 'Toml)).config
EOF

nickel export outputs.ncl | jq -e --arg store "${store}" '
  map(.path) == (
    ["request.json", "repo_prepare.sh", "repo_publish.sh", "run-qemu.sh"] | map($store + "/" + .)
  )
  and map(.format) == ["json", "text", "text", "text"]
  and map(.executable) == [null, true, true, true]
  and (.[0] |
    .path == ($store + "/request.json") and .format == "json"
    and (.content |
      .schema == "bobr-request-v7" and .store == $store
      and (has("logs") or has("work") or has("run_id") | not)
      and [.goals[] as $id | .nodes[$id] | .tag == "Source" and (.name | startswith("gzip-src-"))] == [true]
    )
  )
' >/dev/null

cat >> bobr.values.toml <<'EOF'
[bobr.build]
goals = ["zstd_src", "gzip_src"]
[bobr.repositories]
read = ["public", "previous", "potato"]
[bobr.repositories.providers.public]
mappings = false
[bobr.repositories.providers.previous]
content = true
mappings = true
[bobr.repositories.providers.previous.local]
store = "../previous"
transfer = "copy"
[bobr.repositories.providers.potato.remote]
ca_bundle = "keys/potato.pem"
EOF
nickel export outputs.ncl | jq -e --arg store "${store}" '
  .[0].content
  | [.goals[] as $id | .nodes[$id].name | split("-")[:2]] == [["zstd", "src"], ["gzip", "src"]]
  and [.secondaries.providers[] | [.name, .capability]] == [
    ["public", "content"], ["previous", "mappings"], ["previous", "content"],
    ["potato", "mappings"], ["potato", "content"]
  ]
  and .secondaries.providers[2].backend == {
    kind: "local", store: ($store + "/../previous"), transfer: "copy"
  }
  and .secondaries.providers[3].backend.ca_bundle == ($store + "/keys/potato.pem")
' >/dev/null

sed -i 's/\["zstd_src", "gzip_src"\]/["unknown_test_goal"]/' bobr.values.toml
if nickel export outputs.ncl > /dev/null 2> error.log; then
  echo "unexpected success for an unknown goal" >&2
  exit 1
fi
rg --quiet "Unknown build goal 'unknown_test_goal'" error.log

# Exercise the same package set for listing and request generation, with a
# local overlay and a module that picks the custom goal by default.
cat > bobr.ncl <<'EOF'
let Module = import "bobr-recipes/config/lib/module.ncl" in
{
  evaluate = (import "bobr-recipes/config.ncl") {
    overlays = [fun final prev => { custom = prev.gzip_src }],
    modules = [{ config.bobr.build.goals | priority -50 = ["custom"] } | Module],
  },
}
EOF
sed -i '/^goals = /d' bobr.values.toml
"${recipes}/bin/bobr-list-pkgs.sh" | rg '^custom[[:space:]]+gzip-src-' >/dev/null
nickel export outputs.ncl | jq -e '
  .[0].content | [.goals[] as $id | .nodes[$id].name | startswith("gzip-src-")] == [true]
' >/dev/null
