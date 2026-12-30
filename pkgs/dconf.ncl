let recipe = import "../recipe-lib.ncl" in
# dconf -- low-level configuration system and the default GSettings backend.
# Needed as a build tool for gdm (its data/dconf step runs `dconf compile` to
# build the greeter's locked-down defaults) and at runtime so GNOME settings
# persist instead of falling back to the in-memory GSettings backend. Meson
# build; bash completion, man pages and the Vala bindings are off to avoid
# pulling in xsltproc/docbook and vapigen.
# Configure version and hash through `pkgs.dconf_src`.
fun pkgs =>
  let series = recipe.version_prefix 1 in

  let dconf_src = {
    nvchecker = {
      source = "git",
      git = "https://gitlab.gnome.org/GNOME/dconf.git",
      include_regex = "\\d+(?:\\.\\d+)+",
    },
    version | default = "51.0",
    name = "dconf-src-%{version}",
    tag = "Source",
    object_hash | default = "e65c1b7867f836faad9f9ee04acf5c5a6cae2bbc784833fe093207e0cb590248",
    origin = {
      tag = "Http",
      url = "https://download.gnome.org/sources/dconf/%{series version}/dconf-%{version}.tar.xz",
    },
  }
  in

  let dconf = {
    name = "dconf-%{inputs.source.version}",
    tag = "Meson",
    deps = {
      build = [
        pkgs.glib,
        pkgs.dbus,
        pkgs.systemd_dev,
        pkgs.gettext,
        pkgs.pkgconf,
      ],
      runtime = [
        pkgs.c_runtime,
        pkgs.glib,
      ],
      runtime_justified = [
        { package = pkgs.dbus, reason = "dconf-service is activated and contacted through D-Bus" },
      ],
    },
    config = {
      setup_args = [
        "--buildtype=release",
        "--libdir=/usr/lib",
        "-Dbash_completion=false",
        "-Dman=false",
        "-Dvapi=false",
      ],
    },
    inputs = {
      source = pkgs.dconf_src,
    },
  }
  in

  {
    include [
      dconf_src,
      dconf,
    ],
  }
