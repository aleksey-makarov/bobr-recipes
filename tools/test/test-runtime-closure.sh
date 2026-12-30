#!/usr/bin/env bash

# Check the runtime analyzer, aggregate audit and gate on a synthetic ELF closure.

set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
tmpdir="$(mktemp -d)"
trap 'rm -rf "${tmpdir}"' EXIT

# Exercise the static runtime checker itself with a tiny pair of shared
# libraries. The consumer has one DT_NEEDED edge and no interpreter/libc edge;
# omitting the provider must report an error, while adding it makes the same
# closure pass.
runtime_fixture="${tmpdir}/runtime-check-fixture"
mkdir -p \
  "${runtime_fixture}/build" \
  "${runtime_fixture}/negative/config" \
  "${runtime_fixture}/negative/inputs/_target/usr/lib" \
  "${runtime_fixture}/negative/out" \
  "${runtime_fixture}/positive/config" \
  "${runtime_fixture}/positive/config/redundant_runtime_dependencies" \
  "${runtime_fixture}/positive/config/runtime_dependencies" \
  "${runtime_fixture}/positive/inputs/_subject/usr/lib" \
  "${runtime_fixture}/positive/inputs/_target/usr/lib" \
  "${runtime_fixture}/positive/inputs/_runtime_dep_n000/usr/lib" \
  "${runtime_fixture}/positive/inputs/_runtime_dep_n001/usr/share" \
  "${runtime_fixture}/positive/inputs/_runtime_dep_n002/usr/share" \
  "${runtime_fixture}/positive/out"

cat > "${runtime_fixture}/build/provider.c" <<'EOF_INNER'
int fixture_provider(void) { return 7; }
EOF_INNER
cat > "${runtime_fixture}/build/consumer.c" <<'EOF_INNER'
extern int fixture_provider(void);
int fixture_consumer(void) { return fixture_provider(); }
EOF_INNER

cc -fPIC -c \
  -o "${runtime_fixture}/build/provider.o" \
  "${runtime_fixture}/build/provider.c"
cc -shared -nostdlib \
  -Wl,-soname,libfixture-provider.so.1 \
  -o "${runtime_fixture}/build/libfixture-provider.so.1" \
  "${runtime_fixture}/build/provider.o"
cc -fPIC -c \
  -o "${runtime_fixture}/build/consumer.o" \
  "${runtime_fixture}/build/consumer.c"
cc -shared -nostdlib \
  -Wl,-soname,libfixture-consumer.so.1 \
  -Wl,-rpath,/usr/lib \
  -Wl,--no-as-needed \
  -L"${runtime_fixture}/build" \
  -o "${runtime_fixture}/build/libfixture-consumer.so.1" \
  "${runtime_fixture}/build/consumer.o" \
  -l:libfixture-provider.so.1

readelf -d "${runtime_fixture}/build/libfixture-consumer.so.1" \
  | rg 'NEEDED.*libfixture-provider\.so\.1' >/dev/null

cp "${runtime_fixture}/build/libfixture-consumer.so.1" \
  "${runtime_fixture}/negative/inputs/_target/usr/lib/"
cp "${runtime_fixture}/build/libfixture-consumer.so.1" \
  "${runtime_fixture}/positive/inputs/_target/usr/lib/"
cp "${runtime_fixture}/build/libfixture-consumer.so.1" \
  "${runtime_fixture}/positive/inputs/_subject/usr/lib/"
cp "${runtime_fixture}/build/libfixture-provider.so.1" \
  "${runtime_fixture}/positive/inputs/_target/usr/lib/"
cp "${runtime_fixture}/build/libfixture-provider.so.1" \
  "${runtime_fixture}/positive/inputs/_runtime_dep_n000/usr/lib/"
printf '%s\n' fixture-negative > "${runtime_fixture}/negative/config/name"
printf '%s\n' fixture-positive > "${runtime_fixture}/positive/config/name"
printf '%s\n' fixture-consumer > "${runtime_fixture}/positive/config/subject"
printf '%s\n' fixture-provider \
  > "${runtime_fixture}/positive/config/runtime_dependencies/_runtime_dep_n000"
printf '%s\n' fixture-data \
  > "${runtime_fixture}/positive/config/runtime_dependencies/_runtime_dep_n001"
printf '%s\n' fixture-redundant \
  > "${runtime_fixture}/positive/config/runtime_dependencies/_runtime_dep_n002"
: > "${runtime_fixture}/positive/config/redundant_runtime_dependencies/_runtime_dep_n000"
: > "${runtime_fixture}/positive/config/redundant_runtime_dependencies/_runtime_dep_n001"
printf '%s\n' fixture-data \
  > "${runtime_fixture}/positive/config/redundant_runtime_dependencies/_runtime_dep_n002"

BOBR_CONFIG_DIR="${runtime_fixture}/negative/config" \
BOBR_INPUTS_DIR="${runtime_fixture}/negative/inputs" \
BOBR_OUT_DIR="${runtime_fixture}/negative/out" \
  bash "${repo_root}/tests/rootfs-check.sh"
BOBR_CONFIG_DIR="${runtime_fixture}/positive/config" \
BOBR_INPUTS_DIR="${runtime_fixture}/positive/inputs" \
BOBR_OUT_DIR="${runtime_fixture}/positive/out" \
  bash "${repo_root}/tests/rootfs-check.sh"

rg -x 'status: error' \
  "${runtime_fixture}/negative/out/report-fixture-negative-error.txt" >/dev/null
rg -x 'FAIL  missing shared library for /usr/lib/libfixture-consumer.so.1: libfixture-provider.so.1' \
  "${runtime_fixture}/negative/out/report-fixture-negative-error.txt" >/dev/null
rg -x 'status: ok' \
  "${runtime_fixture}/positive/out/report-fixture-positive-ok.txt" >/dev/null
rg $'^RUNTIME_DEP\tobserved\tfixture-consumer\tfixture-provider\tstatic\telf-needed:' \
  "${runtime_fixture}/positive/out/report-fixture-positive-ok.txt" >/dev/null
rg $'^RUNTIME_DEP\tunobserved\tfixture-consumer\tfixture-data\t-\t-$' \
  "${runtime_fixture}/positive/out/report-fixture-positive-ok.txt" >/dev/null
rg $'^RUNTIME_DEP\tredundant\tfixture-consumer\tfixture-redundant\tvia\tfixture-data$' \
  "${runtime_fixture}/positive/out/report-fixture-positive-ok.txt" >/dev/null

# The aggregate audit must publish a complete negative result and exit zero;
# only the dependent gate turns that durable status into a failed goal.
audit_fixture="${tmpdir}/runtime-audit-fixture"
mkdir -p \
  "${audit_fixture}/negative/inputs/reports" \
  "${audit_fixture}/negative/out" \
  "${audit_fixture}/negative/gate-inputs" \
  "${audit_fixture}/negative/gate-out" \
  "${audit_fixture}/positive/inputs/reports" \
  "${audit_fixture}/positive/out" \
  "${audit_fixture}/positive/gate-inputs" \
  "${audit_fixture}/positive/gate-out"

cp "${runtime_fixture}/negative/out/report-fixture-negative-error.txt" \
  "${audit_fixture}/negative/inputs/reports/negative"
cp "${runtime_fixture}/positive/out/report-fixture-positive-ok.txt" \
  "${audit_fixture}/negative/inputs/reports/positive"
justify() {
  local entry="${audit_fixture}/$1/config/justifications/$2"
  mkdir -p "$entry"
  printf '%s' fixture-consumer > "$entry/subject"
  printf '%s' "$2" > "$entry/dependency"
  printf '%s' "$3" > "$entry/reason"
}
justify negative fixture-provider 'already observed'
BOBR_CONFIG_DIR="${audit_fixture}/negative/config" \
BOBR_INPUTS_DIR="${audit_fixture}/negative/inputs" \
BOBR_OUT_DIR="${audit_fixture}/negative/out" \
  bash "${repo_root}/tests/runtime-closure-audit.sh" 2>/dev/null
rg -x error "${audit_fixture}/negative/out/status" >/dev/null
rg $'^fixture-consumer\tfixture-data$' \
  "${audit_fixture}/negative/out/unexpected-runtime-deps.txt" >/dev/null
rg $'^fixture-consumer\tfixture-redundant\tfixture-data$' \
  "${audit_fixture}/negative/out/redundant-runtime-deps.txt" >/dev/null
rg -x negative "${audit_fixture}/negative/out/completeness-errors.txt" >/dev/null
rg $'^fixture-consumer\tfixture-provider\talready observed$' \
  "${audit_fixture}/negative/out/stale-justifications.txt" >/dev/null
ln -s ../out "${audit_fixture}/negative/gate-inputs/audit"
if BOBR_INPUTS_DIR="${audit_fixture}/negative/gate-inputs" \
  BOBR_OUT_DIR="${audit_fixture}/negative/gate-out" \
  bash "${repo_root}/tests/runtime-closure-gate.sh" >/dev/null 2>&1; then
  echo "expected runtime closure gate to reject a negative audit" >&2
  exit 1
fi

cp "${runtime_fixture}/positive/out/report-fixture-positive-ok.txt" \
  "${audit_fixture}/positive/inputs/reports/positive"
justify positive fixture-data 'loaded by pathname'
justify positive fixture-redundant 'direct plugin lookup'
BOBR_CONFIG_DIR="${audit_fixture}/positive/config" \
BOBR_INPUTS_DIR="${audit_fixture}/positive/inputs" \
BOBR_OUT_DIR="${audit_fixture}/positive/out" \
  bash "${repo_root}/tests/runtime-closure-audit.sh" 2>/dev/null
rg -x ok "${audit_fixture}/positive/out/status" >/dev/null
rg -x 'approved runtime dependency exceptions: 2' "${audit_fixture}/positive/out/summary.txt" >/dev/null
ln -s ../out "${audit_fixture}/positive/gate-inputs/audit"
BOBR_INPUTS_DIR="${audit_fixture}/positive/gate-inputs" \
BOBR_OUT_DIR="${audit_fixture}/positive/gate-out" \
  bash "${repo_root}/tests/runtime-closure-gate.sh"
rg -x ok "${audit_fixture}/positive/gate-out/status" >/dev/null

# Each class of failure must independently turn an otherwise clean audit red.
check_error() {
  BOBR_CONFIG_DIR="${audit_fixture}/positive/config" \
  BOBR_INPUTS_DIR="${audit_fixture}/positive/inputs" \
  BOBR_OUT_DIR="${audit_fixture}/positive/out" \
    bash "${repo_root}/tests/runtime-closure-audit.sh" 2>/dev/null
  rg -x error "${audit_fixture}/positive/out/status" >/dev/null
  rg -x "$1: 1" "${audit_fixture}/positive/out/summary.txt" >/dev/null
}
justify positive fixture-provider 'already observed'
check_error 'stale justifications'
mv "${audit_fixture}/positive/config/justifications/fixture-provider" "${tmpdir}/observed"
mv "${audit_fixture}/positive/config/justifications/fixture-data" "${tmpdir}/data"
check_error 'unexpected unobserved runtime dependencies'
mv "${tmpdir}/data" "${audit_fixture}/positive/config/justifications/fixture-data"
mv "${audit_fixture}/positive/config/justifications/fixture-redundant" "${tmpdir}/redundant"
check_error 'redundant runtime dependencies'
mv "${tmpdir}/redundant" "${audit_fixture}/positive/config/justifications/fixture-redundant"
cp "${runtime_fixture}/negative/out/report-fixture-negative-error.txt" \
  "${audit_fixture}/positive/inputs/reports/negative"
check_error 'closure errors'
