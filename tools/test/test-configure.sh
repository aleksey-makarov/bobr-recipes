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
((import "bobr.ncl").evaluate (import "bobr.values.ncl")).outputs
EOF
cat > bobr.values.ncl <<EOF
{
  meta.work_dir = "${store}",
  meta.entry_path = "${store}/bobr.ncl",
}
EOF

nickel export <<'EOF' | jq -e 'keys == ["bobr", "meta"] and (.bobr | keys == ["build", "publish", "qemu", "repositories"])' >/dev/null
((import "bobr.ncl").evaluate (import "bobr.values.ncl")).config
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

cat >> bobr.values.ncl <<'EOF'
& {
  bobr.build.goals = ["zstd_src", "gzip_src"],
  bobr.build.limits.per_host = [{ host = "example.org", limit = 2 }],
  bobr.repositories = {
    read = ["public", "previous", "potato", "team"],
    providers.public.mappings = false,
    providers.local = [{
      name = "previous",
      content = true,
      mappings = true,
      store = "../previous",
      transfer = "copy",
    }],
    providers.potato.remote.ca_bundle = "keys/potato.pem",
    providers.remote = [{
      name = "team",
      content = true,
      master_url = "https://repo.example/bobr/master",
      trusted_keys = ["keys/team.pem"],
    }],
  },
}
EOF
nickel export outputs.ncl | jq -e --arg store "${store}" '
  .[0].content
  | [.goals[] as $id | .nodes[$id].name | split("-")[:2]] == [["zstd", "src"], ["gzip", "src"]]
  and .limits == {per_host: {"example.org": 2}}
  and [.secondaries.providers[] | [.name, .capability]] == [
    ["public", "content"], ["previous", "mappings"], ["previous", "content"],
    ["potato", "mappings"], ["potato", "content"], ["team", "content"]
  ]
  and .secondaries.providers[2].backend == {
    kind: "local", store: ($store + "/../previous"), transfer: "copy"
  }
  and .secondaries.providers[3].backend.ca_bundle == ($store + "/keys/potato.pem")
  and .secondaries.providers[5].backend == {
    kind: "remote", master_url: "https://repo.example/bobr/master", trusted_keys: [$store + "/keys/team.pem"]
  }
' >/dev/null

sed -i 's/\["zstd_src", "gzip_src"\]/["unknown_test_goal"]/' bobr.values.ncl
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
sed -i '/^  bobr\.build\.goals = /d' bobr.values.ncl
"${recipes}/bin/bobr-list-pkgs.sh" | rg '^custom[[:space:]]+gzip-src-' >/dev/null
nickel export outputs.ncl | jq -e '
  .[0].content | [.goals[] as $id | .nodes[$id].name | startswith("gzip-src-")] == [true]
' >/dev/null
