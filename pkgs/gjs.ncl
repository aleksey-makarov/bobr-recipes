let recipe = import "../recipe-lib.ncl" in
# gjs -- GNOME JavaScript bindings: the JS runtime gnome-shell (and GNOME JS
# apps) run on. A C/C++ library embedding SpiderMonkey (mozjs-140) and exposing
# GObject-Introspection to JS. Plain Meson, so the `Meson` synthetic builder
# handles it. Links libmozjs-140 (C++), glib/gio/girepository (from glib), and
# cairo/cairo-gobject.
#
# Optional bits are off: readline (console line-editing), the sysprof profiler,
# installed tests, and the gtk/dbus test suites -- gnome-shell needs libgjs, not
# those.
# Configure version and hash through `pkgs.gjs_src`.
let series = recipe.version_prefix 2 in

fun pkgs =>
  let gjs_src = {
    # AGENTS: On GJS updates check its required mozjs major and refresh that ESR.
    nvchecker = {
      source = "git",
      git = "https://gitlab.gnome.org/GNOME/gjs.git",
      include_regex = "\\d+\\.\\d*[02468]\\.\\d+",
    },
    version | default = "1.90.2",
    name = "gjs-src-%{version}",
    tag = "Source",
    object_hash | default = "f52c8e3d4185a6436dde44f9f2311684c9afa7eb68a5b2a98e3355343ba6f261",
    origin = {
      tag = "Http",
      url = "https://download.gnome.org/sources/gjs/%{series version}/gjs-%{version}.tar.xz",
    },
  }
  in

  let gjs = {
    name = "gjs-%{inputs.source.version}",
    tag = "Meson",
    deps = {
      build = [
        pkgs.glib,
        pkgs.cairo,
        pkgs.mozjs,
        pkgs.gobject_introspection,
      ],
      runtime = [
        pkgs.c_runtime,
        pkgs.gcc_libstdcxx,
        pkgs.glib,
        pkgs.cairo,
        pkgs.mozjs,
      ],
      runtime_justified = [
        # gjs links libgirepository and loads typelibs at runtime; ldd sees the
        # lib but not the gobject-introspection package that ships it + the base
        # GIRepository typelib.
        { package = pkgs.gobject_introspection, reason = "GJS loads the base GIRepository typelib at run time" },
      ],
    },
    config = {
      setup_args = [
        "--buildtype=release",
        "--libdir=/usr/lib",
        "-Dreadline=disabled",
        "-Dprofiler=disabled",
        "-Dinstalled_tests=false",
        "-Dskip_gtk_tests=true",
        "-Dskip_dbus_tests=true",
      ],
    },
    inputs = {
      source = pkgs.gjs_src,
    },
  }
  in

  {
    include [
      gjs_src,
      gjs,
    ],
  }
