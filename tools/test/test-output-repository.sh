#!/usr/bin/env bash
set -euo pipefail

recipes="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
temporary="$(mktemp -d)"
trap 'rm -rf -- "${temporary}"' EXIT
store="${temporary}/store with ' and \$"
mkdir -p "${store}" "${temporary}/bin"
cd -- "${store}"
ln -s -- "${recipes}" bobr-recipes
cat > scripts.ncl <<'NICKEL'
let outputs = ((import "bobr-recipes/config.ncl") {} (import "bobr.values.ncl")).outputs in
[ (std.array.at 1 outputs).content, (std.array.at 2 outputs).content ]
NICKEL

export CALLS="${temporary}/calls"
export PATH="${temporary}/bin:${PATH}"
cat > "${temporary}/bin/bobr-repo" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
jq -cn --arg endpoint "${AWS_ENDPOINT_URL_S3}" --arg profile "${AWS_PROFILE}" \
  --args '{endpoint: $endpoint, profile: $profile, args: $ARGS.positional}' -- "$@" >> "${CALLS}"
case "$1" in
  status)
    if [[ -f initialized ]]; then
      echo '{"state":"empty","current_slots":0,"active_slot":null}'
    else
      printf '%s\n' "${STATUS:?}"
    fi
    ;;
  init) touch initialized ;;
  prepare) printf '%s\n' "${PREPARE_RESULT:?}" ;;
  publish) ;;
  *) exit 99 ;;
esac
MOCK
chmod +x "${temporary}/bin/bobr-repo"
touch "${CALLS}" "signing ' key" "potato CA.pem"

generate() {
  local name="$1" create_bucket="${2:-false}"
  cat > bobr.values.ncl <<EOF_NICKEL
{
  meta.work_dir = "${store}",
  meta.entry_path = "${store}/bobr.ncl",
  bobr.publish = {
    repository = "${name}",
    signing_key = "signing ' key",
    create_bucket_if_missing = ${create_bucket},
  },
  bobr.repositories.providers.potato.remote.ca_bundle = "potato CA.pem",
}
EOF_NICKEL
  nickel export scripts.ncl > scripts.json
  jq -jr '.[0]' scripts.json > repo_prepare.sh
  jq -jr '.[1]' scripts.json > repo_publish.sh
}

prepare() {
  local status="$1" expected="$2"
  : > "${CALLS}"
  STATUS="${status}" PREPARE_RESULT='{"result":"candidate"}' bash ./repo_prepare.sh
  jq -se '
    .[0].args | index("--scan-storage") != null
  ' "${CALLS}" >/dev/null
  jq -se --arg action "${expected}" '
    .[-1].args | .[0] == "prepare" and index($action) != null
  ' "${CALLS}" >/dev/null
}

unset AWS_PROFILE AWS_SHARED_CREDENTIALS_FILE
generate public
prepare '{"state":"empty","current_slots":0,"active_slot":null}' --append
prepare '{"state":"ready","current_slots":1,"active_slot":{"serial":1,"content_bytes":199999999999}}' --append
prepare '{"state":"ready","current_slots":1,"active_slot":{"serial":1,"content_bytes":200000000000}}' --add-slot
prepare '{"state":"ready","current_slots":3,"active_slot":{"serial":3,"content_bytes":200000000000}}' --rotate
jq -se --arg path "${store}/candidate-master.public.cbor" '
  .[-1] | .profile == "bobr-public" and .endpoint == "https://nbg1.your-objectstorage.com"
  and (.args | index($path) != null)
' "${CALLS}" >/dev/null

public_candidate="candidate-master.public.cbor"
printf 'existing candidate' > "${public_candidate}"
STATUS='{"state":"empty","current_slots":0,"active_slot":null}' \
  PREPARE_RESULT='{"result":"unchanged"}' bash ./repo_prepare.sh 2> prepare.log
rg -q 'No new candidate was written' prepare.log
[[ "$(cat "${public_candidate}")" == "existing candidate" ]]

generate potato true
prepare '{"state":"missing","current_slots":0,"active_slot":null}' --append
jq -se --arg ca "${store}/potato CA.pem" '
  map(.args[0]) == ["status", "init", "status", "prepare"]
  and all(.[]; .profile == "bobr-potato" and (.args | index($ca) != null))
' "${CALLS}" >/dev/null

touch candidate-master.potato.cbor
AWS_PROFILE=admin-test bash ./repo_publish.sh
jq -se --arg key "${store}/signing ' key" --arg candidate "${store}/candidate-master.potato.cbor" '
  .[-1] | .profile == "admin-test" and .endpoint == "https://192.168.0.169:7070"
  and (.args | .[0] == "publish"
    and index($key) != null and index($candidate) != null and index("--yes") == null)
' "${CALLS}" >/dev/null

generate ""
: > "${CALLS}"
for script in repo_prepare.sh repo_publish.sh; do
  bash "${script}" 2> disabled.log
  rg -q 'Repository publication is disabled' disabled.log
done
[[ ! -s "${CALLS}" ]]
