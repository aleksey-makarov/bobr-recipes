let recipe = import "../recipe-lib.ncl" in

fun pkgs =>
  let flex_src = {
    nvchecker = {
      source = "git",
      git = "https://github.com/westes/flex.git",
      include_regex = "v\\d+(?:\\.\\d+)+",
      prefix = "v",
    },
    version | default = "2.7.27",
    name = "flex-src-%{version}",
    tag = "Source",
    object_hash | default = "f879034ee6878327c88efd6f61a715437113d5a6e072644a652f5461e13a97b3",
    origin = {
      tag = "Http",
      url = "https://github.com/westes/flex/releases/download/v%{version}/flex-%{version}.tar.gz",
    },
  }
  in

  let flex = {
    name = "flex-%{inputs.source.version}",
    tag = "AutotoolsStageRootfs",
    deps = {
      build = [],
      runtime = [
        pkgs.c_runtime,
      ],
      runtime_justified = [
        { package = pkgs.m4, reason = "flex executes GNU M4 to expand its scanner skeleton" },
      ],
    },
    config = {
      configure_args = [
        "--disable-nls",
      ],
    },
    inputs = {
      _rootfs = recipe.bootstrap_toolchain_rootfs pkgs "flex-build-rootfs" [],
      source = pkgs.flex_src,
    },
  }
  in

  {
    include [
      flex_src,
      flex,
    ],
  }
