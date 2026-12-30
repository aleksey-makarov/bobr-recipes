fun pkgs =>
  let libxkbcommon_src = {
    nvchecker = {
      source = "git",
      git = "https://github.com/xkbcommon/libxkbcommon.git",
      include_regex = "xkbcommon-\\d+(?:\\.\\d+)+",
      prefix = "xkbcommon-",
    },
    version | default = "1.13.3",
    name = "libxkbcommon-src-%{version}",
    tag = "Source",
    object_hash | default = "b50339154ec5351fe985cfa874cd3367e1e656b2688a1f23f3ed856fbb94d6f2",
    origin = {
      tag = "Http",
      url = "https://github.com/xkbcommon/libxkbcommon/archive/refs/tags/xkbcommon-%{version}.tar.gz",
    },
  }
  in

  # Keymap compiler used by the compositor. x11/wayland integrations are off;
  # keymap data comes from xkeyboard-config at the default config root. The
  # xkbregistry library (libxml2-backed) is on -- mutter links it unconditionally.
  let libxkbcommon = {
    name = "libxkbcommon-%{inputs.source.version}",
    tag = "Meson",
    deps = {
      build = [
        pkgs.bison,
        pkgs.flex,
        pkgs.libxml2,
      ],
      runtime = [
        pkgs.c_runtime,
        pkgs.libxml2,
      ],
      runtime_justified = [
        { package = pkgs.xkeyboard_config, reason = "libxkbcommon reads the XKB rules and symbols database" },
        { package = pkgs.xcompose_data, reason = "libxkbcommon reads X11 locale and Compose data" },
      ],
    },
    config = {
      setup_args = [
        "--buildtype=release",
        "--libdir=/usr/lib",
        "-Denable-docs=false",
        # We only need the library for the compositor, not the xkbcli tools --
        # and tools/info.c fails to build from this source archive.
        "-Denable-tools=false",
        "-Denable-x11=false",
        "-Denable-wayland=false",
        "-Denable-xkbregistry=true",
        "-Denable-bash-completion=false",
        "-Dxkb-config-root=/usr/share/X11/xkb",
      ],
    },
    inputs = {
      source = pkgs.libxkbcommon_src,
    },
  }
  in

  {
    include [
      libxkbcommon_src,
      libxkbcommon,
    ],
  }
