#!/usr/bin/env bash

# Check recipe-lib lowering, closures, Source origins and GCC runtime wiring.

set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
tmpdir="$(mktemp -d)"
trap 'rm -rf "${tmpdir}"' EXIT

cat > "${tmpdir}/check-private-top-level-fields.ncl" <<EOF_INNER
let recipe = import "${repo_root}/recipe-lib.ncl" in
let tree = {
  version | default = "1",
  name = "tree-%{version}",
  tag = "Tree",
  config = {
    tree = {
      entries = [
        {
          type = "file",
          path = "version.txt",
          text = version,
          executable = false,
        },
      ],
    },
  },
  inputs = {},
} & { version = "2" } in
recipe.to_request { recipes_path = "/recipes" } {} tree
EOF_INNER

private_top_level_fields_json="$(
  cd "${tmpdir}" &&
    nickel export check-private-top-level-fields.ncl --format json
)"

jq -e '
  .root.name == "tree-2"
  and (.root | has("version") | not)
  and .root.config.tree.entries[0].text == "2"
' <<<"${private_top_level_fields_json}" >/dev/null

cat > "${tmpdir}/check-synthetic-lowering.ncl" <<EOF_INNER
let recipe = import "${repo_root}/recipe-lib.ncl" in
let source_src = {
  name = "src",
  tag = "Source",
  object_hash = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
  origin = {
    tag = "Http",
    url = "https://example.invalid/src.tar.xz",
  },
} in
let rootfs_tree = {
  name = "rootfs-tree",
  tag = "Tree",
  config = {
    tree = {
      entries = [{ type = "dir", path = "bin" }],
    },
  },
  inputs = {},
} in
let patch_src = {
  name = "patch-src",
  tag = "Source",
  object_hash = "dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd",
  origin = {
    tag = "Http",
    url = "https://example.invalid/a.patch",
    unpack = false,
  },
} in
let patch_extra_src = {
  name = "patch-extra-src",
  tag = "Source",
  object_hash = "eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee",
  origin = {
    tag = "Http",
    url = "https://example.invalid/b.patch",
    unpack = false,
  },
} in
let aux_src = {
  name = "aux-src",
  tag = "Source",
  object_hash = "ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff",
  origin = {
    tag = "Http",
    url = "https://example.invalid/aux.txt",
    unpack = false,
  },
} in
recipe.to_request { recipes_path = "/recipes" } {} {
  name = "pkg",
  tag = "AutotoolsStageRootfs",
  config = {
    in_tree = true,
    source_subdir = "subdir",
    pre_configure = {
      name = "pre",
      run_as = "build-user",
      argv = ["true"],
    },
  },
  inputs = {
    _rootfs = rootfs_tree,
    source = source_src,
    patch_extra = patch_extra_src,
    patch = patch_src,
    aux = aux_src,
  },
}
EOF_INNER

synthetic_lowering_json="$(
  cd "${tmpdir}" &&
    nickel export check-synthetic-lowering.ncl --format json
)"

jq -e '
  .[.root.inputs.tree] as $s
  | .root.tag == "TreeMove"
  and .root.config.strip_prefix == "stage"
  and $s.tag == "SandboxInstall"
  and $s.config.steps[0].name == "bobr_prepare_source"
  and $s.config.steps[0].env.BOBR_SOURCE_INPUT == "@{source}"
  and $s.config.steps[0].env.BOBR_SOURCE_DIR == "@{build}/source"
  and $s.config.steps[0].env.BOBR_SYNTHETIC_COMMON == "@{synthetic_common}"
  and $s.config.steps[0].env.BOBR_PATCH_INPUTS == "@{patch} @{patch_extra}"
  and [$s.config.steps[].name] == ["bobr_prepare_source", "pre", "bobr_configure", "bobr_build", "bobr_install"]
  and $s.config.steps[1].cwd == "@{build}/source/subdir"
  and $s.config.script_config.in_tree == "true"
  and ($s.config.script_config | has("in-tree") | not)
  and ($s.inputs | has("_rootfs"))
  and ($s.inputs | has("script"))
  and ($s.inputs | has("synthetic_common"))
  and .[$s.inputs.script].tag == "Source"
  and ([.[] | select(.tag == "Source")] | length)
      == ([.[] | select(.tag == "Source" and has("origin"))] | length)
' <<<"${synthetic_lowering_json}" >/dev/null

cat > "${tmpdir}/build-env.ncl" <<EOF_INNER
let recipe = import "${repo_root}/recipe-lib.ncl" in
let source_src = {
  name = "src",
  tag = "Source",
  object_hash = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
  origin = {
    tag = "Http",
    url = "https://example.invalid/src.tar.xz",
  },
} in
let tree = fun name => fun runtime => {
  include name,
  tag = "Tree",
  deps = { build = [], include runtime },
  config.tree.entries = [{ type = "dir", path = "bin" }],
  inputs = {},
} in
let common = tree "common" [] in
let lib = tree "lib" [] in
let tool = tree "tool" [lib] in
let pkgs = {
  base_filesystem = tree "base" [],
  linux_headers = common,
  glibc = common,
  binutils = common,
  gcc = common,
  bash = common,
  make = common,
  coreutils = common,
  gawk = common,
  sed = common,
  grep = common,
  tar = common,
  gzip = common,
  bzip2 = common,
  xz = common,
  patch = common,
  findutils = common,
  diffutils = common,
  autoconf = common,
  m4 = common,
  perl = common,
  pkgconf = tree "pkgconf" [],
  python = tree "python" [],
  meson = common,
  ninja = common,
  python_setuptools = common,
  python_packaging = common,
} in
let lower = fun tag => fun build =>
  recipe.to_request { recipes_path = "/recipes" } pkgs {
    name = "pkg",
    include tag,
    deps = { include build, runtime = [] },
    config = {},
    inputs.source = source_src,
  }
in
let rec cycle = {
  left = tree "left-runtime" [cycle.right],
  right = tree "right-runtime" [cycle.left],
} in
{
  direct = lower "Autotools" [lib, tool, tool],
  transitive = lower "Autotools" [tool],
  meson = lower "Meson" [tool],
  cyclic = lower "Autotools" [cycle.left],
}
EOF_INNER

nickel export <<EOF_INNER | jq -e '
  def environment:
    select(.root.tag == "SandboxInstall")
    | . as $graph | .[.root.inputs._rootfs] | select(.tag == "TreeMerge")
    | [.inputs[] as $id | $graph[$id].name] | sort;
  (.direct | environment) == ["base", "common", "lib", "tool"]
  and (.transitive | environment) == ["base", "common", "lib", "tool"]
  and (.meson | environment) == ["base", "common", "lib", "pkgconf", "python", "tool"]
' >/dev/null
std.record.remove "cyclic" (import "${tmpdir}/build-env.ncl")
EOF_INNER

if (cd "${tmpdir}" && nickel export --field cyclic build-env.ncl --format json >"${tmpdir}/cycle.out" 2>"${tmpdir}/cycle.err"); then
  echo "expected runtime dependency cycle failure for Autotools" >&2
  exit 1
fi
if ! rg "runtime dependency cycle: left-runtime -> right-runtime -> left-runtime" "${tmpdir}/cycle.err" >/dev/null; then
  echo "expected runtime dependency cycle diagnostic for Autotools" >&2
  cat "${tmpdir}/cycle.err" >&2
  exit 1
fi

cat > "${tmpdir}/check-tree-subset-lowering.ncl" <<EOF_INNER
let recipe = import "${repo_root}/recipe-lib.ncl" in
let rootfs_tree = {
  name = "rootfs-tree",
  tag = "Tree",
  config = {
    tree = {
      entries = [{ type = "dir", path = "bin" }],
    },
  },
  inputs = {},
} in
let input_tree = {
  name = "input-tree",
  tag = "Tree",
  config = {
    tree = {
      entries = [{ type = "dir", path = "usr/lib" }],
    },
  },
  inputs = {},
} in
recipe.to_request { recipes_path = "/recipes" } { system_rootfs_0 = rootfs_tree } {
  name = "pkg-subset",
  tag = "TreeSubset",
  config = {
    include = ["usr/lib/libfoo.so*"],
  },
  inputs = {
    tree = input_tree,
  },
}
EOF_INNER

tree_subset_lowering_json="$(
  cd "${tmpdir}" &&
    nickel export check-tree-subset-lowering.ncl --format json
)"

jq -e '
  .root.tag == "TreeSubset"
  and .root.name == "pkg-subset"
  and .root.config.include[0] == "usr/lib/libfoo.so*"
  and (.root.inputs | has("tree"))
  and (.root.inputs | has("_rootfs") | not)
  and (.root.inputs | has("script") | not)
  and .[.root.inputs.tree].name == "input-tree"
' <<<"${tree_subset_lowering_json}" >/dev/null

cat > "${tmpdir}/check-recipe-split-libs-helper.ncl" <<EOF_INNER
let recipe = import "${repo_root}/recipe-lib.ncl" in
let base = {
  name = "systemd-257.8",
  tag = "Tree",
  config = {
    tree = {
      entries = [{ type = "dir", path = "usr/lib" }],
    },
  },
  inputs = {},
} in
{
  single = recipe.split.libs base "usr/lib/libsystemd.so*",
  many = recipe.split.libs base [
    "usr/lib/libsystemd.so*",
    "usr/lib/libudev.so*",
  ],
}
EOF_INNER

recipe_split_libs_helper_json="$(
  cd "${tmpdir}" &&
    nickel export check-recipe-split-libs-helper.ncl --format json
)"

jq -e '
  .single.name == "systemd-libs-257.8"
  and .single.tag == "TreeSubset"
  and .single.config.include == ["usr/lib/libsystemd.so*"]
  and .single.inputs.tree.name == "systemd-257.8"
  and (.single | has("deps") | not)
  and .many.config.include == ["usr/lib/libsystemd.so*", "usr/lib/libudev.so*"]
' <<<"${recipe_split_libs_helper_json}" >/dev/null

cat > "${tmpdir}/check-runtime-roots-collection.ncl" <<EOF_INNER
let recipe = import "${repo_root}/recipe-lib.ncl" in
let plain_tree = fun name => {
  include name,
  tag = "Tree",
  config = {
    tree = {
      entries = [{ type = "dir", path = name }],
    },
  },
  inputs = {},
} in
let runtime_tree = fun name => fun build => fun runtime =>
  plain_tree name
  & {
    deps = { include [build, runtime] },
  }
in
let runtime_leaf = runtime_tree "runtime-leaf" [] [] in
let runtime_mid = runtime_tree "runtime-mid" [] [runtime_leaf] in
let build_dep = runtime_tree "build-dep" [] [] in
let ignored = plain_tree "ignored" in
let package = {
  name = "package",
  tag = "SandboxStageDeps",
  deps = {
    build = [build_dep],
    runtime = [runtime_mid],
  },
  config = {
    steps = [{
      name = "install",
      run_as = "root",
      cwd = "/stage",
      argv = ["/bin/sh", "-c", "true"],
    }],
  },
  inputs = { source = ignored },
} in
let pkgs = {
  base_filesystem = plain_tree "base-filesystem",
  bash = plain_tree "bash",
  tar = plain_tree "tar",
  gzip = plain_tree "gzip",
  bzip2 = plain_tree "bzip2",
  xz = plain_tree "xz",
  patch = plain_tree "patch",
} in
let root = {
  name = "root",
  tag = "Group",
  config = {},
  inputs = {
    package_input = package,
    duplicate = package,
    ignored_input = ignored,
  },
} in
let roots = recipe.collect_runtime_roots pkgs root in
{
  names = std.record.fields roots,
  package_tag = (std.record.get "package" roots).tag,
  package_runtime =
    std.array.map (fun dep => dep.name) (recipe.runtime_deps (std.record.get "package" roots)),
}
EOF_INNER

runtime_roots_collection_json="$(
  cd "${tmpdir}" &&
    nickel export check-runtime-roots-collection.ncl --format json
)"

jq -e '
  .names == ["build-dep", "package", "runtime-leaf", "runtime-mid"]
  and .package_tag == "SandboxStageDeps"
  and .package_runtime == ["runtime-mid"]
' <<<"${runtime_roots_collection_json}" >/dev/null

cat > "${tmpdir}/check-runtime-roots-cycle.ncl" <<EOF_INNER
let recipe = import "${repo_root}/recipe-lib.ncl" in
let rec cycle = {
  left = {
    name = "cycle-left",
    tag = "Tree",
    deps = { build = [], runtime = [cycle.right] },
    config = { tree = { entries = [{ type = "dir", path = "left" }] } },
    inputs = {},
  },
  right = {
    name = "cycle-right",
    tag = "Tree",
    deps = { build = [], runtime = [cycle.left] },
    config = { tree = { entries = [{ type = "dir", path = "right" }] } },
    inputs = {},
  },
} in
std.record.fields (recipe.collect_runtime_roots {} cycle.left)
EOF_INNER

runtime_roots_cycle_json="$(
  cd "${tmpdir}" &&
    nickel export check-runtime-roots-cycle.ncl --format json
)"

jq -e '. == ["cycle-left", "cycle-right"]' \
  <<<"${runtime_roots_cycle_json}" >/dev/null

cat > "${tmpdir}/check-collected-runtime-closure-lowering.ncl" <<EOF_INNER
let recipe = import "${repo_root}/recipe-lib.ncl" in
let runtime_tree = fun name => fun build => fun runtime => {
  include name,
  tag = "Tree",
  deps = { include [build, runtime] },
  config = {
    tree = {
      entries = [{ type = "dir", path = name }],
    },
  },
  inputs = {},
} in
let base = runtime_tree "base-filesystem" [] [] in
let build_only = runtime_tree "build-only" [] [] in
let runtime_leaf = runtime_tree "runtime-leaf" [] [] in
let runtime_mid = runtime_tree "runtime-mid" [] [runtime_leaf] in
let package = runtime_tree "package" [build_only] [runtime_mid] in
let world = {
  name = "world",
  tag = "Group",
  config = {},
  inputs = { package_input = package },
} in
let pkgs = { base_filesystem = base } in
let roots = recipe.collect_runtime_roots pkgs world in
let collected_package = std.record.get "package" roots in
recipe.to_request { recipes_path = "/recipes" } pkgs {
  name = "check-runtime-closure-package",
  tag = "RootfsClosure",
  config = {},
  inputs = { root = collected_package },
}
EOF_INNER

collected_runtime_closure_json="$(
  cd "${tmpdir}" &&
    nickel export check-collected-runtime-closure-lowering.ncl --format json
)"

# A per-package closure contains the package, the transitive runtime closure,
# and base_filesystem. Build-only dependencies must not leak into it.
jq -e '
  .root.tag == "TreeMerge"
  and .root.name == "check-runtime-closure-package"
  and ([.[] | select(.name == "base-filesystem")] | length == 1)
  and ([.[] | select(.name == "package")] | length == 1)
  and ([.[] | select(.name == "runtime-mid")] | length == 1)
  and ([.[] | select(.name == "runtime-leaf")] | length == 1)
  and ([.[] | select(.name == "build-only")] | length == 0)
  and (.root.inputs | length == 4)
' <<<"${collected_runtime_closure_json}" >/dev/null

cat > "${tmpdir}/check-rootfs-closure-lowering.ncl" <<EOF_INNER
let recipe = import "${repo_root}/recipe-lib.ncl" in
let base_tree = {
  name = "base-filesystem",
  tag = "Tree",
  config = {
    tree = {
      entries = [{ type = "dir", path = "bin" }],
    },
  },
  inputs = {},
} in
let leaf_runtime = {
  name = "leaf-runtime",
  tag = "Tree",
  deps = {
    build = [],
    runtime = [],
  },
  config = {
    tree = {
      entries = [{ type = "dir", path = "leaf" }],
    },
  },
  inputs = {},
} in
let tool_runtime = {
  name = "tool-runtime",
  tag = "Tree",
  deps = {
    build = [],
    runtime = [leaf_runtime],
  },
  config = {
    tree = {
      entries = [{ type = "dir", path = "tool" }],
    },
  },
  inputs = {},
} in
let no_deps_runtime = {
  name = "no-deps-runtime",
  tag = "Tree",
  config = {
    tree = {
      entries = [{ type = "dir", path = "no-deps" }],
    },
  },
  inputs = {},
} in
recipe.to_request { recipes_path = "/recipes" } { base_filesystem = base_tree } {
  name = "pkg-rootfs",
  tag = "RootfsClosure",
  config = {},
  inputs = {
    tool = tool_runtime,
    no_deps = no_deps_runtime,
    duplicate_tool = tool_runtime,
  },
}
EOF_INNER

rootfs_closure_lowering_json="$(
  cd "${tmpdir}" &&
    nickel export check-rootfs-closure-lowering.ncl --format json
)"

jq -e '
  .root.tag == "TreeMerge"
  and .root.name == "pkg-rootfs"
  and ([.[] | select(.name == "base-filesystem")] | length == 1)
  and ([.[] | select(.name == "tool-runtime")] | length == 1)
  and ([.[] | select(.name == "leaf-runtime")] | length == 1)
  and ([.[] | select(.name == "no-deps-runtime")] | length == 1)
  and (.root.inputs | length == 4)
' <<<"${rootfs_closure_lowering_json}" >/dev/null

cat > "${tmpdir}/check-rootfs-closure-cycle.ncl" <<EOF_INNER
let recipe = import "${repo_root}/recipe-lib.ncl" in
let base_tree = {
  name = "base-filesystem",
  tag = "Tree",
  config = {
    tree = {
      entries = [{ type = "dir", path = "bin" }],
    },
  },
  inputs = {},
} in
let rec cycle = {
  left = {
    name = "left-runtime",
    tag = "Tree",
    deps = {
      build = [],
      runtime = [cycle.right],
    },
    config = {
      tree = {
        entries = [{ type = "dir", path = "left" }],
      },
    },
    inputs = {},
  },
  right = {
    name = "right-runtime",
    tag = "Tree",
    deps = {
      build = [],
      runtime = [cycle.left],
    },
    config = {
      tree = {
        entries = [{ type = "dir", path = "right" }],
      },
    },
    inputs = {},
  },
} in
recipe.to_request { recipes_path = "/recipes" } { base_filesystem = base_tree } {
  name = "pkg-rootfs",
  tag = "RootfsClosure",
  config = {},
  inputs = {
    root = cycle.left,
  },
}
EOF_INNER

if (cd "${tmpdir}" && nickel export check-rootfs-closure-cycle.ncl --format json >"${tmpdir}/rootfs-cycle.out" 2>"${tmpdir}/rootfs-cycle.err"); then
  echo "expected runtime dependency cycle failure for RootfsClosure" >&2
  exit 1
fi
if ! rg "runtime dependency cycle: left-runtime -> right-runtime -> left-runtime" "${tmpdir}/rootfs-cycle.err" >/dev/null; then
  echo "expected runtime dependency cycle diagnostic for RootfsClosure" >&2
  cat "${tmpdir}/rootfs-cycle.err" >&2
  exit 1
fi

cat > "${tmpdir}/check-rootfs-closure-empty.ncl" <<EOF_INNER
let recipe = import "${repo_root}/recipe-lib.ncl" in
let base_tree = {
  name = "base-filesystem",
  tag = "Tree",
  config = {
    tree = {
      entries = [{ type = "dir", path = "bin" }],
    },
  },
  inputs = {},
} in
recipe.to_request { recipes_path = "/recipes" } { base_filesystem = base_tree } {
  name = "empty-rootfs",
  tag = "RootfsClosure",
  config = {},
  inputs = {},
}
EOF_INNER

if (cd "${tmpdir}" && nickel export check-rootfs-closure-empty.ncl --format json >"${tmpdir}/rootfs-empty.out" 2>"${tmpdir}/rootfs-empty.err"); then
  echo "expected empty input failure for RootfsClosure" >&2
  exit 1
fi
if ! rg "RootfsClosure 'empty-rootfs' must have at least one input" "${tmpdir}/rootfs-empty.err" >/dev/null; then
  echo "expected empty input diagnostic for RootfsClosure" >&2
  cat "${tmpdir}/rootfs-empty.err" >&2
  exit 1
fi

cat > "${tmpdir}/check-meson-synthetic-lowering.ncl" <<EOF_INNER
let recipe = import "${repo_root}/recipe-lib.ncl" in
let source_src = {
  name = "src",
  tag = "Source",
  object_hash = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
  origin = {
    tag = "Http",
    url = "https://example.invalid/src.tar.xz",
  },
} in
let rootfs_tree = {
  name = "rootfs-tree",
  tag = "Tree",
  config = {
    tree = {
      entries = [{ type = "dir", path = "bin" }],
    },
  },
  inputs = {},
} in
recipe.to_request { recipes_path = "/recipes" } {} {
  name = "pkg",
  tag = "MesonRootfs",
  config = {
    source_subdir = "subdir",
    setup_args = ["--buildtype=release"],
    pre_configure = {
      name = "pre",
      run_as = "build-user",
      argv = ["true"],
    },
  },
  inputs = {
    _rootfs = rootfs_tree,
    source = source_src,
  },
}
EOF_INNER

meson_synthetic_lowering_json="$(
  cd "${tmpdir}" &&
    nickel export check-meson-synthetic-lowering.ncl --format json
)"

jq -e '
  .root.tag == "SandboxInstall"
  and .root.config.steps[0].name == "bobr_prepare_source"
  and .root.config.steps[0].env.BOBR_SOURCE_DIR == "@{build}/source"
  and [.root.config.steps[].name] == ["bobr_prepare_source", "pre", "bobr_configure", "bobr_build", "bobr_install"]
  and .root.config.steps[1].cwd == "@{build}/source/subdir"
  and (.root.config.script_config | has("build_dir") | not)
' <<<"${meson_synthetic_lowering_json}" >/dev/null

cat > "${tmpdir}/check-sandbox-install-build-lowering.ncl" <<EOF_INNER
let recipe = import "${repo_root}/recipe-lib.ncl" in
let source_src = {
  name = "src",
  tag = "Source",
  object_hash = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
  origin = {
    tag = "Http",
    url = "https://example.invalid/src.tar.xz",
  },
} in
let base_tree = {
  name = "base-filesystem",
  tag = "Tree",
  config = { tree = { entries = [{ type = "dir", path = "bin" }] } },
  inputs = {},
} in
let tool_tree = {
  name = "sandbox-default-tool",
  tag = "Tree",
  deps = { build = [], runtime = [] },
  config = { tree = { entries = [{ type = "dir", path = "usr/bin" }] } },
  inputs = {},
} in
let build_dep_tree = {
  name = "sandbox-build-dep",
  tag = "Tree",
  deps = { build = [], runtime = [] },
  config = { tree = { entries = [{ type = "dir", path = "opt" }] } },
  inputs = {},
} in
# Only the sandbox default build deps + the recipe's own deps.build must exist
# in fake_pkgs; the build rootfs is base_filesystem + their runtime closure.
let fake_pkgs = {
  base_filesystem = base_tree,
  bash = tool_tree,
  tar = tool_tree,
  gzip = tool_tree,
  bzip2 = tool_tree,
  xz = tool_tree,
  patch = tool_tree,
} in
recipe.to_request { recipes_path = "/recipes" } fake_pkgs {
  name = "pkg",
  tag = "SandboxInstallDeps",
  deps = {
    build = [build_dep_tree],
    runtime = [],
  },
  config = {
    script_config = {},
    steps = [
      {
        name = "install",
        run_as = "root",
        cwd = "/",
        argv = ["/bin/sh", "-ec", "true"],
      },
    ],
  },
  inputs = {
    source = source_src,
  },
}
EOF_INNER

sandbox_install_build_lowering_json="$(
  cd "${tmpdir}" &&
    nickel export check-sandbox-install-build-lowering.ncl --format json
)"

# SandboxInstallDeps must lower to the low-level additive tag SandboxInstall
# (not the staging Sandbox), with a build rootfs derived from deps.build.
jq -e '
  .root.tag == "SandboxInstall"
  and (.root.inputs | has("_rootfs"))
  and .[.root.inputs._rootfs].tag == "TreeMerge"
  and ([.[.root.inputs._rootfs].inputs[] as $id | .[$id].name] | sort)
    == ["base-filesystem", "sandbox-build-dep", "sandbox-default-tool"]
  and .root.config.steps[0].name == "install"
' <<<"${sandbox_install_build_lowering_json}" >/dev/null

cat > "${tmpdir}/check-sandbox-stage-rootfs-lowering.ncl" <<EOF_INNER
let recipe = import "${repo_root}/recipe-lib.ncl" in
let source_src = {
  name = "src",
  tag = "Source",
  object_hash = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
  origin = {
    tag = "Http",
    url = "https://example.invalid/src.tar.xz",
  },
} in
let rootfs_tree = {
  name = "provided-rootfs",
  tag = "Tree",
  config = { tree = { entries = [{ type = "dir", path = "usr" }] } },
  inputs = {},
} in
# SandboxStageRootfs is self-rootfs: the recipe provides inputs._rootfs, so no
# fake_pkgs derivation is needed.
recipe.to_request { recipes_path = "/recipes" } {} {
  name = "pkg",
  tag = "SandboxStageRootfs",
  config = {
    script_config = {},
    steps = [
      {
        name = "install",
        run_as = "root",
        cwd = "/stage",
        argv = ["/bin/sh", "-ec", "true"],
      },
    ],
  },
  inputs = {
    _rootfs = rootfs_tree,
    source = source_src,
  },
}
EOF_INNER

sandbox_stage_rootfs_lowering_json="$(
  cd "${tmpdir}" &&
    nickel export check-sandbox-stage-rootfs-lowering.ncl --format json
)"

# SandboxStageRootfs must lower to a TreeMove(strip_prefix="stage") wrapping an
# additive SandboxInstall that keeps the recipe's steps and self-provided
# _rootfs.
jq -e '
  .root.tag == "TreeMove"
  and .root.config.strip_prefix == "stage"
  and (.root.inputs | has("tree"))
  and .[.root.inputs.tree].tag == "SandboxInstall"
  and .[.[.root.inputs.tree].inputs._rootfs].name == "provided-rootfs"
  and (.[.root.inputs.tree].config.steps[0].name == "install")
' <<<"${sandbox_stage_rootfs_lowering_json}" >/dev/null

# Unified graph lowering preserves Source origins and resolves RecipePath
# against the recipes checkout.
cat > "${tmpdir}/check-source-origin-lowering.ncl" <<EOF_INNER
let recipe = import "${repo_root}/recipe-lib.ncl" in
let tarball = {
  name = "src",
  tag = "Source",
  object_hash = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
  origin = { tag = "Http", url = "https://example.invalid/src.tar.xz" },
} in
let script = {
  name = "script",
  tag = "Source",
  object_hash = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",
  origin = { tag = "RecipePath", path = "synthetic/autotools-stage-install.sh" },
} in
recipe.to_request { recipes_path = "/recipes" } {} {
  name = "t",
  tag = "Tree",
  config = {},
  inputs = { a = tarball, b = script },
}
EOF_INNER

source_origin_json="$(
  cd "${tmpdir}" &&
    nickel export check-source-origin-lowering.ncl --format json
)"

jq -e '
  ([.[] | select(.tag == "Source")] | length == 2)
  and ([.[] | select(.name == "src" and .origin.tag == "Http")] | length == 1)
  and ([.[] | select(.name == "script" and .origin.tag == "Path" and .origin.path == "/recipes/synthetic/autotools-stage-install.sh")] | length == 1)
' <<<"${source_origin_json}" >/dev/null

# Check the real runtime split against the public providers, not versions.
cat > "${tmpdir}/check-gcc-runtime-split.ncl" <<EOF_INNER
let recipe = import "${repo_root}/recipe-lib.ncl" in
let pkgs = (import "${repo_root}/bobrpkgs.ncl") [] in
let wiring = fun package => {
  tag = package.tag,
  inputs = std.record.map (fun _ input => input.name) package.inputs,
  runtime = std.array.map (fun dep => dep.name) (recipe.runtime_deps package),
} in
let subset = fun package => wiring package & { include = package.config.include } in
{
  has_legacy_gcc_libs = std.record.has_field "gcc_libs" pkgs,
  gcc = pkgs.gcc.name,
  glibc = pkgs.glibc_libs.name,
  libgcc = pkgs.gcc_libgcc.name,
  baseline = pkgs.c_runtime.name,
  c_runtime = wiring pkgs.c_runtime,
  libgcc_s = subset pkgs.gcc_libgcc,
  libstdcxx = subset pkgs.gcc_libstdcxx,
  libgomp = subset pkgs.gcc_libgomp,
}
EOF_INNER

gcc_runtime_split_json="$(
  cd "${tmpdir}" &&
    nickel export check-gcc-runtime-split.ncl --format json
)"

jq -e '
  def subset(path; dep):
    {tag: "TreeSubset", inputs: {tree: .gcc}, include: [path], runtime: [dep]};
  (.has_legacy_gcc_libs | not)
  and .c_runtime == {
    tag: "TreeMerge", inputs: {glibc: .glibc, libgcc: .libgcc}, runtime: []
  }
  and .libgcc_s == subset("usr/lib/libgcc_s.so.1"; .glibc)
  and .libstdcxx == subset("usr/lib/libstdc++.so.6*"; .baseline)
  and .libgomp == subset("usr/lib/libgomp.so.1*"; .baseline)
' <<<"${gcc_runtime_split_json}" >/dev/null || {
  echo "unexpected GCC runtime split: ${gcc_runtime_split_json}" >&2
  exit 1
}

# A direct goal must reject invalid runtime metadata even without an audit or
# a consumer forcing its closure. The valid case exercises the same lowering.
check_runtime_deps() {
  nickel export --format json <<EOF_NICKEL
let recipe = import "${repo_root}/recipe-lib.ncl" in
let dep = { name = "tool", tag = "Group", config = {}, inputs = {} } in
let entry = { package = dep, reason = "external tool" } in
let node = {
  name = "consumer", tag = "Group", config = {}, inputs = {},
  deps = { build = [], runtime = $1, runtime_justified = $2 },
} in
recipe.to_request_goals { recipes_path = "/recipes" } {} [node]
EOF_NICKEL
}
check_runtime_deps '[]' '[entry]' >/dev/null
reject_runtime_deps() {
  if check_runtime_deps "$1" "$2" >/dev/null 2>&1; then
    echo "expected invalid runtime dependencies: $1 / $2" >&2
    exit 1
  fi
}
reject_runtime_deps '[dep, dep]' '[]'
reject_runtime_deps '[]' '[entry, entry]'
reject_runtime_deps '[dep]' '[entry]'
reject_runtime_deps '[]' '[{package = dep}]'
reject_runtime_deps '[]' '[{package = dep, reason = ""}]'
reject_runtime_deps '[]' '[{package = dep, reason = "  "}]'
reject_runtime_deps '[]' '[{reason = "missing package"}]'
reject_runtime_deps '[entry]' '[]'

# Replace a provider through the final package set. Compare the entire tiny
# request, not just dependency names: reason edits belong only to the audit.
nickel export --format json <<EOF_NICKEL > "${tmpdir}/runtime-policy.json"
let recipe = import "${repo_root}/recipe-lib.ncl" in
let package_set = import "${repo_root}/bobrpkgs.ncl" in
let tree = fun name => {
  include name, tag = "Tree", config.tree.entries = [], inputs = {},
} in
let request = fun why =>
  let pkgs = package_set [
    fun final => fun _prev => {
      base_filesystem = tree "base",
      oci_buildpack_deps_rootfs = tree "tools",
      provider = tree "original",
      world = tree "consumer" & {
        deps = {
          build = [],
          runtime = if why == "" then [final.provider] else [],
          runtime_justified = if why == "" then [] else [{package = final.provider, reason = why}],
        },
      },
    },
    fun _final => fun _prev => {
      provider = tree "replacement-2" & {
        deps = {build = [], runtime = [tree "transitive"]},
      },
    },
  ] in
  let graph = recipe.to_request_goals {recipes_path = "/recipes"} pkgs [pkgs.test_runtime_closures] in
  std.record.from_array (std.array.map (fun entry => {
    field = entry.value.name,
    value = entry.value,
  }) (std.record.to_array graph.nodes))
in
{ plain = request "", first = request "plugin", second = request "edited" }
EOF_NICKEL
jq -e '
  def without_policy: del(.["runtime-closure-audit"].config.script_config);
  (.plain | without_policy) == (.first | without_policy)
  and (.first | without_policy) == (.second | without_policy)
  and .first["runtime-closure-audit"].config.script_config.justifications ==
    [{subject:"consumer", dependency:"replacement-2", reason:"plugin"}]
  and .second["runtime-closure-audit"].config.script_config.justifications[0].reason == "edited"
  and .plain["runtime-closure-audit"].config.script_config.justifications == []
  and .first["check-runtime-replacement-2"] != null
  and .first["check-runtime-consumer"].config.script_config.runtime_dependencies ==
    {"_runtime_dep_n000":"replacement-2"}
  and (.first["check-runtime-closure-consumer"].inputs | length) == 4
  and .first.transitive != null and .first.original == null
' "${tmpdir}/runtime-policy.json" >/dev/null
