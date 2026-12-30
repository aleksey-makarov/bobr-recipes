# bindgen-cli is a build-only command used by Mesa's Rust NVK code. Its exact
# crate dependency graph is vendored from the upstream release lockfile by the
# generic Cargo builder.
let cargo = import "../../cargo.ncl" in
fun pkgs =>
  let matching_version = cargo.matching_version "bindgen" in

  let bindgen_src = {
    nvchecker = {
      source = "cratesio",
      cratesio = "bindgen-cli",
    },
    version | default = "0.73.2",
    name = "bindgen-src-%{version}",
    tag = "Source",
    object_hash
      | default
      = "5622e043625b6d1f32c84f53699690a44d1419e657879de26eb252699f5ebb7c",
    origin = {
      tag = "Http",
      url = "https://static.crates.io/crates/bindgen-cli/bindgen-cli-%{version}.crate",
    },
  }
  in

  let bindgen_crates = {
    version | default = "0.73.2",
    cargo_lock | default = import "Cargo.lock" as 'Toml,
    name = "bindgen-%{version}-crates",
    tag = "Bundle",
    config = {},
    inputs = cargo.vendor_inputs cargo_lock,
  }
  in

  let bindgen = {
    name = "bindgen-%{matching_version inputs.source.version inputs.crates.version}",
    tag = "Cargo",
    config = {},
    deps = {
      build = [],
      runtime = [
        pkgs.c_runtime,
      ],
      runtime_justified = [
        # clang-sys loads libclang at runtime.
        { package = pkgs.llvm_bin, reason = "bindgen loads libclang dynamically through clang-sys" },
      ],
    },
    inputs = {
      source = pkgs.bindgen_src,
      crates = pkgs.bindgen_crates,
    },
  }
  in

  {
    include [
      bindgen_src,
      bindgen_crates,
      bindgen,
    ],
  }
