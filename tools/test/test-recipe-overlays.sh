#!/usr/bin/env bash

# Targeted fixed-point wiring tests. Export only summaries and lowered graphs,
# never the complete recursively expanded package set.

set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
temporary="$(mktemp -d)"
trap 'rm -rf -- "${temporary}"' EXIT

nickel export --format json >"${temporary}/split.json" <<EOF_NICKEL
let recipe = import "${repo_root}/recipe-lib.ncl" in
let package_set = import "${repo_root}/bobrpkgs.ncl" in
let original = package_set [] in
let test_case = fun renamed =>
  let replacement = {
    name = if renamed then "overlay-attr-9.8.7" else original.attr.name,
    tag = "Source",
    object_hash = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
  } in
  let pkgs = package_set [fun _final => fun _prev => { attr = replacement }] in
  let split = pkgs.attr_libs in
  {
    expected_name = if renamed then "overlay-attr-libs-9.8.7" else original.attr_libs.name,
    expected_tree_name = replacement.name,
    name = split.name,
    tag = split.tag,
    includes = split.config.include,
    original_includes = original.attr_libs.config.include,
    tree_name = split.inputs.tree.name,
    tree_tag = split.inputs.tree.tag,
    # Do not traverse the original build graph when the wiring is wrong.
    lowered = if split.inputs.tree.tag == "Source" then
      recipe.to_request { recipes_path = "${repo_root}" } pkgs split
    else null,
  }
in
[test_case false, test_case true]
EOF_NICKEL
if ! jq -e '
  length == 2 and all(.[];
    .name == .expected_name and .tag == "TreeSubset"
    and .includes == .original_includes
    and .tree_tag == "Source" and .tree_name == .expected_tree_name
    and .lowered.root.name == .expected_name
    and .lowered.root.config.include == .original_includes
    and (.lowered[.lowered.root.inputs.tree] |
      .tag == "Source"
      and .object_hash == "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa")
  )
' "${temporary}/split.json" >/dev/null; then
  echo "attr_libs does not follow its final package-set input/name" >&2
  cat "${temporary}/split.json" >&2
  exit 1
fi

# Source overlays must propagate through the full recipe and library split.
nickel export --format json >"${temporary}/attr-version.json" <<EOF_NICKEL
let pkgs = (import "${repo_root}/bobrpkgs.ncl") [
  fun _final => fun prev => {
    attr_src = prev.attr_src & {
      version = "9.8.7",
      object_hash = "cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc",
    },
  },
] in
{
  name = pkgs.attr_libs.name,
  tree_name = pkgs.attr_libs.inputs.tree.name,
  source_name = pkgs.attr_libs.inputs.tree.inputs.source.name,
  source_hash = pkgs.attr_libs.inputs.tree.inputs.source.object_hash,
  configure_args = pkgs.attr_libs.inputs.tree.config.configure_args,
}
EOF_NICKEL
jq -e '
  .name == "attr-libs-9.8.7" and .tree_name == "attr-9.8.7"
  and .source_name == "attr-src-9.8.7"
  and .source_hash == "cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc"
  and (.configure_args | index("--docdir=/usr/share/doc/attr-9.8.7") != null)
' "${temporary}/attr-version.json" >/dev/null

# The development split must follow both the full package and the independently
# overridden library split; its name follows the full package's version.
nickel export --format json >"${temporary}/systemd-dev.json" <<EOF_NICKEL
let recipe = import "${repo_root}/recipe-lib.ncl" in
let pkgs = (import "${repo_root}/bobrpkgs.ncl") [
  fun _final => fun _prev => {
    systemd = {
      name = "overlay-systemd-9.8.7",
      tag = "Source",
      object_hash = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
      # systemd_dev derives its version from the selected tree's source.
      inputs.source.version = "9.8.7",
    },
    systemd_libs = {
      name = "overlay-systemd-libs-9.8.7",
      tag = "Source",
      object_hash = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",
    },
  },
] in
{
  name = pkgs.systemd_dev.name,
  tree_name = pkgs.systemd_dev.inputs.tree.name,
  tree_hash = if pkgs.systemd_dev.inputs.tree.tag == "Source" then
    pkgs.systemd_dev.inputs.tree.object_hash else null,
  runtime = std.array.map (fun dependency => dependency.name) (recipe.runtime_deps pkgs.systemd_dev),
}
EOF_NICKEL
jq -e '
  .name == "systemd-dev-9.8.7"
  and .tree_name == "overlay-systemd-9.8.7"
  and .tree_hash == "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
  and .runtime == ["overlay-systemd-libs-9.8.7"]
' "${temporary}/systemd-dev.json" >/dev/null

# Compiler splits follow the final GCC, including its version; bootstrap GCC
# remains independent. Inspect and lower only the selected split graphs.
nickel export --format json >"${temporary}/gcc-splits.json" <<EOF_NICKEL
let recipe = import "${repo_root}/recipe-lib.ncl" in
let package_set = import "${repo_root}/bobrpkgs.ncl" in
let original = package_set [] in
let test_case = fun renamed =>
  let version = if renamed then "9.8.7" else original.gcc.inputs.source.version in
  let replacement_source = {
    include version,
    name = "overlay-gcc-src-%{version}",
    tag = "Source",
    object_hash = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
  } in
  let replacement = {
    name = if renamed then "overlay-gcc-9.8.7" else original.gcc.name,
    tag = "Tree",
    config = { tree = { entries = [{ type = "dir", path = "usr/lib" }] } },
    inputs = { source = replacement_source },
  } in
  let pkgs = package_set [fun _final => fun _prev => { gcc = replacement }] in
  {
    bootstrap_unchanged = pkgs.gcc_gen1.name == original.gcc_gen1.name
      && pkgs.gcc_gen1.inputs.source.object_hash == original.gcc_gen1.inputs.source.object_hash,
    runtime_name = pkgs.c_runtime.name,
    expected_runtime_name = "c-runtime-%{original.glibc.name}-%{version}",
    splits = std.array.map
      (fun suffix =>
        let split = std.record.get ("gcc_" ++ suffix) pkgs in
        {
          expected_name = "gcc-%{suffix}-%{version}",
          name = split.name,
          expected_tree_name = replacement.name,
          tree_name = split.inputs.tree.name,
          original_includes = (std.record.get ("gcc_" ++ suffix) original).config.include,
          lowered = recipe.to_request { recipes_path = "${repo_root}" } pkgs split,
        }
      )
      ["libgcc", "libstdcxx", "libgomp"],
  }
in
[test_case false, test_case true]
EOF_NICKEL
jq -e '
  length == 2 and all(.[];
    .bootstrap_unchanged and .runtime_name == .expected_runtime_name
    and (.splits | length) == 3 and all(.splits[];
      .name == .expected_name and .tree_name == .expected_tree_name
      and .lowered.root.name == .expected_name
      and .lowered.root.config.include == .original_includes
      and (.lowered[.lowered.root.inputs.tree] as $tree |
        $tree.tag == "Tree"
        and (.lowered[$tree.inputs.source] |
          .tag == "Source"
          and .object_hash == "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"))
    )
  )
' "${temporary}/gcc-splits.json" >/dev/null

# Overriding the runtime and its individual components are independent knobs.
nickel export --format json >"${temporary}/gcc-runtime.json" <<EOF_NICKEL
let recipe = import "${repo_root}/recipe-lib.ncl" in
let package_set = import "${repo_root}/bobrpkgs.ncl" in
let source = fun name => fun hash => { include name, tag = "Source", object_hash = hash } in
let component_pkgs = package_set [fun _final => fun _prev => {
  gcc_libgcc = source "overlay-libgcc" "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
  glibc_libs = source "overlay-glibc-libs" "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",
}] in
let runtime_pkgs = package_set [fun _final => fun _prev => {
  c_runtime = source "overlay-c-runtime" "cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc",
}] in
{
  components = std.record.map (fun _ node => {
    name = node.name,
    hash = if node.tag == "Source" then node.object_hash else null,
  }) component_pkgs.c_runtime.inputs,
  libgcc_runtime = std.array.map (fun node => node.name) (recipe.runtime_deps runtime_pkgs.gcc_libgcc),
  expected_libgcc_runtime = [runtime_pkgs.glibc_libs.name],
  runtime = std.array.map (fun attr => std.array.map (fun node => {
    name = node.name,
    hash = if node.tag == "Source" then node.object_hash else null,
  }) (recipe.runtime_deps (std.record.get attr runtime_pkgs))) ["gcc_libstdcxx", "gcc_libgomp"],
}
EOF_NICKEL
jq -e '
  .components == {
    glibc: {name: "overlay-glibc-libs", hash: "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"},
    libgcc: {name: "overlay-libgcc", hash: "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"}
  }
  and .libgcc_runtime == .expected_libgcc_runtime
  and all(.runtime[]; . == [{name: "overlay-c-runtime", hash: "cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc"}])
' "${temporary}/gcc-runtime.json" >/dev/null

# Find a child by identity, not by the internal spelling of its slot.
# The aggregate checks below independently verify the order.
cat >"${temporary}/child.ncl" <<'EOF_NICKEL'
fun inputs => fun name =>
  let matches = std.record.to_array inputs
    |> std.array.filter (fun entry => entry.value.name == name) in
  if std.array.length matches == 1 then (std.array.first matches).value
  else std.fail_with "expected one child named %{name}"
EOF_NICKEL

# Cut the aggregate at each public input to test order and lowered references
# without serializing the unrelated build branches. Test both retained and new
# recipe names, including checks hidden behind an internal report Bundle.
nickel export --format json >"${temporary}/aggregates.json" <<EOF_NICKEL
let recipe = import "${repo_root}/recipe-lib.ncl" in
let child = import "${temporary}/child.ncl" in
let package_set = import "${repo_root}/bobrpkgs.ncl" in
let original = package_set [] in
let source = fun name => {
  include name,
  tag = "Source",
  object_hash = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
} in
let cases = [
  { target = "world", children = ["os_world", "host_bundle_world"] },
  { target = "os_world", children = ["linux", "linux_tiny", "initrd", "qemu_image", "qemu_weston_image", "qemu_gnome_image"] },
  { target = "host_bundle_world", children = ["bobr_bundle_launcher", "host_bundle_mc", "host_bundle_test_mesa", "host_bundle_qemu", "host_bundle_qemu_weston", "host_bundle_qemu_gnome"] },
  { target = "test_all", children = ["test_host_bundles", "test_runtime_closures", "test_bootstrap_rootfs", "test_image_rootfs", "test_final_toolchain"] },
  { target = "test_host_bundles", children = ["test_host_bundle_test_mesa", "test_host_bundle_qemu", "test_host_bundle_qemu_weston", "test_host_bundle_qemu_gnome"] },
  { target = "test_image_rootfs", children = ["test_initrd_rootfs", "test_rootfs", "test_weston_rootfs", "test_gnome_rootfs"] },
  { target = "initrd", children = ["initrd_rootfs"] },
] in
let test_case = fun args => fun renamed =>
  let expected_names = std.array.map (fun attr =>
    if renamed then "overlay-%{attr}" else (std.record.get attr original).name) args.children in
  let pkgs = package_set [fun _final => fun _prev =>
    std.record.from_array (std.array.map_with_index (fun index => fun attr => {
      field = attr, value = source (std.array.at index expected_names),
    }) args.children)
    & {
      # Small packing/check environments, not the full bootstrap graph.
      base_filesystem = source "fixture-base-filesystem",
      gen_init_cpio = source "fixture-gen-init-cpio",
      bash = source "fixture-bash",
      coreutils = source "fixture-coreutils",
      findutils = source "fixture-findutils",
      oci_buildpack_deps_rootfs = source "fixture-check-rootfs",
    }
  ] in
  let goal_node = std.record.get args.target pkgs in
  let inputs = if args.target == "test_image_rootfs" then goal_node.inputs.reports.inputs
    else if args.target == "initrd" then { tree = goal_node.inputs._tree }
    else goal_node.inputs in
  let followed = std.record.map (fun _ node => node.tag == "Source") inputs in
  let correct = std.array.all (fun slot => std.record.get slot followed) (std.record.fields followed) in
  {
    target = args.target,
    include expected_names,
    actual_names = std.array.map (fun slot => (std.record.get slot inputs).name) (std.record.fields inputs),
    include correct,
    lowered = if correct then recipe.to_request { recipes_path = "${repo_root}" } pkgs goal_node else null,
    # Follow the same leaf override through the public parent aggregate too.
    parent_names = if args.target == "test_image_rootfs" then
      let reports = (child pkgs.test_all.inputs goal_node.name).inputs.reports.inputs in
      std.array.map (fun slot => (std.record.get slot reports).name) (std.record.fields reports)
    else [],
  }
in
std.array.flat_map (fun args => [test_case args false, test_case args true]) cases
EOF_NICKEL
jq -e '
  length == 14 and all(.[];
    .correct and .actual_names == .expected_names
    and (if .target == "test_image_rootfs" then .parent_names == .expected_names else true end)
    and ([.lowered[] | select(.tag == "Source") | .name] as $sources |
      all(.expected_names[]; . as $name | ($sources | index($name)) != null))
    and (if .target == "initrd" then
      .lowered[.lowered.root.inputs._tree].tag == "Source"
      and .lowered[.lowered.root.inputs._tree].name == .expected_names[0]
    elif .target == "test_image_rootfs" then
      .lowered[.lowered.root.inputs.reports].inputs as $inputs |
      . as $case | [$inputs | to_entries[] | $case.lowered[.value].name] == .expected_names
    else
      . as $case | [.lowered.root.inputs | to_entries[] | $case.lowered[.value].name] == .expected_names
    end)
  )
' "${temporary}/aggregates.json" >/dev/null

# Glibc implementation details stay private. Bootstrap checks must inspect the
# environment actually selected by glibc_gen1, including input-level overlays.
nickel export --format json >"${temporary}/glibc-private.json" <<EOF_NICKEL
let child = import "${temporary}/child.ncl" in
let package_set = import "${repo_root}/bobrpkgs.ncl" in
let original = package_set [] in
let source_changed = package_set [fun _final => fun prev => {
  glibc_src = prev.glibc_src & {
    version = "9.8.7",
    object_hash = "cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc",
  },
}] in
let test_case = fun renamed =>
  let replacement = {
    name = if renamed then "overlay-bootstrap-rootfs" else original.glibc_gen1.inputs._rootfs.name,
    tag = "Source",
    object_hash = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
  } in
  let pkgs = package_set [fun _final => fun prev => {
    glibc_gen1 = prev.glibc_gen1 & { inputs._rootfs | force = replacement },
  }] in
  let check = child pkgs.test_bootstrap_rootfs.inputs.reports.inputs "check-%{replacement.name}" in
  {
    expected_name = replacement.name,
    check_name = check.name,
    configured_name = check.config.script_config.name,
    target_name = check.inputs._target.name,
    target_hash = if check.inputs._target.tag == "Source" then check.inputs._target.object_hash else null,
  }
in
{
  exports_rootfs = std.record.has_field "glibc_bootstrap_rootfs" original,
  locale_name = source_changed.glibc_locales.name,
  locale_glibc_name = source_changed.glibc_locales.inputs._rootfs.inputs.glibc.name,
  locale_source_hash = source_changed.glibc_locales.inputs._rootfs.inputs.glibc.inputs.source.object_hash,
  cases = [test_case false, test_case true],
}
EOF_NICKEL
jq -e '
  (.exports_rootfs | not)
  and .locale_name == "glibc-locales-9.8.7"
  and .locale_glibc_name == "glibc-9.8.7"
  and .locale_source_hash == ("c" * 64)
  and (.cases | length) == 2 and all(.cases[];
    .check_name == ("check-" + .expected_name)
    and .configured_name == .expected_name
    and .target_name == .expected_name
    and .target_hash == "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
  )
' "${temporary}/glibc-private.json" >/dev/null

# Target std Source inherits the final compiler Source version, but remains
# independently overridable. Changing versions still requires matching hashes.
nickel export --format json >"${temporary}/rust-std.json" <<EOF_NICKEL
let package_set = import "${repo_root}/bobrpkgs.ncl" in
let compiler_overlay = fun _final => fun prev => {
  rust_bin_src = prev.rust_bin_src & {
    version = "9.8.7",
    object_hash = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
  },
  rust_std_native_musl_src = prev.rust_std_native_musl_src & {
    object_hash = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",
  },
} in
let summary = fun pkgs => {
  compiler_version = pkgs.rust_bin.inputs.source.version,
  compiler_name = pkgs.rust_bin.name,
  compiler_source_name = pkgs.rust_bin.inputs.source.name,
  compiler_source_hash = pkgs.rust_bin.inputs.source.object_hash,
  std_version = pkgs.rust_std_native_musl.inputs.source.version,
  std_name = pkgs.rust_std_native_musl.name,
  source_name = pkgs.rust_std_native_musl.inputs.source.name,
  source_url = pkgs.rust_std_native_musl.inputs.source.origin.url,
  source_hash = pkgs.rust_std_native_musl.inputs.source.object_hash,
  builders_have_version = std.record.has_field "version" pkgs.rust_bin || std.record.has_field "version" pkgs.rust_std_native_musl,
  builders_have_hash = std.record.has_field "source_object_hash" pkgs.rust_bin || std.record.has_field "source_object_hash" pkgs.rust_std_native_musl,
} in
{
  original = summary (package_set []),
  inherited = summary (package_set [compiler_overlay]),
  explicit = summary (package_set [compiler_overlay, fun _final => fun prev => {
    rust_std_native_musl_src = prev.rust_std_native_musl_src & { version = "8.7.6" },
  }]),
  source_replacement = summary (package_set [compiler_overlay, fun _final => fun _prev => {
    rust_std_native_musl_src = {
      version = "6.5.4",
      name = "replacement-rust-std-source",
      tag = "Source",
      object_hash = "dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd",
      origin = { tag = "Http", url = "https://example.invalid/replacement-rust-std.tar.xz" },
    },
  }]),
  input = summary (package_set [compiler_overlay, fun _final => fun prev => {
    rust_std_native_musl = prev.rust_std_native_musl & {
      inputs.source | force = {
        version = "7.6.5",
        name = "custom-rust-std-source",
        tag = "Source",
        object_hash = "cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc",
        origin = { tag = "Http", url = "https://example.invalid/custom-rust-std.tar.xz" },
      },
    },
  }]),
}
EOF_NICKEL
jq -e '
  .original.compiler_version == .original.std_version
  and .inherited.compiler_version == "9.8.7"
  and .inherited.std_version == "9.8.7"
  and .inherited.compiler_name == "rust-bin-9.8.7"
  and .inherited.compiler_source_name == "rust-bin-src-9.8.7"
  and .inherited.compiler_source_hash == "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
  and .explicit.compiler_version == "9.8.7"
  and .explicit.std_version == "8.7.6"
  and .source_replacement.compiler_version == "9.8.7"
  and .source_replacement.std_version == "6.5.4"
  and .source_replacement.std_name == "rust-std-native-musl-6.5.4"
  and .source_replacement.source_name == "replacement-rust-std-source"
  and .source_replacement.source_url == "https://example.invalid/replacement-rust-std.tar.xz"
  and .source_replacement.source_hash == "dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd"
  and .input.compiler_version == "9.8.7"
  and .input.std_version == "7.6.5"
  and .input.std_name == "rust-std-native-musl-7.6.5"
  and .input.source_name == "custom-rust-std-source"
  and .input.source_hash == "cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc"
  and all(.original, .inherited, .explicit, .source_replacement, .input;
    (.builders_have_version | not) and (.builders_have_hash | not)
  )
  and all(.inherited, .explicit;
    .std_name == ("rust-std-native-musl-" + .std_version)
    and .source_name == ("rust-std-x86-64-unknown-linux-musl-src-" + .std_version)
    and .source_url == ("https://static.rust-lang.org/dist/rust-std-" + .std_version + "-x86_64-unknown-linux-musl.tar.xz")
    and .source_hash == "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
  )
' "${temporary}/rust-std.json" >/dev/null

# Smoke tests must exercise the final public bundle, also through test_all.
# Replace only the bundle and check environment to keep lowering small.
nickel export --format json >"${temporary}/bundle-tests.json" <<EOF_NICKEL
let recipe = import "${repo_root}/recipe-lib.ncl" in
let child = import "${temporary}/child.ncl" in
let package_set = import "${repo_root}/bobrpkgs.ncl" in
let original = package_set [] in
let cases = [
  { bundle_attr = "host_bundle_test_mesa", test_attr = "test_host_bundle_test_mesa" },
  { bundle_attr = "host_bundle_qemu", test_attr = "test_host_bundle_qemu" },
  { bundle_attr = "host_bundle_qemu_weston", test_attr = "test_host_bundle_qemu_weston" },
  { bundle_attr = "host_bundle_qemu_gnome", test_attr = "test_host_bundle_qemu_gnome" },
] in
let test_case = fun args => fun renamed =>
  let replacement = {
    name = if renamed then "overlay-%{args.bundle_attr}" else (std.record.get args.bundle_attr original).name,
    tag = "Source",
    object_hash = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
  } in
  let pkgs = package_set [fun _final => fun _prev => {
    "%{args.bundle_attr}" = replacement,
    oci_buildpack_deps_rootfs = {
      name = "fixture-check-rootfs",
      tag = "Source",
      object_hash = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",
    },
  }] in
  let check = std.record.get args.test_attr pkgs in
  let group = child pkgs.test_all.inputs pkgs.test_host_bundles.name in
  let parent_check = child group.inputs check.name in
  {
    expected_name = replacement.name,
    actual_name = check.inputs.bundle.name,
    actual_tag = check.inputs.bundle.tag,
    parent_name = parent_check.inputs.bundle.name,
    parent_tag = parent_check.inputs.bundle.tag,
    parent_hash = if parent_check.inputs.bundle.tag == "Source" then parent_check.inputs.bundle.object_hash else null,
    config_unchanged = check.config == (std.record.get args.test_attr original).config,
    lowered = if check.inputs.bundle.tag == "Source" then
      recipe.to_request { recipes_path = "${repo_root}" } pkgs check else null,
  }
in
std.array.flat_map (fun args => [test_case args false, test_case args true]) cases
EOF_NICKEL
jq -e '
  length == 8 and all(.[];
    .actual_name == .expected_name and .actual_tag == "Source"
    and .parent_name == .expected_name and .parent_tag == "Source"
    and .parent_hash == "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
    and .config_unchanged
    and .lowered[.lowered.root.inputs.bundle].name == .expected_name
    and .lowered[.lowered.root.inputs.bundle].tag == "Source"
    and .lowered[.lowered.root.inputs.bundle].object_hash == "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
  )
' "${temporary}/bundle-tests.json" >/dev/null

# Interpreter consumers must follow the selected interpreter, not a local copy.
nickel export <<EOF_NICKEL | jq -e '
  [.perl_steps[] | select(.name == "configure" or .name == "build" or .name == "install")
    | [.name, .env.PERL_API_VERSION]]
  == [["configure", "5.44"], ["build", "5.44"], ["install", "5.44"]]
  and (.perl_runtime | index("perl-5.44.1") != null)
  and (.python_runtime | index("python-3.15.0") != null)
  and .final == "local-python" and .bootstrap == "shared-python"
' >/dev/null
let recipe = import "${repo_root}/recipe-lib.ncl" in
let pkgs = (import "${repo_root}/bobrpkgs.ncl") [
  fun _final => fun prev => {
    perl_src = prev.perl_src & { version = "5.44.1" },
    python_src = prev.python_src & { name | force = "shared-python" },
    python = prev.python & {
      inputs.source | force = prev.python_src & {
        name | force = "local-python",
        version = "3.15.0",
      },
    },
  },
] in
let runtime = fun pkg => std.array.map (fun dep => dep.name) (recipe.runtime_deps pkg) in
{
  perl_steps = pkgs.perl.config.steps,
  perl_runtime = runtime pkgs.perl_xml_parser,
  python_runtime = runtime pkgs.python_flit_core,
  final = pkgs.python.inputs.source.name,
  bootstrap = pkgs.python_gen1.inputs.source.name,
}
EOF_NICKEL

# Check actual graph edges, including an override invisible to name checks.
nickel export --format json >"${temporary}/gzip.json" <<EOF_NICKEL
let recipe = import "${repo_root}/recipe-lib.ncl" in
let package_set = import "${repo_root}/bobrpkgs.ncl" in
let shared_overlay = fun _final => fun prev => {
  gzip_src = prev.gzip_src & {
    object_hash = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
    origin | force = { tag = "Http", url = "https://example.invalid/shared" },
  },
} in
let local_overlay = fun _final => fun prev => {
  gzip = prev.gzip & {
    inputs.source | force = {
      tag = "Source",
      name = "private-gzip",
      version = "7.6.5",
      object_hash = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",
      origin = { tag = "Http", url = "https://example.invalid/local" },
    },
  },
} in
let run = fun overlays =>
  let pkgs = package_set overlays in
  recipe.to_request { recipes_path = "${repo_root}" } pkgs pkgs.gzip
in
{
  original = (package_set []).gzip_src.name,
  gen1 = (package_set []).gzip_gen1.name,
  shared = run [shared_overlay],
  local = run [shared_overlay, local_overlay],
}
EOF_NICKEL
jq -e '
  def source: .[.[.root.inputs.tree].inputs.source];
  def bootstrap($gen1):
    . as $graph | [.[] | select(.name == $gen1)] |
    select(length == 1) | $graph[.[0].inputs.tree] | $graph[.inputs.source];
  .original as $name | .gen1 as $gen1 |
  {tag:"Source", name:$name, object_hash:("a" * 64),
   origin:{tag:"Http", url:"https://example.invalid/shared"}} as $expected |
  (.shared | source) == $expected
  and (.shared | bootstrap($gen1)) == $expected
  and (.local | bootstrap($gen1)) == $expected
  and .local.root.name == "gzip-7.6.5"
  and (.local | source) == {tag:"Source", name:"private-gzip", object_hash:("b" * 64),
                             origin:{tag:"Http", url:"https://example.invalid/local"}}
' "${temporary}/gzip.json" >/dev/null

echo "recipe overlay tests passed"
