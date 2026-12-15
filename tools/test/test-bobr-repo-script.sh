#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
temporary="$(mktemp -d)"
trap 'rm -rf -- "$temporary"' EXIT

fail() {
  printf 'test-bobr-repo-script.sh: %s\n' "$*" >&2
  exit 1
}

output_dir="$temporary/generated scripts"
store="$temporary/store with spaces"
mkdir -- "$output_dir" "$store" "$temporary/bin"
export MOCK_DIR="$temporary"

cat > "$temporary/bin/bobr-repo" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

printf '%s\n' "$AWS_ENDPOINT_URL_S3" "$AWS_REGION" "$AWS_PROFILE" \
  "$AWS_SHARED_CREDENTIALS_FILE" > "$MOCK_DIR/environment"
rm -f -- "$MOCK_DIR/trusted-key.pem" "$MOCK_DIR/ca-bundle.pem"
while (( $# )); do
  case "$1" in
    --trusted-key|--ca-bundle)
      cat -- "$2" > "$MOCK_DIR/${1#--}.pem"
      printf '%s\n' "$1" embedded-pem
      shift 2
      ;;
    *)
      printf '%s\n' "$1"
      shift
      ;;
  esac
done > "$MOCK_DIR/arguments"
printf '%s\n' 'mock stdout'
printf '%s\n' 'mock stderr' >&2
exit "${MOCK_STATUS:-0}"
EOF
chmod +x -- "$temporary/bin/bobr-repo"
export PATH="$temporary/bin:$PATH"
unset AWS_PROFILE AWS_SHARED_CREDENTIALS_FILE

cd -- "$temporary"
ln -s -- "$repo_root" bobr-recipes
nickel export > "$temporary/scripts.json" <<EOF
let evaluate = (import "bobr-recipes/config.ncl") {} in
let result = evaluate {
  meta.work_dir = "${output_dir}",
  meta.entry_path = "${temporary}/bobr.ncl",
  build.goals = ["gzip_src"],
  build.providers = [
    'Local {},
    'Remote { name = "potato", mappings = false },
    'Remote { mk_script = true },
    'Remote { name = "potato", content = false, mk_script = true },
  ],
} in
result.meta.outputs |> std.record.filter (fun name _ => std.string.is_match "^repo-" name)
EOF
jq -e --arg dir "$output_dir" '
  (map(.path) | sort) == [($dir + "/repo-potato.sh"), ($dir + "/repo-public.sh")]
  and all(.[]; .format == "Text" and .executable == true)
' "$temporary/scripts.json" >/dev/null

check_call() {
  local expected_status="$1" actual_status=0
  shift
  MOCK_STATUS="$expected_status" "$script" "$@" \
    > "$temporary/stdout" 2> "$temporary/stderr" || actual_status=$?
  [[ "$actual_status" == "$expected_status" ]] || fail "unexpected exit status for $*"
  diff -u <(printf '%s\n' 'mock stdout') "$temporary/stdout"
  diff -u <(printf '%s\n' 'mock stderr') "$temporary/stderr"
}

check_args() {
  diff -u <(printf '%s\n' "$@") "$temporary/arguments"
}

export HOME="$temporary/home with spaces"
secrets="$HOME/.config/bobr"
cd -- "$store"
for remote in public potato; do
  script="$output_dir/repo-$remote.sh"
  jq -ej --arg remote "$remote" '.[] | select(.path | endswith("/repo-\($remote).sh")) | .content' \
    "$temporary/scripts.json" > "$script"
  chmod +x -- "$script"
  bash -n "$script"
  ca_args=()
  if [[ "$remote" == public ]]; then
    endpoint=https://nbg1.your-objectstorage.com
    region=nbg1
    data_url=https://bobr.nbg1.your-objectstorage.com/
  else
    endpoint=https://192.168.0.169:7070
    region=us-east-1
    data_url="$endpoint/bobr/"
    ca_args=(--ca-bundle embedded-pem)
  fi
  repository_args=(--repository s3://bobr)
  trust_args=("${ca_args[@]}" --trusted-key embedded-pem)
  candidate="$store/candidate-master.$remote.cbor"

  check_call 0 init
  check_args init "${repository_args[@]}" "${ca_args[@]}"
  [[ ! -e "$temporary/trusted-key.pem" ]] || fail 'init loaded a trusted master key'

  check_call 0 prepare
  check_args prepare "${repository_args[@]}" --master-url "${data_url}master" \
    --data-base-url "$data_url" --store "$store" --output "$candidate" "${trust_args[@]}"
  cmp -- "$temporary/trusted-key.pem" "$repo_root/config/remotes/signing-key-1.pub.pem"
  if [[ "$remote" == potato ]]; then
    cmp -- "$temporary/ca-bundle.pem" "$repo_root/config/remotes/local-repository-ca.cert.pem"
  fi

  check_call 0 publish
  check_args publish "${repository_args[@]}" --candidate "$candidate" \
    --signing-key "$secrets/bobr-repository-signing.key.pem" "${trust_args[@]}"

  check_call 0 status
  check_args status "${repository_args[@]}" --master-url "${data_url}master" "${trust_args[@]}"
  diff -u <(printf '%s\n' "$endpoint" "$region" "bobr-$remote" "$secrets/aws-credentials") \
    "$temporary/environment"

  check_call 0 status --scan-storage --compact
  check_args status "${repository_args[@]}" --master-url "${data_url}master" "${trust_args[@]}" \
    --scan-storage --compact

  check_call 37 gc --dry-run
  check_args gc "${repository_args[@]}" --master-url "${data_url}master" "${trust_args[@]}" --dry-run
done

check_call 0 prepare --store "$temporary/another store" --output 'another candidate.cbor' --quiet
check_args prepare "${repository_args[@]}" --master-url "${data_url}master" \
  --data-base-url "$data_url" --store "$store" --output "$candidate" "${trust_args[@]}" \
  --store "$temporary/another store" --output 'another candidate.cbor' --quiet

check_call 0 publish --candidate 'candidate from build.cbor' --yes
check_args publish "${repository_args[@]}" --candidate "$candidate" \
  --signing-key "$secrets/bobr-repository-signing.key.pem" "${trust_args[@]}" \
  --candidate 'candidate from build.cbor' --yes

check_call 0 --help
check_args --help

printf '%s\n' 'Repository administration script tests passed'
