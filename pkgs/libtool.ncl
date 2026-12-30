fun pkgs =>
  let libtool_src = {
    nvchecker = {
      source = "git",
      git = "https://git.savannah.gnu.org/git/libtool.git",
      include_regex = "v\\d+(?:\\.\\d+)+",
      prefix = "v",
    },
    version | default = "2.6.2",
    name = "libtool-src-%{version}",
    tag = "Source",
    object_hash | default = "2ef1067c16c97db930fd740cc9bc3d3ba9a583804ae5ac42cc3e8719e49e191e",
    origin = {
      tag = "Http",
      url = [
        "https://ftp.gnu.org/gnu/libtool/libtool-%{version}.tar.xz",
        "https://mirrors.kernel.org/gnu/libtool/libtool-%{version}.tar.xz",
      ],
    },
  }
  in

  let libtool = {
    name = "libtool-%{inputs.source.version}",
    tag = "Autotools",
    deps = {
      build = [],
      runtime = [
        pkgs.c_runtime,
        pkgs.bash,
        pkgs.coreutils,
      ],
      runtime_justified = [
        { package = pkgs.sed, reason = "libtool and libtoolize execute sed" },
        { package = pkgs.grep, reason = "libtool and libtoolize execute grep" },
        { package = pkgs.autoconf, reason = "libtool and libtoolize execute autoconf" },
        { package = pkgs.m4, reason = "libtoolize executes GNU M4" },
      ],
    },
    config = {
      post_install = {
        name = "remove_static_libltdl",
        run_as = "root",
        argv = [
          "rm",
          "-fv",
          "/usr/lib/libltdl.a",
        ],
      },
    },
    inputs = {
      source = pkgs.libtool_src,
    },
  }
  in

  {
    include [
      libtool_src,
      libtool,
    ],
  }
