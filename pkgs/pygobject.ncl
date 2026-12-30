let recipe = import "../recipe-lib.ncl" in
# pygobject -- Python bindings for GObject-Introspection (the `gi` module). Not
# part of the GNOME session runtime; we build it purely as a build tool, because
# gweather-locations' Locations.bin generator runs `python3` with
# `from gi.repository import GLib`. Meson build against the girepository-2.0 that
# ships inside glib (>= 2.80); the pycairo bindings and tests are off to keep the
# dependency set to python + glib + libffi.
# Configure version and hash through `pkgs.pygobject_src`.
fun pkgs =>
  let series = recipe.version_prefix 2 in

  let pygobject_src = {
    nvchecker = {
      source = "git",
      git = "https://gitlab.gnome.org/GNOME/pygobject.git",
      include_regex = "\\d+\\.\\d*[02468]\\.\\d+",
    },
    version | default = "3.58.2",
    name = "pygobject-src-%{version}",
    tag = "Source",
    object_hash | default = "8247a76cf09b259e604d2d57320aecd5f4e904c20ce85604030f8678e3ea49e9",
    origin = {
      tag = "Http",
      url = "https://download.gnome.org/sources/pygobject/%{series version}/pygobject-%{version}.tar.gz",
    },
  }
  in

  let pygobject = {
    name = "pygobject-%{inputs.source.version}",
    tag = "Meson",
    deps = {
      build = [
        pkgs.python,
        pkgs.glib,
        pkgs.libffi,
        pkgs.gobject_introspection,
        pkgs.pkgconf,
      ],
      runtime = [
        pkgs.c_runtime,
        pkgs.glib,
        pkgs.libffi,
      ],
      runtime_justified = [
        { package = pkgs.python, reason = "PyGObject is loaded by the Python interpreter" },
      ],
    },
    config = {
      setup_args = [
        "--buildtype=release",
        "--libdir=/usr/lib",
        "-Dpycairo=disabled",
        "-Dtests=false",
        "-Dwheel=false",
      ],
    },
    inputs = {
      source = pkgs.pygobject_src,
    },
  }
  in

  {
    include [
      pygobject_src,
      pygobject,
    ],
  }
