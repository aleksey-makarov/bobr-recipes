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

nickel export <<'EOF' | jq -e '
  keys == ["bobr", "meta"]
  and (.bobr | keys == ["build", "qemu", "repositories"])
  and .bobr.qemu == "plain"
  and .bobr.repositories == {local: [], use: []}
' >/dev/null
((import "bobr.ncl").evaluate (import "bobr.values.ncl")).config
EOF

nickel export outputs.ncl | jq -e --arg store "${store}" '
  map(.path) == (
    ["request.json", "run-qemu.sh"] | map($store + "/" + .)
  )
  and map(.format) == ["json", "text"]
  and map(.executable) == [null, true]
  and (.[0] |
    .path == ($store + "/request.json") and .format == "json"
    and (.content |
      .schema == "bobr-request-v7" and .store == $store
      and .progress == {mode: "auto"}
      and .secondaries.providers == []
      and (has("logs") or has("work") or has("run_id") | not)
      and [.goals[] as $id | .nodes[$id] | .tag == "Source" and (.name | startswith("gzip-src-"))] == [true]
    )
  )
' >/dev/null

nickel export <<'EOF' | jq -e '. == [{mode: "summary"}, {mode: "fixed", max_lines: 8}]' >/dev/null
let evaluate = (import "bobr.ncl").evaluate in
let profile = import "bobr.values.ncl" in
[0, 5]
|> std.array.map (fun rows =>
  let result = evaluate (profile & { bobr.build.progress_rows = 'Some rows }) in
  (std.array.first result.outputs).content.progress
)
EOF

cat >> bobr.values.ncl <<'EOF'
& {
  bobr.build.goals = ["zstd_src", "gzip_src"],
  bobr.build.limits.per_host = [{ host = "example.org", limit = 2 }],
  bobr.repositories = {
    local = [{
      name = "previous",
      store = "../previous",
      transfer = "copy",
    }],
    use = [
      { name = "previous", content = false },
      { mappings = false },
      { name = "potato" },
      { name = "previous", mappings = false },
    ],
  },
}
EOF
nickel export outputs.ncl | jq -e --arg store "${store}" '
  .[0].content
  | [.goals[] as $id | .nodes[$id].name | split("-")[:2]] == [["zstd", "src"], ["gzip", "src"]]
  and .limits == {per_host: {"example.org": 2}}
  and (
    [$store + "/bobr-recipes/config/remotes/signing-key-1.pub.pem"] as $keys
    | {kind: "local", store: ($store + "/../previous")} as $local
    | {kind: "remote", master_url: "https://192.168.0.169:7070/bobr/master", trusted_keys: $keys,
        ca_bundle: ($store + "/bobr-recipes/config/remotes/local-repository-ca.cert.pem")} as $potato
    | .secondaries.providers == [
        {name: "previous", capability: "mappings", backend: $local},
        {name: "public", capability: "content", backend: {
          kind: "remote", master_url: "https://bobr.nbg1.your-objectstorage.com/master", trusted_keys: $keys
        }},
        {name: "potato", capability: "mappings", backend: $potato},
        {name: "potato", capability: "content", backend: $potato},
        {name: "previous", capability: "content", backend: ($local + {transfer: "copy"})}
      ]
  )
' >/dev/null
test -f bobr-recipes/config/remotes/signing-key-1.pub.pem
test -f bobr-recipes/config/remotes/local-repository-ca.cert.pem

check_invalid_selection() {
  local selection="$1" message="$2"
  if nickel export >/dev/null 2> error.log <<EOF
let values = (import "bobr.values.ncl") & { bobr.repositories.use | force = ${selection} } in
let result = (import "bobr.ncl").evaluate values in
(std.array.first result.outputs).content.secondaries.providers
EOF
  then
    printf 'unexpected success for provider selection %s\n' "${selection}" >&2
    exit 1
  fi
  rg --quiet --fixed-strings -- "${message}" error.log
}
check_invalid_selection '[{ name = "unknown" }]' "Unknown secondary provider 'unknown'"
check_invalid_selection '[{ mappings = false, content = false }]' "must enable mappings, content, or both"
check_invalid_selection '[{}, { content = false }]' "selected more than once for mappings"
check_invalid_selection '[{ mappings = false }, {}]' "selected more than once for content"

sed -i 's/\["zstd_src", "gzip_src"\]/["unknown_test_goal"]/' bobr.values.ncl
if nickel export outputs.ncl > /dev/null 2> error.log; then
  echo "unexpected success for an unknown goal" >&2
  exit 1
fi
rg --quiet "Unknown build goal 'unknown_test_goal'" error.log

# Exercise the same package set for listing and request generation, with a
# local overlay, a custom default goal, and a registered remote.
cat > bobr.ncl <<'EOF'
let Module = import "bobr-recipes/config/lib/module.ncl" in
let register = import "bobr-recipes/config/remotes/remote.ncl" in
{
  evaluate = (import "bobr-recipes/config.ncl") {
    overlays = [fun final prev => { custom = prev.gzip_src }],
    modules = [
      { config.bobr.build.goals | priority -50 = ["custom"] } | Module,
      register {
        name = "team",
        host = "2001:db8::1",
        port = 8443,
        bucket = "team-bobr",
        region = "team",
        data_addressing = 'PathStyle,
        trusted_keys = ["keys/team.pem"],
      },
    ],
  },
}
EOF
sed -i '/^  bobr\.build\.goals = /d' bobr.values.ncl
"${recipes}/bin/bobr-list-pkgs.sh" | rg '^custom[[:space:]]+gzip-src-' >/dev/null
nickel export <<'EOF' | jq -e --arg store "${store}" '
  [.goals[] as $id | .nodes[$id].name | startswith("gzip-src-")] == [true]
  and .secondaries.providers == [{name: "team", capability: "content", backend: {
    kind: "remote", master_url: "https://[2001:db8::1]:8443/team-bobr/master", trusted_keys: [$store + "/keys/team.pem"]
  }}]
' >/dev/null
let values = (import "bobr.values.ncl") & {
  bobr.repositories.use | force = [{ name = "team", mappings = false }],
} in
let result = (import "bobr.ncl").evaluate values in
(std.array.first result.outputs).content
EOF
