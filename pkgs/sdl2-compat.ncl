fun pkgs =>
  let sdl2_compat_src = {
    nvchecker = {
      source = "git",
      git = "https://github.com/libsdl-org/sdl2-compat.git",
      include_regex = "release-\\d+(?:\\.\\d+)+",
      prefix = "release-",
    },
    version | default = "2.32.76",
    name = "sdl2-compat-src-%{version}",
    tag = "Source",
    object_hash | default = "1aa4e02dd19f37a13b6aa0096e86726162838431d51a791d6a60b6975440fe57",
    origin = {
      tag = "Http",
      url = "https://github.com/libsdl-org/sdl2-compat/archive/refs/tags/release-%{version}.tar.gz",
    },
  }
  in

  let sdl2_compat = {
    name = "sdl2-compat-%{inputs.source.version}",
    tag = "Cmake",
    deps = {
      build = [
        pkgs.sdl3,
      ],
      # sdl2-compat opens libSDL3 dynamically, so this dependency must be
      # explicit even though it is not visible through DT_NEEDED.
      runtime = [
        pkgs.c_runtime,
      ],
      runtime_justified = [
        { package = pkgs.sdl3, reason = "sdl2-compat dlopens libSDL3.so.0" },
      ],
    },
    config = {
      cmake_args = [
        "-DCMAKE_BUILD_TYPE=Release",
        "-DCMAKE_INSTALL_LIBDIR=lib",
        "-DSDL2COMPAT_TESTS=OFF",
        "-DSDL2COMPAT_X11=OFF",
      ],
      post_install = {
        name = "install_sdl2_pkgconfig_alias",
        run_as = "root",
        argv = [
          "/bin/sh",
          "-ec",
          m%"
            test -s /usr/lib/libSDL2-2.0.so.0
            test -s /usr/lib/pkgconfig/sdl2-compat.pc
            test ! -e /usr/lib/pkgconfig/sdl2.pc
            ln -s sdl2-compat.pc /usr/lib/pkgconfig/sdl2.pc
          "%,
        ],
      },
    },
    inputs = {
      source = pkgs.sdl2_compat_src,
    },
  }
  in

  {
    include [
      sdl2_compat_src,
      sdl2_compat
    ],
  }
