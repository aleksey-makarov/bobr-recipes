fun pkgs =>
  let glmark2_src = {
    nvchecker = {
      source = "git",
      git = "https://github.com/glmark2/glmark2.git",
      include_regex = "\\d+(?:\\.\\d+)+",
    },
    version | default = "2023.01",
    name = "glmark2-src-%{version}",
    tag = "Source",
    object_hash | default = "8fece3fc323b643644a525be163dc4931a4189971eda1de8ad4c1712c5db3d67",
    origin = {
      tag = "Http",
      url = "https://github.com/glmark2/glmark2/archive/refs/tags/%{version}.tar.gz",
    },
  }
  in

  let data_path_environment_patch = {
    name = "glmark2-data-path-environment-patch",
    tag = "Source",
    object_hash =
      import "data-path-environment.patch.fsobj-hash" as 'Text,
    origin = {
      tag = "RecipePath",
      path = "pkgs/glmark2/data-path-environment.patch",
    },
  }
  in

  let glmark2 = {
    name = "glmark2-%{inputs.source.version}",
    tag = "Meson",
    deps = {
      build = [
        pkgs.mesa,
        pkgs.libglvnd,
        pkgs.libjpeg_turbo,
        pkgs.libpng,
        pkgs.wayland,
        pkgs.wayland_protocols,
        pkgs.pkgconf,
      ],
      runtime = [
        pkgs.c_runtime,
        pkgs.gcc_libstdcxx,
        pkgs.libjpeg_turbo,
        pkgs.libpng,
        pkgs.wayland,
      ],
      runtime_justified = [
        { package = pkgs.mesa, reason = "glmark2 needs Mesa as its EGL and OpenGL vendor implementation" },
        { package = pkgs.libglvnd, reason = "glmark2 loads the GLVND EGL and OpenGL dispatch libraries" },
      ],
    },
    config = {
      setup_args = [
        "--buildtype=release",
        "--libdir=/usr/lib",
        "-Dflavors=wayland-gl,wayland-glesv2",
        "-Ddata-path=/usr/share/glmark2",
      ],
      post_install = {
        name = "check_install",
        run_as = "root",
        argv = [
          "/bin/sh",
          "-ec",
          m%"
            test -x /usr/bin/glmark2-wayland
            test -x /usr/bin/glmark2-es2-wayland
            test -d /usr/share/glmark2
            test ! -e /usr/bin/glmark2
          "%,
        ],
      },
    },
    inputs = {
      source = pkgs.glmark2_src,
      patch_data_path_environment = data_path_environment_patch,
    },
  }
  in

  {
    include [
      glmark2_src,
      glmark2,
    ],
  }
