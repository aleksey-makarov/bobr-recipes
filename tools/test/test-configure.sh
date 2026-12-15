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
((import "bobr.ncl").evaluate (import "bobr.values.ncl")).meta.outputs
EOF
cat > bobr.values.ncl <<EOF
{
  meta.work_dir = "${store}",
  meta.entry_path = "${store}/bobr.ncl",
}
EOF

nickel export <<'EOF' | jq -e '
  keys == ["bobr", "meta"]
  and (.bobr | keys == ["build", "providers", "qemu"])
  and .bobr.build.goals == ["qemu_gnome_image", "initrd", "linux_bzimage"]
  and .bobr.qemu == "gnome"
  and .bobr.providers == true
' >/dev/null
let cfg = (import "bobr.ncl").evaluate (import "bobr.values.ncl") in
std.record.remove "bobr" cfg & {
  bobr = std.record.remove "providers" cfg.bobr & {
    providers = cfg.bobr.providers == ['Remote { name = "public", mappings = true, content = true }],
  },
}
EOF

nickel export <<'EOF' | jq -e --arg store "${store}" '
  keys == ["repo-public.sh", "request", "run_qemu"]
  and (.["repo-public.sh"] |
    .path == ($store + "/repo-public.sh") and .format == "Text" and .executable == true
  )
  and (.run_qemu |
    .path == ($store + "/run-qemu.sh") and .format == "Text" and .executable == true
  )
  and (.request |
    .path == ($store + "/request.json") and .format == "Json" and .executable == null
    and (.content |
      .schema == "bobr-request-v8" and .store == $store
      and .progress == {mode: "auto"}
      and [.secondaries.providers[] | [.name, .capability]] == [["public", "mappings"], ["public", "content"]]
      and (has("logs") or has("work") or has("run_id") | not)
      and [.goals[] as $id | .nodes[$id] | .tag == "Source" and (.name | startswith("gzip-src-"))] == [true]
    )
  )
' >/dev/null
let values = (import "bobr.values.ncl") & { bobr.build.goals = ["gzip_src"] } in
((import "bobr.ncl").evaluate values).meta.outputs
EOF

nickel export <<'EOF' | jq -e '
  keys == ["request", "run_qemu"] and .request.content.secondaries.providers == []
' >/dev/null
let values = (import "bobr.values.ncl") & {
  bobr.build.goals = ["gzip_src"],
  bobr.providers = [],
} in
let result = (import "bobr.ncl").evaluate values in
result.meta.outputs
EOF

nickel export <<'EOF' | jq -e '
  . == [{mode: "summary"}, {mode: "fixed", max_lines: 4}, {mode: "fixed", max_lines: 8}]
' >/dev/null
let evaluate = (import "bobr.ncl").evaluate in
let profile = (import "bobr.values.ncl") & { bobr.build.goals = ["gzip_src"] } in
['Summary, 'Fixed 1, 'Fixed null]
|> std.array.map (fun progress =>
  let result = evaluate (profile & { bobr.build.progress = progress }) in
  result.meta.outputs.request.content.progress
)
EOF

if nickel export >/dev/null 2> error.log <<'EOF'
let values = (import "bobr.values.ncl") & { bobr.build.progress = 'Fixed 0 } in
let result = (import "bobr.ncl").evaluate values in
result.meta.outputs.request.content.progress
EOF
then
  printf 'unexpected success for Fixed with zero activity rows\n' >&2
  exit 1
fi

cat >> bobr.values.ncl <<'EOF'
& {
  bobr.build.goals = ["zstd_src", "gzip_src"],
  bobr.build.limits.per_host = [{ host = "example.org", limit = 2 }],
  bobr.providers = [
    'Local { store = "../previous", content = false },
    'Remote { mappings = false },
    'Remote { name = "potato" },
    'Local { store = "../previous", mappings = false },
  ],
}
EOF
nickel export outputs.ncl | jq -e --arg store "${store}" \
  --rawfile key bobr-recipes/config/remotes/signing-key-1.pub.pem \
  --rawfile ca bobr-recipes/config/remotes/local-repository-ca.cert.pem '
  .request.content
  | [.goals[] as $id | .nodes[$id].name | split("-")[:2]] == [["zstd", "src"], ["gzip", "src"]]
  and .limits == {per_host: {"example.org": 2}}
  and (
    [$key] as $keys
    | {kind: "local", store: ($store + "/../previous")} as $local
    | ("local:" + $local.store) as $local_name
    | {kind: "remote", master_url: "https://192.168.0.169:7070/bobr/master", trusted_keys_pem: $keys,
        ca_bundle_pem: $ca} as $potato
    | .secondaries.providers == [
        {name: $local_name, capability: "mappings", backend: $local},
        {name: "public", capability: "content", backend: {
          kind: "remote", master_url: "https://bobr.nbg1.your-objectstorage.com/master", trusted_keys_pem: $keys
        }},
        {name: "potato", capability: "mappings", backend: $potato},
        {name: "potato", capability: "content", backend: $potato},
        {name: $local_name, capability: "content", backend: ($local + {transfer: "hardlink"})}
      ]
  )
' >/dev/null

check_invalid_selection() {
  local selection="$1" message="$2"
  if nickel export >/dev/null 2> error.log <<EOF
let values = (import "bobr.values.ncl") & { bobr.providers | force = ${selection} } in
let result = (import "bobr.ncl").evaluate values in
result.meta.outputs.request.content.secondaries.providers
EOF
  then
    printf 'unexpected success for provider selection %s\n' "${selection}" >&2
    exit 1
  fi
  rg --quiet --fixed-strings -- "${message}" error.log
}
check_invalid_selection "['Remote { name = \"unknown\" }]" "Unknown secondary provider 'unknown'"
check_invalid_selection "['Remote { mappings = false, content = false }]" "must enable mappings, content, or both"
check_invalid_selection "['Local { mappings = false, content = false }]" "must enable mappings, content, or both"
check_invalid_selection "['Local { store = \"\" }]" "Local secondary provider needs a store path"
check_invalid_selection "['Remote {}, 'Remote { content = false }]" "selected more than once for mappings"
check_invalid_selection "['Local { mappings = false }, 'Local {}]" "selected more than once for content"

sed -i 's/\["zstd_src", "gzip_src"\]/["unknown_test_goal"]/' bobr.values.ncl
if nickel export outputs.ncl > /dev/null 2> error.log; then
  echo "unexpected success for an unknown goal" >&2
  exit 1
fi
rg --quiet "Unknown build goal 'unknown_test_goal'" error.log

# Exercise the same package set for listing and request generation, with a
# local overlay, a custom default goal, and a registered remote.
mkdir extensions
cp bobr-recipes/config/remotes/signing-key-1.pub.pem extensions/team.pub.pem
cat > extensions/team.ncl <<'EOF'
let { register_remote, .. } = import "../bobr-recipes/config/repositories.ncl" in
register_remote {
  name = "team",
  host = "2001:db8::1",
  port = 8443,
  bucket = "team-bobr",
  region = "team",
  data_addressing = 'PathStyle,
  trusted_keys_pem = [import "team.pub.pem" as 'Text],
}
EOF
cat > bobr.ncl <<'EOF'
let Module = import "bobr-recipes/config/lib/module.ncl" in
{
  evaluate = (import "bobr-recipes/config.ncl") {
    overlays = [fun final prev => { custom = prev.gzip_src }],
    modules = [
      {
        config.bobr.build.goals | priority -50 = ["custom"],
        config.meta.outputs.goals = {
          path = "%{config.meta.work_dir}/goals.txt",
          format = 'Text,
          content = std.string.join "\n" config.bobr.build.goals ++ "\n",
        },
      } | Module,
      import "extensions/team.ncl",
    ],
  },
}
EOF
sed -i '/^  bobr\.build\.goals = /d' bobr.values.ncl
"${recipes}/bin/bobr-list-pkgs.sh" | rg '^custom[[:space:]]+gzip-src-' >/dev/null
nickel export <<'EOF' | jq -e --arg store "${store}" --rawfile key extensions/team.pub.pem '
  (.request.content |
    [.goals[] as $id | .nodes[$id].name | startswith("gzip-src-")] == [true]
    and .secondaries.providers == [{name: "team", capability: "content", backend: {
      kind: "remote", master_url: "https://[2001:db8::1]:8443/team-bobr/master", trusted_keys_pem: [$key]
    }}]
  )
  and keys == ["goals", "repo-team.sh", "request", "run_qemu"]
  and (.goals | .path == ($store + "/goals.txt") and .content == "custom\n")
  and (.["repo-team.sh"] |
    .path == ($store + "/repo-team.sh") and .format == "Text" and .executable
    and (.content | contains("https://[2001:db8::1]:8443/team-bobr/master"))
  )
' >/dev/null
let values = (import "bobr.values.ncl") & {
  bobr.providers | force = ['Remote { name = "team", mappings = false }],
} in
let result = (import "bobr.ncl").evaluate values in
result.meta.outputs
EOF

if nickel export >/dev/null 2> error.log <<'EOF'
let { register_remote, .. } = import "bobr-recipes/config/repositories.ncl" in
let team = (import "extensions/team.ncl").config.bobr.remotes.team in
let invalid = register_remote (team & { name | force = "team/nested" }) in
let evaluate = (import "bobr-recipes/config.ncl") { modules = [invalid] } in
let values = (import "bobr.values.ncl") & {
  bobr.providers | force = ['Remote { name = "team/nested" }],
} in
(evaluate values).meta.outputs."repo-team/nested.sh".path
EOF
then
  printf 'accepted a slash in a remote script name\n' >&2
  exit 1
fi
rg --quiet --fixed-strings -- "Remote provider 'team/nested' cannot contain '/'" error.log
