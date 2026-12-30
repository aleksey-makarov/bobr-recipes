let recipe = import "../recipe-lib.ncl" in
# gnome-desktop -- the libgnome-desktop-4 support library (GnomeBG wallpapers,
# GnomeLanguages, thumbnailing, ...). gnome-shell links gnome-desktop-4. GNOME 50
# pins the 44.x stable series. Meson build; GTK4 library only (the legacy GTK3
# libgnome-desktop-3.0 and its X11/xrandr deps are off), docs/tests off, udev and
# systemd integration off. The thumbnail sandbox uses libseccomp.
# Configure version and hash through `pkgs.gnome_desktop_src`.
let series = recipe.version_prefix 1 in

fun pkgs =>
  let gnome_desktop_src = {
    nvchecker = {
      source = "git",
      git = "https://gitlab.gnome.org/GNOME/gnome-desktop.git",
      include_regex = "\\d+(?:\\.\\d+)+",
    },
    version | default = "51.0",
    name = "gnome-desktop-src-%{version}",
    tag = "Source",
    object_hash | default = "9ebeb9f1769d3c310caeadd921ab34c8f264b92937740518b3bc859a579a6912",
    origin = {
      tag = "Http",
      url = "https://download.gnome.org/sources/gnome-desktop/%{series version}/gnome-desktop-%{version}.tar.xz",
    },
  }
  in

  let gnome_desktop = {
    name = "gnome-desktop-%{inputs.source.version}",
    tag = "Meson",
    deps = {
      build = [
        pkgs.glib,
        pkgs.gtk4,
        pkgs.gdk_pixbuf,
        pkgs.gsettings_desktop_schemas,
        pkgs.fontconfig,
        pkgs.xkeyboard_config,
        pkgs.libxkbcommon,
        pkgs.iso_codes,
        pkgs.libseccomp,
        pkgs.gobject_introspection,
        pkgs.gettext,
      ],
      runtime = [
        pkgs.c_runtime,
        pkgs.glib,
        pkgs.gtk4,
        pkgs.gdk_pixbuf,
        pkgs.libxkbcommon,
        pkgs.libseccomp,
      ],
      runtime_justified = [
        { package = pkgs.gsettings_desktop_schemas, reason = "libgnome-desktop reads org.gnome.desktop GSettings schemas" },
        { package = pkgs.fontconfig, reason = "the thumbnail sandbox exposes the fontconfig cache" },
        { package = pkgs.iso_codes, reason = "libgnome-desktop reads ISO language and territory data" },
      ],
    },
    config = {
      setup_args = [
        "--buildtype=release",
        "--libdir=/usr/lib",
        "-Dbuild_gtk4=true",
        "-Dlegacy_library=false",
        "-Dudev=disabled",
        "-Dsystemd=disabled",
        "-Ddesktop_docs=false",
        "-Dgtk_doc=false",
        "-Dinstalled_tests=false",
      ],
    },
    inputs = {
      source = pkgs.gnome_desktop_src,
    },
  }
  in

  {
    include [
      gnome_desktop_src,
      gnome_desktop,
    ],
  }
