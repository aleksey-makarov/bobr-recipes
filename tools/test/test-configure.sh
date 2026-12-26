#!/usr/bin/env bash
set -euo pipefail

recipes="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
store="$(mktemp -d)"
trap 'rm -rf -- "${store}"' EXIT
cd -- "${store}"
ln -s -- "${recipes}" bobr-recipes
cat > bobr.ncl <<'EOF'
(import "bobr-recipes/config.ncl") {}
EOF
cat > outputs.ncl <<'EOF'
((import "bobr.ncl") (import "bobr.values.ncl")).meta.outputs
EOF
cat > bobr.values.ncl <<EOF
{
  meta.work_dir = "${store}",
  meta.entry_path = "${store}/bobr.ncl",
}
EOF

nickel export <<'EOF' | jq -e '
  keys == ["bobr", "build", "meta", "mk_qemu_json", "qemu"]
  and .mk_qemu_json == false
  and .bobr == {}
  and (.build | has("overlay_contributions") or has("package_set") | not)
  and .build.goals == ["qemu_gnome_image", "initrd", "linux_bzimage"]
  and .qemu == "gnome"
  and .build.providers == true
' >/dev/null
let cfg = (import "bobr.ncl") (import "bobr.values.ncl") in
std.record.remove "build" cfg & {
  build = std.record.remove "providers" cfg.build & {
    providers = cfg.build.providers == ['Remote { name = "public", mappings = true, content = true, mk_script = false }],
  },
}
EOF

nickel export <<'EOF' | jq -e --arg store "${store}" '
  keys == ["request", "run_qemu"]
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
let values = (import "bobr.values.ncl") & { build.goals = ["gzip_src"] } in
((import "bobr.ncl") values).meta.outputs
EOF

# Opting in adds one output without changing the launcher or build request.
nickel export <<'EOF' | jq -e '
  .enabled.qemu.content.variant == "gnome"
  and (.enabled | del(.qemu)) == .default
' >/dev/null
let evaluate = import "bobr.ncl" in
let values = (import "bobr.values.ncl") & { build.goals = ["gzip_src"] } in
{
  "default" = (evaluate values).meta.outputs,
  enabled = (evaluate (values & { mk_qemu_json = true })).meta.outputs,
}
EOF

nickel export <<'EOF' | jq -e '
  keys == ["request", "run_qemu"] and .request.content.secondaries.providers == []
' >/dev/null
let values = (import "bobr.values.ncl") & {
  build.goals = ["gzip_src"],
  build.providers = [],
} in
let result = (import "bobr.ncl") values in
result.meta.outputs
EOF

nickel export <<'EOF' | jq -e '
  . == [{mode: "summary"}, {mode: "fixed", max_lines: 4}, {mode: "fixed", max_lines: 8}]
' >/dev/null
let evaluate = import "bobr.ncl" in
let values = (import "bobr.values.ncl") & { build.goals = ["gzip_src"] } in
['Summary, 'Fixed 1, 'Fixed null]
|> std.array.map (fun progress =>
  let result = evaluate (values & { build.progress = progress }) in
  result.meta.outputs.request.content.progress
)
EOF

if nickel export >/dev/null 2> error.log <<'EOF'
let values = (import "bobr.values.ncl") & { build.progress = 'Fixed 0 } in
let result = (import "bobr.ncl") values in
result.meta.outputs.request.content.progress
EOF
then
  printf 'unexpected success for Fixed with zero activity rows\n' >&2
  exit 1
fi

# Each overlay uses the preceding result, so the goal resolves only in
# contribution order (by order, then name), followed by the user overlays.
nickel export <<'EOF' | jq -e '. == ["gzip", "zstd"]' >/dev/null
let evaluate = (import "bobr-recipes/config.ncl") {
  modules = [
    {
      config.build.overlay_contributions.alias = {
        order = 200,
        overlays = [fun final prev => { alias = prev.selected }],
      },
    },
    { config.build.overlay_contributions.select.overlays = [fun final prev => { selected = prev.source }] },
    {
      Schema.prefer_zstd | Bool | default = false,
      config.build.overlay_contributions.choose = {
        order = 100,
        overlays = [
          fun final prev => { chosen = if config.prefer_zstd then prev.zstd_src else prev.gzip_src },
          fun final prev => { source = prev.chosen },
        ],
      },
    },
  ],
  overlays = [
    fun final prev => { user_alias = prev.alias },
    fun final prev => { custom = prev.user_alias },
  ],
} in
let values = (import "bobr.values.ncl") & { build.goals = ["custom"] } in
[{}, { prefer_zstd = true }]
|> std.array.map (fun settings =>
  let request = (evaluate (values & settings)).meta.outputs.request.content in
  let goal = std.array.first request.goals in
  (std.record.get goal request.nodes).name |> std.string.split "-" |> std.array.first
)
EOF

cat >> bobr.values.ncl <<'EOF'
& {
  build.goals = ["zstd_src", "gzip_src"],
  build.limits.per_host = [{ host = "example.org", limit = 2 }],
  build.providers = [
    'Local { store = "../previous", content = false },
    'Remote { mappings = false },
    'Remote { name = "potato", mk_script = true },
    'Local { store = "../previous", mappings = false },
  ],
}
EOF
nickel export outputs.ncl | jq -e --arg store "${store}" \
  --rawfile key bobr-recipes/config/remotes/signing-key-1.pub.pem \
  --rawfile ca bobr-recipes/config/remotes/local-repository-ca.cert.pem '
  select(keys == ["repo-potato.sh", "request", "run_qemu"])
  | .request.content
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
let values = (import "bobr.values.ncl") & { build.providers | force = ${selection} } in
let result = (import "bobr.ncl") values in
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

# Test a custom default goal and a registered remote.
mkdir extensions
cp bobr-recipes/config/remotes/signing-key-1.pub.pem extensions/team.pub.pem
cat > extensions/team.ncl <<'EOF'
let { mk_remote_module, .. } = import "../bobr-recipes/config/repositories-lib.ncl" in
mk_remote_module {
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
(import "bobr-recipes/config.ncl") {
  overlays = [fun final prev => { custom = prev.gzip_src }],
  modules = [
    {
      config.build.goals | priority -50 = ["custom"],
      config.meta.outputs.goals = {
        path = "%{config.meta.work_dir}/goals.txt",
        format = 'Text,
        content = std.string.join "\n" config.build.goals ++ "\n",
      },
    } | Module,
    import "extensions/team.ncl",
  ],
}
EOF
sed -i '/^  build\.goals = /d' bobr.values.ncl
# Listing always uses the base set, even inside a configured store.
"${recipes}/bin/bobr-list-pkgs.sh" > packages.txt
rg --quiet '^gzip_src[[:space:]]+gzip-src-' packages.txt
if rg --quiet '^custom[[:space:]]' packages.txt; then
  echo "unexpected overlay in the base package list" >&2
  exit 1
fi
if "${recipes}/bin/bobr-list-pkgs.sh" bobr.ncl >/dev/null 2>&1; then
  echo "unexpected success listing packages with an entry argument" >&2
  exit 1
fi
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
  build.providers | force = ['Remote { name = "team", mappings = false, mk_script = true }],
} in
let result = (import "bobr.ncl") values in
result.meta.outputs
EOF

if nickel export >/dev/null 2> error.log <<'EOF'
let { mk_remote_module, .. } = import "bobr-recipes/config/repositories-lib.ncl" in
let team = (import "extensions/team.ncl").config.bobr.remotes.team in
let invalid = mk_remote_module (team & { name | force = "team/nested" }) in
let evaluate = (import "bobr-recipes/config.ncl") { modules = [invalid] } in
let values = (import "bobr.values.ncl") & {
  build.providers | force = ['Remote { name = "team/nested", mk_script = true }],
} in
(evaluate values).meta.outputs."repo-team/nested.sh".path
EOF
then
  printf 'accepted a slash in a remote script name\n' >&2
  exit 1
fi
rg --quiet --fixed-strings -- "Remote provider 'team/nested' cannot contain '/'" error.log
